#!/usr/bin/env python3
"""Tests scripts/nightly-changelog.py. Run with `python3 scripts/nightly-changelog-test.py`."""
from __future__ import annotations

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

spec = importlib.util.spec_from_file_location("nightly_changelog", Path(__file__).with_name("nightly-changelog.py"))
nc = importlib.util.module_from_spec(spec)
# dataclasses look up their module in sys.modules while the module is still loading.
sys.modules[spec.name] = nc
spec.loader.exec_module(nc)

Change = nc.Change


class Repo:
    """A throwaway repository whose main line is built one commit at a time."""

    def __init__(self) -> None:
        self.dir = tempfile.TemporaryDirectory()
        self.path = Path(self.dir.name)
        self.git("init", "--quiet", "--initial-branch=main")
        self.git("config", "user.email", "test@example.com")
        self.git("config", "user.name", "Test")
        self.commit("chore: initial commit")

    def git(self, *args: str) -> str:
        return subprocess.run(["git", *args], cwd=self.path, capture_output=True, text=True, check=True).stdout.strip()

    def commit(self, subject: str) -> str:
        self.git("commit", "--quiet", "--allow-empty", "-m", subject)
        return self.git("rev-parse", "HEAD")


class SubjectTests(unittest.TestCase):
    def test_reads_title_and_pr(self) -> None:
        self.assertEqual(nc.parse_subject("feat(header): collapse the Baby menu on scroll (#290)"),
                         Change("collapse the Baby menu on scroll", 290))

    def test_drops_changes_testers_cannot_notice(self) -> None:
        for subject in ["ci: fix scrolled Settings in E2E (#292)", "test(snapshots): refresh baselines for 26c5ba3",
                        "chore(ci): split local vs CI verification (#288)", "docs: glossary", "refactor!: rename"]:
            self.assertIsNone(nc.parse_subject(subject), subject)

    def test_keeps_breaking_feature(self) -> None:
        self.assertEqual(nc.parse_subject("feat(watch)!: new timers (#293)"), Change("new timers", 293))

    def test_keeps_unconventional_subject_whole(self) -> None:
        self.assertEqual(nc.parse_subject("Revert a bad merge"), Change("Revert a bad merge", None))


class ChangesBetweenTests(unittest.TestCase):
    def test_lists_tester_facing_changes_since_base_oldest_first(self) -> None:
        repo = Repo()
        try:
            base = repo.commit("feat: shipped last Nightly (#1)")
            repo.commit("feat(outfits): animate prints (#291)")
            repo.commit("test(snapshots): refresh baselines for 26c5ba3")
            repo.commit("fix(goals): count held days by calendar day (#297)")
            head = repo.commit("ci: faster checks (#298)")
            self.assertEqual(nc.changes_between(base, head, cwd=repo.path),
                             [Change("animate prints", 291), Change("count held days by calendar day", 297)])
        finally:
            repo.dir.cleanup()


class ReleaseNotesTests(unittest.TestCase):
    changes = [Change("animate prints and frame the child picker", 291, "## Why\nPrints move."),
               Change("count held Newborn chart days by calendar day", 297)]

    def test_uses_claudes_bullets(self) -> None:
        prompts = []

        def ask(prompt: str) -> str:
            prompts.append(prompt)
            return "Here are the notes:\n- Outfit prints now move gently.\n• Newborn charts count days correctly.\n"

        text = nc.release_notes(self.changes, ask)
        self.assertEqual(text, "• Outfit prints now move gently.\n• Newborn charts count days correctly.")
        self.assertIn("### animate prints and frame the child picker\n## Why\nPrints move.", prompts[0])
        self.assertIn("### count held Newborn chart days by calendar day", prompts[0])

    def test_falls_back_to_titles_when_claude_fails(self) -> None:
        def ask(prompt: str) -> str:
            raise RuntimeError("usage limit reached")

        self.assertEqual(nc.release_notes(self.changes, ask),
                         "• Animate prints and frame the child picker\n• Count held Newborn chart days by calendar day")

    def test_falls_back_when_reply_has_no_bullets(self) -> None:
        text = nc.release_notes(self.changes, lambda prompt: "I can't help with that.")
        self.assertTrue(text.startswith("• Animate prints"), text)

    def test_falls_back_when_reply_is_too_long(self) -> None:
        text = nc.release_notes(self.changes, lambda prompt: "• " + "x" * nc.TESTFLIGHT_LIMIT)
        self.assertTrue(text.startswith("• Animate prints"), text)

    def test_internal_only_build_skips_claude(self) -> None:
        def ask(prompt: str) -> str:
            raise AssertionError("asked Claude with nothing to describe")

        self.assertEqual(nc.release_notes([], ask), nc.INTERNAL_ONLY)

    def test_fallback_fits_testflight(self) -> None:
        many = [Change("x" * 100, n) for n in range(100)]
        text = nc.release_notes(many, lambda prompt: "")
        self.assertLessEqual(len(text), nc.TESTFLIGHT_LIMIT)
        self.assertTrue(text.startswith("• X"))


