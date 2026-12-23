#!/usr/bin/env python3
"""Writes TestFlight's What to Test for a Nightly build: what changed since the last Nightly, in plain language.

Usage: scripts/nightly-changelog.py [--base <sha>] [--head <rev>] [--build-id <asc-id>] [--locale en-US]
Without --base it uses the commit the last shipped local Nightly recorded in private local history
(~/.babykit/nightly/history.jsonl, override via BABYLOG_NIGHTLY_STATE_DIR). --head defaults to HEAD.
Claude Code (`claude -p`) rewrites the merged PRs as tester-facing bullets; if it fails, the PR titles
are used instead. With --build-id it also sets that build's What to Test, replacing any text already
there for that locale.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, NoReturn, Optional, Sequence

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_STATE_DIR = Path.home() / ".babykit/nightly"
GITHUB_REMOTE = re.compile(r"github\.com[:/](?P<repo>[^/\s]+/[^/\s]+?)(?:\.git)?/?$")
TESTFLIGHT_LIMIT = 4000
BODY_LIMIT = 1500
CLAUDE_TIMEOUT = 180
# Commits testers can't notice. A breaking-change `!` still counts as its type.
INTERNAL_TYPES = {"build", "chore", "ci", "docs", "refactor", "style", "test"}
SUBJECT = re.compile(r"^(?P<type>[a-z]+)(?:\([^)]*\))?!?:\s*(?P<text>.+?)(?:\s+\(#(?P<pr>\d+)\))?$")
NO_CHANGES = "No changes since the last Nightly build."
INTERNAL_ONLY = "Behind-the-scenes fixes and improvements."
PROMPT = """You write TestFlight "What to Test" notes for BabyKit, an iPhone, iPad, and Apple Watch app that parents
use to log a baby's feeds, sleep, diapers, and growth. The readers are the app's testers, who are parents, not
developers.

Below are the changes merged since their last build. Write one bullet per change a tester could notice, starting with
"• ". Keep each bullet under 25 words: say what's different and where to find it, in plain everyday words. A big
feature still gets one short bullet, not a tour of its parts. Name screens and controls the way the app shows them. Leave out code, file names, tests, CI, and PR numbers. Merge
changes that touch the same feature into one bullet. Skip a change a tester couldn't notice. Put the biggest change
first. Reply with only the bullets.

{changes}"""


@dataclass(frozen=True)
class Change:
    title: str
    pr: int | None
    body: str = ""


def fail(message: str) -> NoReturn:
    print(f"nightly-changelog: {message}", file=sys.stderr)
    sys.exit(1)


def parse_subject(subject: str) -> Change | None:
    """Reads a squash-merge subject. Returns None for a change testers can't notice."""
    match = SUBJECT.match(subject)
    if not match:
        return Change(subject, None)
    if match["type"] in INTERNAL_TYPES:
        return None
    return Change(match["text"], int(match["pr"]) if match["pr"] else None)


def git(*args: str, cwd: Path = ROOT) -> str:
    return subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True, check=True).stdout


def changes_between(base: str, head: str, cwd: Path = ROOT) -> list[Change]:
    subjects = git("log", "--first-parent", "--reverse", "--format=%s", f"{base}..{head}", cwd=cwd).splitlines()
    return [change for change in map(parse_subject, subjects) if change]


def with_body(change: Change, read_pr: Callable[[int], str]) -> Change:
    if change.pr is None:
        return change
    try:
        body = read_pr(change.pr)
    except (subprocess.SubprocessError, OSError) as error:
        print(f"nightly-changelog: couldn't read #{change.pr}, using its title alone: {error}", file=sys.stderr)
        return change
    return Change(change.title, change.pr, body[:BODY_LIMIT])


def repo_name(cwd: Path = ROOT) -> str | None:
    for var in ("BABYLOG_NIGHTLY_REPO", "GITHUB_REPOSITORY"):
        value = os.environ.get(var, "").strip()
        if value:
            return value
    result = subprocess.run(["git", "remote", "get-url", "origin"], cwd=cwd, capture_output=True, text=True)
    if result.returncode != 0:
        return None
    match = GITHUB_REMOTE.search(result.stdout.strip())
    return match["repo"] if match else None


def gh_pr_body(number: int, repo: str | None = None) -> str:
    args = ["gh", "pr", "view", str(number), "--json", "body", "--jq", ".body"]
    if repo:
        args[3:3] = ["--repo", repo]
    return subprocess.run(
        args, cwd=ROOT, capture_output=True, text=True, check=True, timeout=60,
    ).stdout.strip()


def prompt_for(changes: Sequence[Change]) -> str:
    blocks = [f"### {c.title}\n{c.body}".strip() for c in changes]
    return PROMPT.format(changes="\n\n".join(blocks))


Ask = Callable[[str], str]


def ask_claude(prompt: str) -> str:
    claude = shutil.which("claude") or str(Path.home() / ".local/bin/claude")
    # No tools, MCP servers, or project settings: the model only reads the prompt and writes text.
    result = subprocess.run(
        [claude, "-p", "--model", "sonnet", "--tools", "", "--strict-mcp-config", "--setting-sources", "",
         "--no-session-persistence"],
        input=prompt, capture_output=True, text=True, timeout=CLAUDE_TIMEOUT, cwd=Path.home(),
    )
    if result.returncode != 0:
        raise RuntimeError(result.stderr.strip() or result.stdout.strip() or f"claude exited {result.returncode}")
    return result.stdout


