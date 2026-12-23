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
        config = patch.multiple(nightly, STATE=self.root, HISTORY=self.history, PLIST=self.root / "test.plist")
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

    def test_launchd_uses_installed_copy_and_release_settings(self):
        with patch.dict(os.environ, BABYKIT_TEAM_ID="test", ASC_ENV="/private/config"):
            nightly.install()
        plist = plistlib.loads(nightly.PLIST.read_bytes())
        self.assertEqual(plist["EnvironmentVariables"]["ASC_ENV"], "/private/config")
        self.assertEqual(plist["ProgramArguments"][-2], str(self.root / "nightly.py"))
        self.assertEqual([i["Hour"] for i in plist["StartCalendarInterval"]], [0, 6, 12, 18])


if __name__ == "__main__":
    unittest.main()