class BodyTests(unittest.TestCase):
    def test_keeps_title_when_reading_the_pr_fails(self) -> None:
        for error in [subprocess.TimeoutExpired("gh", 60), subprocess.CalledProcessError(1, "gh")]:
            def read_pr(number: int) -> str:
                raise error

            self.assertEqual(nc.with_body(Change("animate prints", 291), read_pr), Change("animate prints", 291))

    def test_trims_long_body(self) -> None:
        change = nc.with_body(Change("animate prints", 291), lambda number: "x" * 5000)
        self.assertEqual(len(change.body), nc.BODY_LIMIT)


class UpsertTests(unittest.TestCase):
    def fake_asc(self, existing: list[dict]):
        calls = []

        def asc(method: str, path: str, body: dict | None) -> dict:
            calls.append((method, path, body))
            return {"data": existing} if method == "GET" else {}

        return asc, calls

    def test_posts_when_locale_missing(self) -> None:
        asc, calls = self.fake_asc([{"id": "loc-fr", "attributes": {"locale": "fr-FR"}}])
        self.assertEqual(nc.upsert_whats_new(asc, "build-1", "en-US", "hello"), "POST")
        method, path, body = calls[-1]
        self.assertEqual((method, path), ("POST", "/v1/betaBuildLocalizations"))
        self.assertEqual(body["data"]["attributes"], {"locale": "en-US", "whatsNew": "hello"})
        self.assertEqual(body["data"]["relationships"]["build"]["data"], {"type": "builds", "id": "build-1"})

    def test_patches_existing_locale(self) -> None:
        asc, calls = self.fake_asc([{"id": "loc-en", "attributes": {"locale": "en-US", "whatsNew": "old"}}])
        self.assertEqual(nc.upsert_whats_new(asc, "build-1", "en-US", "hello"), "PATCH")
        self.assertEqual(len(calls), 2)
        method, path, body = calls[-1]
        self.assertEqual((method, path), ("PATCH", "/v1/betaBuildLocalizations/loc-en"))
        self.assertEqual(body["data"], {"type": "betaBuildLocalizations", "id": "loc-en", "attributes": {"whatsNew": "hello"}})


class LocalHistoryTests(unittest.TestCase):
    def test_reads_latest_shipped_sha_for_matching_repo(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            records = [
                {"event": "shipped", "repo": "owner/BabyKit", "sha": "a" * 40},
                {"event": "shipped", "repo": "other/Repo", "sha": "b" * 40},
                {"event": "shipped", "repo": "owner/BabyKit", "sha": "c" * 40},
                {"event": "failed", "repo": "owner/BabyKit", "sha": "d" * 40},
            ]
            (state / "history.jsonl").write_text("\n".join(json.dumps(r) for r in records) + "\n")
            self.assertEqual(nc.last_shipped(state_dir=state, repo="owner/BabyKit"), "c" * 40)
            self.assertEqual(nc.last_shipped(state_dir=state, repo="missing/Repo"), "")

    def test_returns_empty_when_history_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(nc.last_shipped(state_dir=Path(tmp), repo="owner/BabyKit"), "")

    def test_resolves_repo_name_from_env_and_origin(self) -> None:
        repo = Repo()
        try:
            repo.git("remote", "add", "origin", "git@github.com:sandwichlegend/BabyKit.git")
            with mock.patch.dict(os.environ, {}, clear=False):
                os.environ.pop("BABYLOG_NIGHTLY_REPO", None)
                os.environ.pop("GITHUB_REPOSITORY", None)
                self.assertEqual(nc.repo_name(cwd=repo.path), "sandwichlegend/BabyKit")
            with mock.patch.dict(os.environ, {"BABYLOG_NIGHTLY_REPO": "override/Repo"}):
                self.assertEqual(nc.repo_name(cwd=repo.path), "override/Repo")
        finally:
            repo.dir.cleanup()


if __name__ == "__main__":
    unittest.main()