def clean_bullets(reply: str) -> str | None:
    """Keeps the reply's bullet lines. None when it has none or they don't fit TestFlight."""
    bullets = [re.sub(r"^[-*•]\s+", "• ", line.strip()) for line in reply.splitlines()]
    bullets = [line for line in bullets if line.startswith("• ")]
    text = "\n".join(bullets)
    return text if bullets and len(text) <= TESTFLIGHT_LIMIT else None


def fallback(changes: Sequence[Change]) -> str:
    lines = [f"• {c.title[:1].upper()}{c.title[1:]}" for c in changes]
    while len("\n".join(lines)) > TESTFLIGHT_LIMIT:
        lines.pop()
    return "\n".join(lines)


def release_notes(changes: Sequence[Change], ask: Ask) -> str:
    if not changes:
        return INTERNAL_ONLY
    try:
        notes = clean_bullets(ask(prompt_for(changes)))
    except (RuntimeError, OSError, subprocess.TimeoutExpired) as error:
        print(f"nightly-changelog: claude failed, using PR titles: {error}", file=sys.stderr)
        notes = None
    else:
        if notes is None:
            print("nightly-changelog: claude's reply had no usable bullets, using PR titles", file=sys.stderr)
    return notes or fallback(changes)


AscCall = Callable[[str, str, Optional[dict]], dict]


def upsert_whats_new(asc: AscCall, build_id: str, locale: str, text: str) -> str:
    """Sets the build's What to Test for one locale, so a re-run replaces the text instead of failing on a duplicate."""
    existing = asc("GET", f"/v1/builds/{build_id}/betaBuildLocalizations?limit=200", None)
    loc_id = next((item["id"] for item in existing.get("data", []) if item["attributes"].get("locale") == locale), None)
    if loc_id:
        body = {"data": {"type": "betaBuildLocalizations", "id": loc_id, "attributes": {"whatsNew": text}}}
        asc("PATCH", f"/v1/betaBuildLocalizations/{loc_id}", body)
        return "PATCH"
    body = {
        "data": {
            "type": "betaBuildLocalizations",
            "attributes": {"locale": locale, "whatsNew": text},
            "relationships": {"build": {"data": {"type": "builds", "id": build_id}}},
        }
    }
    asc("POST", "/v1/betaBuildLocalizations", body)
    return "POST"


def asc_sh(method: str, path: str, body: dict | None) -> dict:
    args = [str(ROOT / "scripts/asc.sh"), method, path] + ([json.dumps(body)] if body is not None else [])
    result = subprocess.run(args, capture_output=True, text=True)
    if result.returncode != 0:
        fail(f"{method} {path} failed: {result.stderr.strip() or result.stdout.strip()}")
    return json.loads(result.stdout) if result.stdout.strip() else {}


def last_shipped(state_dir: Path | None = None, repo: str | None = None) -> str:
    base_dir = state_dir or Path(os.environ.get("BABYLOG_NIGHTLY_STATE_DIR") or DEFAULT_STATE_DIR)
    history = base_dir / "history.jsonl"
    if not history.is_file():
        return ""
    latest = ""
    for line in history.read_text().splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            record = json.loads(line)
        except json.JSONDecodeError as error:
            fail(f"Invalid JSON in {history}: {error}")
        if record.get("event") != "shipped":
            continue
        if repo and record.get("repo") != repo:
            continue
        sha = record.get("sha")
        if isinstance(sha, str) and sha:
            latest = sha
    return latest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--base", help="commit the last Nightly shipped (default: last shipped local Nightly history)")
    parser.add_argument("--head", default="HEAD", help="commit this build is cut from (default: HEAD)")
    parser.add_argument("--build-id", help="App Store Connect build ID to set What to Test on")
    parser.add_argument("--locale", default="en-US")
    args = parser.parse_args()

    head = git("rev-parse", "--verify", f"{args.head}^{{commit}}").strip()
    repo = repo_name()
    base = args.base or last_shipped(repo=repo)
    if not base:
        fail("No shipped local Nightly build in history to compare against. Pass --base.")
    resolved = subprocess.run(["git", "rev-parse", "--verify", "--quiet", f"{base}^{{commit}}"],
                              cwd=ROOT, capture_output=True, text=True).stdout.strip()
    if not resolved:
        fail(f"{base} isn't a commit in this checkout. Fetch it first.")
    base = resolved
    if subprocess.run(["git", "merge-base", "--is-ancestor", base, head], cwd=ROOT).returncode != 0:
        fail(f"{base[:9]} isn't an ancestor of {head[:9]}. Fetch it, or pass --base.")
    if base == head:
        text = NO_CHANGES
    else:
        changes = [with_body(c, lambda number: gh_pr_body(number, repo)) for c in changes_between(base, head)]
        text = release_notes(changes, ask_claude)
    if args.build_id:
        method = upsert_whats_new(asc_sh, args.build_id, args.locale, text)
        print(f"nightly-changelog: {method} {args.locale} What to Test for build {args.build_id}.", file=sys.stderr)
    print(text)


if __name__ == "__main__":
    main()
