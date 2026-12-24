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
from urllib.parse import quote

REPO = "sandwichlegend/babykit"
STATE = Path.home() / ".babykit/nightly"
LABEL = "local.babykit.nightly"
PLIST = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
HISTORY = STATE / "history.jsonl"


OWNER = 205838412
REPO_ID = 1508015706
PUSHED = Path.home() / ".babykit/ci/pushed"
WORKER = "local.babykit.testflight"
WORKER_PLIST = PLIST.with_name(WORKER + ".plist")


def api(path, *args):
    return json.loads(subprocess.check_output(["gh", "api", f"repos/{REPO}/{path}", *args], timeout=60))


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


def release(head, base, number, checkout, request=None):
    def run(*args, **kwargs):
        return subprocess.run(args, cwd=checkout, check=True, text=True, **kwargs)

    run("git", "-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
        "clone", "--quiet", "--single-branch", "--branch", "main", "--no-tags",
        f"https://github.com/{REPO}.git", ".")
    if run("git", "rev-parse", "HEAD", stdout=subprocess.PIPE).stdout.strip() != head:
        raise RuntimeError("main moved before checkout")
    if base and not (request and request.fresh):
        run("git", "merge-base", "--is-ancestor", base, head)
        paths = run("git", "diff", "--name-only", base, head, stdout=subprocess.PIPE).stdout.splitlines()
        ignored = (checkout / "scripts/nightly-ignored-paths").read_text().splitlines()
        if all(any(p == i or (i.endswith("/") and p.startswith(i)) for i in ignored) for p in paths):
            print("Only documentation or snapshots changed")
            return "Skipped documentation or snapshots"

    env = dict(os.environ, BUILD_NUMBER=number, CI_BASE_REF=base, BABYLOG_NIGHTLY_E2E="critical")
    if request:
        request.report("pending", f"Testing and archiving {number}")
    run("scripts/ci.sh", "--nightly", env=env)
    run("scripts/cloudkit-schema.sh", "--channel", "prod", "--require-prod")
    if verified_main() != head or not api("branches/main")["protected"]:
        raise RuntimeError("main or CI changed during checks")
    if request:
        request.before_upload(number)
    record("uploading", head, number)
    upload = run("scripts/testflight.sh", "--channel", "prod", "--upload-archive", env=env,
                 stdout=subprocess.PIPE)
    print(upload.stdout)
    match = re.search(r"^App Store Connect build ([^ :]+):", upload.stdout, re.M)
    record("shipped", head, number, asc_build_id=match[1] if match else None)
    if base and base != head and match:
        try:
            run("scripts/nightly-changelog.py", "--base", base, "--head", head, "--build-id", match[1])
        except subprocess.CalledProcessError:
            print("Uploaded. Release notes failed.")

    return "Uploaded " + number


