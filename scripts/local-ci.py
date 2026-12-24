#!/usr/bin/env python3
"""Poll GitHub from a private launchd copy. Never execute workflow instructions."""
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import time

REPO = "sandwichlegend/babykit"
OWNER = 205838412
REPO_ID = 1508015706
STATE = Path.home() / ".babykit/ci"
WORK = STATE / "checkout"
LABEL = "local.babykit.ci"
PLIST = Path.home() / f"Library/LaunchAgents/{LABEL}.plist"


def api(path, *args):
    return json.loads(subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}", *args], timeout=20))


def git(*args):
    return subprocess.check_output(["git", *args], cwd=WORK, text=True, timeout=60).strip()


def candidate(run):
    if (run["repository"]["id"] != REPO_ID or (run["head_repository"] or {}).get("id") != REPO_ID
            or run["actor"]["id"] != OWNER or run["triggering_actor"]["id"] != OWNER
            or not re.fullmatch("[0-9a-f]{40}", run["head_sha"])):
        return False
    if run["event"] == "push":
        return run["head_branch"] == "main"
    return run["event"] == "pull_request" and (STATE / "pushed" / run["head_sha"]).is_file()


def authorized_base(run):
    sha = run["head_sha"]
    if run["event"] == "push":
        git("fetch", "origin", "refs/heads/main")
        if git("rev-parse", "FETCH_HEAD") != sha:
            return None
        tree = git("rev-parse", sha + "^{tree}")
        if not (STATE / "pushed" / ("tree-" + tree)).is_file():
            return None
        activity = api("activity?ref=main&per_page=1")
        latest = activity[0] if isinstance(activity, list) and activity and isinstance(activity[0], dict) else {}
        base = latest.get("before")
        if (latest.get("ref") != "refs/heads/main" or latest.get("after") != sha
                or not isinstance(base, str) or not re.fullmatch("[0-9a-f]{40}", base)
                or base in ("0" * 40, sha)):
            return None
        try:
            return base if git("merge-base", base, sha) == base else None
        except subprocess.CalledProcessError:
            return None

    if len(run["pull_requests"]) != 1:
        return None
    number = int(run["pull_requests"][0]["number"])
    pr = api(f"pulls/{number}")
    if (pr["user"]["id"] != OWNER or pr["state"] != "open" or pr["base"]["ref"] != "main"
            or pr["head"]["repo"]["id"] != REPO_ID or pr["head"]["sha"] != sha):
        return None
    base = pr["base"]["sha"]
    git("fetch", "origin", f"refs/pull/{number}/head")
    if git("rev-parse", "FETCH_HEAD") == sha and git("merge-base", base, sha) == base:
        return base
    return None


def checks(sha, base, event):
    git("clean", "-ffdx")
    git("checkout", "--detach", "--force", sha)
    env = dict(os.environ, GITHUB_ACTIONS="true", RUNNER_NAME="babykit-local", CI="true")
    mode = ["--affected-since", base] if event == "pull_request" else ["--deferred-since", base, "--strict-base"]
    commands = [
        ["lint.sh"], ["test.sh", "--swift-only"], ["check-cloudkit-schema.sh", base],
        ["check-lock-screen-glance.sh", base], ["lock-screen-glance-test.sh", base],
        ["nightly-archive-test.sh"], ["nightly-test.py"], ["nightly-changelog-test.py"], ["builds-test.sh"],
        ["test.sh", "--xcode-only", "--dev"], ["e2e-test.sh", "--test-without-building", *mode],
    ]
    for script, *args in commands:
        print("Running", script, *args, flush=True)
        subprocess.run(["scripts/" + script, *args], check=True, cwd=WORK, env=env, timeout=2400)


def poll():
    runs = api("actions/workflows/ci.yml/runs?status=in_progress")["workflow_runs"]
    for run in runs:
        if not candidate(run):
            continue
        sha = run["head_sha"]
        attempt = f'{run["id"]}/{run["run_attempt"]}'
        context = f'babykit-local/{run["id"]}'
        description = f'Attempt {run["run_attempt"]}'
        jobs = api(f'actions/runs/{run["id"]}/attempts/{run["run_attempt"]}/jobs')["jobs"]
        # Partial reruns skip the original claim job.
        waiting = {"Wait for local CI", "Wait for authenticated local Mac result"}
        if not any(step["name"] in waiting and step["status"] == "in_progress"
                   for job in jobs for step in job["steps"]):
            continue
        statuses = api(f"commits/{sha}/statuses?per_page=100")
        if any(s["context"] == context and s["description"] == description
               and (s["creator"] or {}).get("id") == OWNER for s in statuses):
            continue
        base = authorized_base(run)
        if not base:
            continue

        def report(state):
            api("statuses/" + sha, "-f", "context=" + context, "-f", "description=" + description,
                "-f", "state=" + state)

        print(time.ctime(), attempt, sha)
        report("pending")
        try:
            checks(sha, base, run["event"])
        except Exception:
            report("failure")
            raise
        report("success")
        return


def install():
    hooks = Path(subprocess.check_output(["git", "rev-parse", "--path-format=absolute", "--git-path", "hooks"],
                                         text=True).strip())
    hook = hooks / "pre-push"
    source = Path(__file__).with_name("local-ci-pre-push")
    if hook.exists() and hook.read_bytes() != source.read_bytes():
        sys.exit(f"Refusing to replace existing hook at {hook}")
    STATE.mkdir(parents=True, exist_ok=True, mode=0o700)
    if not WORK.exists():
        subprocess.run(["git", "clone", "--no-checkout", f"https://github.com/{REPO}.git", WORK], check=True)
    shutil.copy(source, hook)
    target = STATE / "local-ci.py"
    shutil.copy(__file__, target)
    log = str(STATE / "ci.log")
    PLIST.parent.mkdir(parents=True, exist_ok=True)
    PLIST.write_bytes(plistlib.dumps(dict(Label=LABEL, StartInterval=20, RunAtLoad=True,
        ProgramArguments=[sys.executable, "-u", str(target), "poll"],
        EnvironmentVariables={"PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"},
        StandardOutPath=log, StandardErrorPath=log)))
    subprocess.run(["launchctl", "bootstrap", f"gui/{os.getuid()}", PLIST], check=True)


if __name__ == "__main__":
    {"install": install, "poll": poll}[sys.argv[1]]()
