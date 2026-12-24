#!/usr/bin/env python3
import os
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import Mock

scripts = Path(__file__).resolve().parent


class LocalCI(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.ci = runpy.run_path(str(scripts / "local-ci.py"))["poll"].__globals__
        self.sha = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
        self.run = dict(repository=dict(id=1508015706), head_repository=dict(id=1508015706),
                        actor=dict(id=205838412), triggering_actor=dict(id=205838412),
                        event="pull_request", head_sha=self.sha, pull_requests=[dict(number=1)])
        self.ci.update(STATE=self.home / ".babykit/ci", api=Mock(), git=Mock(), checks=Mock())

    def push(self, repo="babykit"):
        subprocess.run([scripts / "local-ci-pre-push", "origin", f"https://github.com/sandwichlegend/{repo}.git"],
                       env=dict(os.environ, HOME=str(self.home)), check=True, text=True,
                       input=f"refs/heads/topic {self.sha} refs/heads/topic {'0'*40}\n")

    def test_only_local_push_to_babykit_authorizes_exact_head(self):
        candidate = self.ci["candidate"]
        self.push("elsewhere")
        self.assertFalse(candidate(self.run))
        self.push()
        self.assertTrue(candidate(self.run))
        for change in [dict(head_sha="0"*40), dict(head_repository=dict(id=1)), dict(actor=dict(id=1)),
                       dict(triggering_actor=dict(id=1)), dict(event="pull_request_target")]:
            self.assertFalse(candidate(dict(self.run, **change)))

    def test_main_requires_identical_tree(self):
        self.push()
        self.run.update(event="push", head_branch="main")
        tree = subprocess.check_output(["git", "rev-parse", "HEAD^{tree}"], text=True).strip()
        for actual, expected in [(tree, "parent"), ("0"*40, None)]:
            self.ci["git"].side_effect = ["", self.sha, actual, "parent"]
            self.assertEqual(self.ci["authorized_base"](self.run), expected)

    def test_partial_retry_replaces_failed_attempt_and_runs_only_once(self):
        self.push()
        self.run.update(id=123, run_attempt=2)
        job = dict(steps=[dict(name="Wait for authenticated local Mac result", status="in_progress")])
        pr = dict(user=dict(id=205838412), state="open", base=dict(ref="main", sha="base"),
                  head=dict(repo=dict(id=1508015706), sha=self.sha))
        api = self.ci["api"]
        requests = [dict(workflow_runs=[self.run]), dict(jobs=[job])]
        old = dict(context="babykit-local/123", description="Attempt 1", creator=dict(id=205838412), state="failure")
        current = dict(old, description="Attempt 2", state="success")
        api.side_effect = [*requests, [old], pr, {}, {}, *requests, [current]]
        self.ci["git"].side_effect = ["", self.sha, "base"]
        self.ci["poll"]()
        self.ci["checks"].assert_called_once_with(self.sha, "base", "pull_request")
        self.ci["poll"]()
        self.ci["checks"].assert_called_once_with(self.sha, "base", "pull_request")
        self.assertEqual([call.args for call in api.call_args_list if call.args[0].startswith("statuses/")], [
            ("statuses/" + self.sha, "-f", "context=babykit-local/123", "-f", "description=Attempt 2",
             "-f", "state=" + state) for state in ("pending", "success")])

    def test_failed_check_reports_failure_for_this_attempt(self):
        self.push()
        self.run.update(id=123, run_attempt=1)
        job = dict(steps=[dict(name="Wait for local CI", status="in_progress")])
        self.ci["authorized_base"] = Mock(return_value="base")
        api = self.ci["api"]
        api.side_effect = [dict(workflow_runs=[self.run]), dict(jobs=[job]), [], {}, {}]
        self.ci["checks"].side_effect = RuntimeError("test failed")
        with self.assertRaisesRegex(RuntimeError, "test failed"):
            self.ci["poll"]()
        self.assertEqual(api.call_args.args[-1], "state=failure")

    def test_changed_pr_ref_cannot_switch_checkout(self):
        self.push()
        self.ci["api"].return_value = dict(user=dict(id=205838412), state="open", base=dict(ref="main", sha="base"),
                                           head=dict(repo=dict(id=1508015706), sha=self.sha))
        self.ci["git"].side_effect = ["", "0"*40]
        self.assertIsNone(self.ci["authorized_base"](self.run))


if __name__ == "__main__":
    unittest.main()