def nightly(dry, request=None):
    history = [json.loads(line) for line in HISTORY.read_text().splitlines()] if HISTORY.exists() else []
    if history and history[-1]["event"] == "uploading":
        raise RuntimeError("Check the last upload in App Store Connect before retrying")
    head = verified_main()
    if request and head != request.sha:
        raise RuntimeError("Requested main revision is stale or CI pending")
    if not head:
        return
    base = next((r["sha"] for r in reversed(history) if r["event"] == "shipped"), "")
    if head == base and not (request and request.fresh):
        print("Already shipped", head)
        return "Already shipped"
    minute = int(datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M"))
    previous = max((int(r["build_number"].split(".")[0]) for r in history), default=0)
    number = f"{max(minute, previous)}.{len(history)+1}"
    print("Verified main", head, "build", number)
    if dry:
        return
    if not api("branches/main")["protected"]:
        raise RuntimeError("Refusing to release unprotected main")
    with tempfile.TemporaryDirectory(dir=STATE) as checkout:
        return release(head, base, number, Path(checkout), request)


class Request:
    def __init__(self, run):
        self.run = run
        self.sha = run["head_sha"]
        self.id = run["id"]
        self.attempt = run["run_attempt"]
        self.prod = run["path"] == ".github/workflows/nightly.yml"
        self.fresh = self.prod and run["display_title"] == "Nightly fresh"
        self.receipt = STATE / f"upload-{self.id}"

    def report(self, state, message):
        print(self.id, self.sha, state, message, flush=True)
        api("statuses/" + self.sha, "-f", f"context=testflight/{self.id}", "-f", "state=" + state,
            "-f", f"description=Attempt {self.attempt}: {message}")

    def authorized(self):
        r = self.run
        if (r["repository"]["id"] != REPO_ID or (r["head_repository"] or {}).get("id") != REPO_ID
                or r["actor"]["id"] != OWNER or r["triggering_actor"]["id"] != OWNER
                or not re.fullmatch("[0-9a-f]{40}", self.sha)):
            return False
        if self.prod:
            return (r["event"] == "workflow_dispatch" and r["head_branch"] == "main"
                    and r["display_title"] in ("Nightly fresh", "Nightly scheduled")
                    and api("commits/main")["sha"] == self.sha)
        if r["path"] != ".github/workflows/dev-testflight.yml":
            return False
        if r["event"] == "pull_request" and len(r["pull_requests"]) == 1:
            pr = api(f'pulls/{int(r["pull_requests"][0]["number"])}')
            return (pr["state"] == "open" and pr["user"]["id"] == OWNER
                    and pr["head"]["repo"]["id"] == REPO_ID and pr["head"]["sha"] == self.sha
                    and any(label["name"] == "deploy-dev" for label in pr["labels"])
                    and (PUSHED / self.sha).is_file())
        if r["event"] != "workflow_dispatch":
            return False
        branch = api("branches/" + quote(r["head_branch"], safe=""))
        return (branch["commit"]["sha"] == self.sha and
                ((PUSHED / self.sha).is_file() or (r["head_branch"] == "main" and branch["protected"])))

    def waiting(self):
        jobs = api(f"actions/runs/{self.id}/attempts/{self.attempt}/jobs")["jobs"]
        return any(s["name"] == "Wait for trusted Mac" and s["status"] == "in_progress"
                   for job in jobs for s in job["steps"])

    def before_upload(self, number):
        if not self.waiting() or not self.authorized():
            raise RuntimeError("Release cancelled or revision changed")
        self.report("pending", "Uploading " + number)
        # An interrupted upload must be reconciled before asking for a new build.
        with self.receipt.open("x") as f:
            print(self.sha, number, file=f)

    def dev(self):
        number = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M") + f".{self.run['run_number']}"
        with tempfile.TemporaryDirectory(dir=STATE) as checkout:
            def run(*args, **kwargs):
                return subprocess.run(args, cwd=checkout, check=True, **kwargs)

            run("git", "init", "--quiet")
            run("git", "fetch", "--quiet", f"https://github.com/{REPO}.git", self.sha)
            run("git", "checkout", "--quiet", "--detach", self.sha)
            self.report("pending", "Testing Dev " + number)
            run("scripts/test.sh", "--dev")
            self.report("pending", "Checking Dev CloudKit schema")
            run("scripts/cloudkit-schema.sh", "--channel", "dev", "--require-prod")
            self.before_upload(number)
            run("scripts/testflight.sh", "--channel", "dev", env=dict(os.environ, BUILD_NUMBER=number))
        return "Uploaded " + number


def poll():
    for run in api("actions/runs?status=in_progress")["workflow_runs"]:
        if run["path"] not in (".github/workflows/nightly.yml", ".github/workflows/dev-testflight.yml"):
            continue
        request = Request(run)
        claim = STATE / f"claim-{request.id}-{request.attempt}"
        if claim.exists() or not request.waiting():
            continue
        claim.touch(exist_ok=False)
        try:
            if not request.authorized():
                request.report("failure", "Untrusted or stale release request")
                continue
            if request.receipt.exists():
                request.report("failure", "Upload already attempted. Check App Store Connect.")
                continue
            request.report("pending", "Verifying release")
            result = nightly(False, request) if request.prod else request.dev()
        except Exception:
            request.report("failure", "Release failed. Check the private Mac log.")
            raise
        request.report("success", result)
        return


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
    PLIST.write_bytes(plistlib.dumps(dict(Label=LABEL, EnvironmentVariables={"PATH": environment["PATH"]},
        ProgramArguments=[shutil.which("gh"), "workflow", "run", "nightly.yml", "--repo", REPO,
                          "--ref", "main", "-f", "skip_if_unchanged=true"],
        StartCalendarInterval=[dict(Hour=h, Minute=5) for h in range(0, 24, 6)],
        StandardOutPath=log, StandardErrorPath=log)))
    WORKER_PLIST.write_bytes(plistlib.dumps(dict(Label=WORKER, EnvironmentVariables=environment,
        ProgramArguments=[sys.executable, "-u", str(target), "poll"], StartInterval=30,
        StandardOutPath=log, StandardErrorPath=log)))
    for path in (WORKER_PLIST, PLIST):
        subprocess.run(["launchctl", "bootstrap", f"gui/{os.getuid()}", str(path)], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["run", "poll", "install", "uninstall", "status"])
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
        subprocess.run(["launchctl", "print", f"gui/{os.getuid()}/{WORKER}"])
        return
    if args.command == "uninstall":
        subprocess.run(["launchctl", "bootout", service], check=True)
        PLIST.unlink(missing_ok=True)
        if WORKER_PLIST.exists():
            subprocess.run(["launchctl", "bootout", f"gui/{os.getuid()}/{WORKER}"], check=True)
            WORKER_PLIST.unlink()
        return
    os.umask(0o077)
    STATE.mkdir(parents=True, exist_ok=True)
    with (STATE / "run.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if args.command == "install":
            install()
        elif args.command == "poll":
            poll()
        else:
            try:
                nightly(False)
            except Exception:
                subprocess.run(["osascript", "-e", 'display notification "Check the Nightly log" with title "BabyKit release failed"'])
                raise


if __name__ == "__main__":
    main()
