#!/usr/bin/env python3
"""Exercise the release decisions without network access or Apple credentials."""
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import nightly


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.history = self.root / "history.jsonl"
        config = patch.multiple(nightly, STATE=self.root, HISTORY=self.history, PLIST=self.root / "test.plist",
                                WORKER_PLIST=self.root / "worker.plist", PUSHED=self.root)
        config.start()
        self.addCleanup(config.stop)
        self.head = "a" * 40
        self.ci = dict(event="push", head_sha=self.head, head_branch="main", id=9,
                       head_repository=dict(full_name=nightly.REPO), status="completed", conclusion="success")
        self.jobs = [dict(name=name, conclusion="success", head_sha=self.head) for name in ("Fast checks", "App tests")]
        self.protected = True
        self.calls = []
        self.fail_at = None
        for mock in [patch.object(nightly, "api", self.api), patch.object(subprocess, "run", self.run_command)]:
            mock.start()
            self.addCleanup(mock.stop)

    def api(self, path):
        if path == "commits/main":
            return {"sha": self.head}
        if path == "branches/main":
            return {"protected": self.protected}
        if path.startswith("actions/workflows/ci.yml/runs?"):
            return {"workflow_runs": [self.ci]}
        if path == "actions/runs/9/jobs":
            return {"jobs": self.jobs}
        self.fail(path)

    def run_command(self, args, **kwargs):
        self.calls.append(args)
        if args[0] == self.fail_at:
            raise subprocess.CalledProcessError(1, args)
        output = self.head if args[:2] == ("git", "rev-parse") else ""
        if args[0] == "scripts/testflight.sh":
            if "prod" in args:
                self.assertIn("--upload-archive", args)
            output = "App Store Connect build abc: version 1, VALID."
        return subprocess.CompletedProcess(args, 0, stdout=output)

    def test_dry_run_and_pending_ci_never_execute_build_scripts(self):
        nightly.nightly(True)
        self.ci.update(status="queued")
        nightly.nightly(False)
        self.assertFalse(self.calls)
        self.assertFalse(self.history.exists())

    def test_missing_or_untrusted_checks_block_release(self):
        for field, value in (("event", "pull_request"), ("head_sha", "old"),
                             ("head_repository", {"full_name": "outside/fork"}), ("conclusion", "failure")):
            with patch.dict(self.ci, {field: value}), self.assertRaises(RuntimeError):
                nightly.nightly(False)
        self.protected = False
        with self.assertRaises(RuntimeError):
            nightly.nightly(False)
        self.protected = True
        self.jobs.pop()
        with self.assertRaises(RuntimeError):
            nightly.nightly(False)
        self.assertFalse(self.calls)

    def test_upload_only_once_after_checks(self):
        nightly.nightly(False)
        nightly.nightly(False)
        self.assertEqual([c[0] for c in self.calls if c[0].startswith("scripts/")],
                         ["scripts/ci.sh", "scripts/cloudkit-schema.sh", "scripts/testflight.sh"])
        last = json.loads(self.history.read_text().splitlines()[-1])
        self.assertEqual((last["event"], last["sha"], last["asc_build_id"]), ("shipped", self.head, "abc"))

    def test_failed_checks_and_moving_main_prevent_upload(self):
        for stage in ("scripts/ci.sh", "scripts/cloudkit-schema.sh"):
            self.fail_at = stage
            with self.assertRaises(subprocess.CalledProcessError):
                nightly.nightly(False)
        self.fail_at = None
        with patch.object(nightly, "verified_main", side_effect=[self.head, "new"]), self.assertRaises(RuntimeError):
            nightly.nightly(False)
        self.assertFalse(self.history.exists())
        self.assertFalse(any(c[0] == "scripts/testflight.sh" for c in self.calls))

    def test_unknown_upload_result_requires_reconciliation(self):
        self.fail_at = "scripts/testflight.sh"
        with self.assertRaises(subprocess.CalledProcessError):
            nightly.nightly(False)
        with self.assertRaisesRegex(RuntimeError, "Check the last upload"):
            nightly.nightly(False)

    def request(self, **changes):
        owner = dict(id=nightly.OWNER)
        repo = dict(id=nightly.REPO_ID)
        run = dict(id=10, run_attempt=1, run_number=1, event="workflow_dispatch", head_sha=self.head,
                   head_branch="main", repository=repo, head_repository=repo, actor=owner, triggering_actor=owner,
                   path=".github/workflows/nightly.yml", display_title="Nightly fresh")
        return nightly.Request({**run, **changes})

    def test_manual_nightly_can_rebuild_once_and_rechecks_main(self):
        nightly.record("shipped", self.head, "202601010000.1")
        scheduled = self.request(display_title="Nightly scheduled")
        self.assertEqual(nightly.nightly(False, scheduled), "Already shipped")
        request = self.request()
        self.assertTrue(request.authorized())
        for change in (dict(head_branch="topic"), dict(actor=dict(id=1)), dict(triggering_actor=dict(id=1)),
                       dict(event="pull_request"), dict(head_repository=dict(id=1)), dict(head_sha="b"*40)):
            self.assertFalse(self.request(**change).authorized())
        with patch.object(request, "report"), patch.object(request, "waiting", return_value=True):
            self.assertTrue(nightly.nightly(False, request).startswith("Uploaded "))
            with self.assertRaises(FileExistsError):
                request.before_upload("duplicate")
        self.assertEqual(sum(c[0] == "scripts/testflight.sh" for c in self.calls), 1)

    def test_dev_requires_local_owner_head_and_live_label(self):
        request = self.request(path=".github/workflows/dev-testflight.yml", event="pull_request",
                               pull_requests=[dict(number=7)])
        pr = dict(user=dict(id=nightly.OWNER), head=dict(repo=dict(id=nightly.REPO_ID), sha=self.head),
                  state="open", labels=[dict(name="deploy-dev")])
        with patch.object(nightly, "api", return_value=pr), patch.object(request, "waiting", return_value=True):
            self.assertFalse(request.authorized())
            (self.root / self.head).touch()
            self.assertTrue(request.authorized())
            with patch.dict(pr["head"], sha="b"*40):
                self.assertFalse(request.authorized())
            with patch.dict(pr["head"], repo=dict(id=1)):
                self.assertFalse(request.authorized())
            pr["labels"].clear()
            with self.assertRaises(RuntimeError):
                request.dev()
        self.assertFalse(any(c[0] == "scripts/testflight.sh" for c in self.calls))

    def test_dev_dispatch_requires_current_tip_and_uploads_only_dev(self):
        request = self.request(path=".github/workflows/dev-testflight.yml", head_branch="feature/dev")
        branch = dict(commit=dict(sha=self.head), protected=False)
        with patch.object(nightly, "api", return_value=branch), patch.object(request, "waiting", return_value=True):
            self.assertFalse(request.authorized())
            (self.root / self.head).touch()
            self.assertTrue(request.authorized())
            with patch.dict(branch["commit"], sha="b"*40):
                self.assertFalse(request.authorized())
            request.dev()
        self.assertEqual([c for c in self.calls if c[0].startswith("scripts/")], [
            ("scripts/test.sh", "--dev"), ("scripts/cloudkit-schema.sh", "--channel", "dev", "--require-prod"),
            ("scripts/testflight.sh", "--channel", "dev")])
        self.assertFalse(self.history.exists())

    def test_poll_does_not_repeat_an_upload_or_publish_private_output(self):
        request = self.request()
        waiting = dict(jobs=[dict(steps=[dict(name="Wait for trusted Mac", status="in_progress")])])
        statuses = []

        def api(path, *args):
            if path.startswith("actions/runs?"):
                return dict(workflow_runs=[request.run])
            if path.startswith("actions/runs/10/"):
                return waiting
            if path.startswith("statuses/"):
                statuses.append(args)
                return {}
            return self.api(path)

        with patch.object(nightly, "api", api):
            nightly.poll()
            nightly.poll()
            request.run["run_attempt"] = 2
            nightly.poll()
        self.assertEqual(sum(c[0] == "scripts/testflight.sh" for c in self.calls), 1)
        self.assertIn("state=success", statuses[-2])
        self.assertIn("state=failure", statuses[-1])
        self.assertNotIn("App Store Connect build abc", str(statuses))

    def test_launchd_uses_installed_copy_and_release_settings(self):
        with patch.dict(os.environ, BABYKIT_TEAM_ID="test", ASC_ENV="/private/config"):
            nightly.install()
        plist = plistlib.loads(nightly.PLIST.read_bytes())
        worker = plistlib.loads(nightly.WORKER_PLIST.read_bytes())
        self.assertEqual(worker["EnvironmentVariables"]["ASC_ENV"], "/private/config")
        self.assertEqual(worker["ProgramArguments"][-2:], [str(self.root / "nightly.py"), "poll"])
        self.assertNotIn("ASC_ENV", plist["EnvironmentVariables"])
        self.assertEqual(plist["ProgramArguments"][-1], "skip_if_unchanged=true")
        self.assertEqual([i["Hour"] for i in plist["StartCalendarInterval"]], [0, 6, 12, 18])


if __name__ == "__main__":
    unittest.main()
