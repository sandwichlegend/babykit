#!/usr/bin/env python3
"""Run an approved BabyKit Nightly on the release Mac."""
import argparse
import datetime
import fcntl
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile

REPO = "sandwichlegend/babykit"
STATE = Path.home() / ".babykit/nightly"
LABEL = "local.babykit.nightly"
PLIST = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
HISTORY = STATE / "history.jsonl"


def api(path):
    return json.loads(subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}"], timeout=60))


def verified_main():
    head = api("commits/main")["sha"]
    runs = api("actions/workflows/ci.yml/runs?event=push&branch=main&head_sha=" + head)["workflow_runs"]
    matches = [r for r in runs if r["head_sha"] == head and r["event"] == "push"
               and r["head_branch"] == "main" and r["head_repository"]["full_name"] == REPO]
    if not matches:
        raise RuntimeError("Missing push CI on main for " + head)
    run = max(matches, key=lambda r: r["id"])
    if run["status"] != "completed":
        print("CI pending for", head)
        return None
    if run["conclusion"] != "success":
        raise RuntimeError("CI did not pass for " + head)
    jobs = api(f"actions/runs/{run['id']}/jobs")["jobs"]
    passed = {j["name"] for j in jobs if j["conclusion"] == "success" and j["head_sha"] == head}
    if not {"Fast checks", "App tests"} <= passed:
        raise RuntimeError("Missing successful Fast checks or App tests")
    return head


def record(event, head, number, **extra):
    with HISTORY.open("a") as f:
        print(json.dumps(dict(event=event, repo=REPO, sha=head, build_number=number, **extra)), file=f)
        f.flush()
        os.fsync(f.fileno())


def release(head, base, number, checkout):
    def run(*args, **kwargs):
        return subprocess.run(args, cwd=checkout, check=True, text=True, **kwargs)

    run("git", "-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
        "clone", "--quiet", "--single-branch", "--branch", "main", "--no-tags",
        f"https://github.com/{REPO}.git", ".")
    if run("git", "rev-parse", "HEAD", stdout=subprocess.PIPE).stdout.strip() != head:
        raise RuntimeError("main moved before checkout")
    if base:
        run("git", "merge-base", "--is-ancestor", base, head)
        paths = run("git", "diff", "--name-only", base, head, stdout=subprocess.PIPE).stdout.splitlines()
        ignored = (checkout / "scripts/nightly-ignored-paths").read_text().splitlines()
        if all(any(p == i or (i.endswith("/") and p.startswith(i)) for i in ignored) for p in paths):
            print("Only documentation or snapshots changed")
            return

    env = dict(os.environ, BUILD_NUMBER=number, CI_BASE_REF=base, BABYLOG_NIGHTLY_E2E="critical")
    run("scripts/ci.sh", "--nightly", env=env)
    run("scripts/cloudkit-schema.sh", "--channel", "prod", "--require-prod")
    if verified_main() != head:
        raise RuntimeError("main or CI changed during checks")
    record("uploading", head, number)
    upload = run("scripts/testflight.sh", "--channel", "prod", "--upload-archive", env=env,
                 stdout=subprocess.PIPE)
    print(upload.stdout)
    match = re.search(r"^App Store Connect build ([^ :]+):", upload.stdout, re.M)
    record("shipped", head, number, asc_build_id=match[1] if match else None)
    if base and match:
        try:
            run("scripts/nightly-changelog.py", "--base", base, "--head", head, "--build-id", match[1])
        except subprocess.CalledProcessError:
            print("Uploaded. Release notes failed.")


def nightly(dry):
    history = [json.loads(line) for line in HISTORY.read_text().splitlines()] if HISTORY.exists() else []
    if history and history[-1]["event"] == "uploading":
        raise RuntimeError("Check the last upload in App Store Connect before retrying")
    head = verified_main()
    if not head:
        return
    base = next((r["sha"] for r in reversed(history) if r["event"] == "shipped"), "")
    if head == base:
        print("Already shipped", head)
        return
    minute = int(datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M"))
    previous = max((int(r["build_number"].split(".")[0]) for r in history), default=0)
    number = f"{max(minute, previous)}.{len(history)+1}"
    print("Verified main", head, "build", number)
    if dry:
        return
    if not api("branches/main")["protected"]:
        raise RuntimeError("Refusing to release unprotected main")
    with tempfile.TemporaryDirectory(dir=STATE) as checkout:
        release(head, base, number, Path(checkout))


def install():
    if not api("branches/main")["protected"]:
        raise RuntimeError("Protect main before installing Nightly")
    if not os.getenv("BABYKIT_TEAM_ID"):
        raise RuntimeError("Set BABYKIT_TEAM_ID before installation")
    # launchd must never execute a script from a developer's current branch.
    target = STATE / "nightly.py"
    shutil.copyfile(__file__, target)
    environment = {k: os.environ[k] for k in ("BABYKIT_TEAM_ID", "ASC_ENV", "CKTOOL_ENV") if k in os.environ}
    environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    log = str(STATE / "nightly.log")
    PLIST.parent.mkdir(parents=True, exist_ok=True)
    PLIST.write_bytes(plistlib.dumps(dict(Label=LABEL, EnvironmentVariables=environment,
        ProgramArguments=[sys.executable, "-u", str(target), "run"],
        StartCalendarInterval=[dict(Hour=h, Minute=5) for h in range(0, 24, 6)],
        StandardOutPath=log, StandardErrorPath=log)))
    subprocess.run(["launchctl", "bootstrap", f"gui/{os.getuid()}", str(PLIST)], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["run", "install", "uninstall", "status"])
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    if args.dry_run:
        if args.command != "run":
            parser.error("--dry-run applies only to run")
        nightly(True)
        return
    service = f"gui/{os.getuid()}/{LABEL}"
    if args.command == "status":
        subprocess.run(["launchctl", "print", service])
        return
    if args.command == "uninstall":
        subprocess.run(["launchctl", "bootout", service], check=True)
        PLIST.unlink(missing_ok=True)
        return
    os.umask(0o077)
    STATE.mkdir(parents=True, exist_ok=True)
    with (STATE / "run.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if args.command == "install":
            install()
        else:
            try:
                nightly(False)
            except Exception:
                subprocess.run(["osascript", "-e", 'display notification "Check the Nightly log" with title "BabyKit release failed"'])
                raise


if __name__ == "__main__":
    main()
