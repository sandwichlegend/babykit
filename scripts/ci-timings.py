#!/usr/bin/env python3
"""Measure BabyLog CI and Nightly time from GitHub Actions, including previous attempts."""
import argparse
import collections
import concurrent.futures
import datetime
import json
import math
import re
import statistics
import subprocess

TARGET = {"regular PR": 120, "UI PR": 240, "Nightly": 600}


def timestamp(value):
    if value:
        return int(datetime.datetime.fromisoformat(value[:19]).replace(tzinfo=datetime.timezone.utc).timestamp())


def elapsed(start, end):
    if start is not None and end is not None and end >= start:
        return int(end - start)


def api(path):
    return json.loads(subprocess.check_output(["gh", "api", f"repos/{{owner}}/{{repo}}/actions/{path}"], timeout=60))


def job_log(job):
    try:
        return subprocess.check_output(
            ["gh", "api", "--allow-escape-sequences", f"repos/{{owner}}/{{repo}}/actions/jobs/{job['id']}/logs"],
            text=True, errors="replace", timeout=60, stderr=subprocess.PIPE,
        )
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
        return ""


def signals(log):
    """Use output lines only. GitHub echoes every shell branch in its Run group."""
    times = {}
    failed, recovered = set(), set()
    slot_wait = 0
    retries_s = 0
    waiting = None
    buffered_ipad = False
    in_command = False
    for line in log.splitlines():
        match = re.match(r"^\ufeff?(\d{4}-\d\d-\d\dT[0-9:]{8})(?:\.\d+)?Z (.*)", line)
        if not match:
            continue
        text = match[2]
        if text.startswith("##[group]Run "):
            in_command = True
        if in_command:
            if text.startswith("##[endgroup]"):
                in_command = False
            continue
        now = timestamp(match[1])
        if text.startswith("E2E: waiting") and waiting is None:
            waiting = now
        # Some builds are quiet until they finish. The first later marker only bounds that wait.
        if waiting is not None and text.startswith(("E2E: slot ", "Slimming ", "Booting the simulator", "Already slim.")):
            slot_wait += now - waiting
            waiting = None
        if text.startswith(("E2E tests skipped:", "E2E policy: regular")):
            times["mode"] = "skip"
        if text.startswith(("E2E policy: ui-risk", "E2E: iPhone ", "E2E: iPad Layout", "E2E: running ")):
            times["mode"] = "run"
        if re.match(r"E2E: slot \d+ using ", text):
            times["mode"] = "run"
            times["ui_start"] = now
        if text.startswith("E2E: iPad output"):
            # Parallel iPad logs are replayed after both workers finish. Serial logs arrive live.
            buffered_ipad = True
            times["ui_end"] = now
        if not buffered_ipad and "ui_start" in times and "elapsed -- Testing started completed" in text:
            times["ui_end"] = now
        if text.startswith("Archiving com."):
            times["archive_start"] = now
        if text.startswith("Archived "):
            times["archive_end"] = now
        if text.startswith("Uploaded com."):
            times["uploaded"] = now
        if text.startswith("App Store Connect build ") and text.endswith(", VALID."):
            times["valid"] = now
        if text.startswith(("Nightly already shipped ", "Only docs or snapshot baselines changed")) and "Skipping" in text:
            times["noop"] = True
        if m := re.match(r"Test case '(\w+)\.(test\w+)\(\)' (?:passed|failed) on .*?\(([\d.]+) seconds\)", text):
            name = f"{m[1]}/{m[2]}"
            if name in failed:
                retries_s += float(m[3])
            if " failed on " in text:
                failed.add(name)
        if m := re.match(r" *(\w+Tests/test\w+)(?:\(\))?: (?:Failed|XCT)", text):
            failed.add(m[1])
        if m := re.fullmatch(r"  (\w+Tests/test\w+)(?:\(\))?", text):
            recovered.add(m[1])
    times["retry_test_s"] = round(retries_s, 1)
    times["failed_ui"] = sorted(failed | recovered)
    times["recovered"] = sorted(recovered)
    times["slot_wait"] = slot_wait
    times["waiting"] = waiting
    return times


def attempt(meta, jobs, start, fetch_log):
    active = []
    for job in jobs:
        if job["name"] not in {"ci", "App tests", "nightly"} and not job["name"].startswith("Fast checks"):
            continue
        if job["conclusion"] == "skipped":
            continue
        # Reruns of failed jobs carry the original successful jobs and their original start times.
        if meta["run_attempt"] > 1 and job.get("started_at") and timestamp(job["started_at"]) < start:
            continue
        active.append(job)
    row = dict(attempt=meta["run_attempt"], result=meta.get("conclusion") or meta["status"],
               start=start, end=None, seconds=None, notes=[])
    if not active or any(not job.get("started_at") or not job.get("completed_at") for job in active):
        return row

    last = max(active, key=lambda j: j["completed_at"])
    end = timestamp(last["completed_at"])
    row.update(end=end, seconds=elapsed(start, end), last_job=last["name"],
               dispatch_s=elapsed(start, timestamp(last["created_at"])),
               runner_s=elapsed(timestamp(last["created_at"]), timestamp(last["started_at"])))
    ci = next((job for job in active if job["name"] in {"ci", "App tests", "nightly"}), None)
    if not ci:
        return row
    steps = [s for s in ci["steps"] if s["conclusion"] != "skipped"]

    def step_seconds(prefix):
        step = next((s for s in steps if s["name"].startswith(prefix)), None)
        if step:
            return elapsed(timestamp(step.get("started_at")), timestamp(step.get("completed_at")))

    log = fetch_log(ci)
    if not log:
        row["notes"].append("missing job log")
    info = signals(log)
    row.update(mode=info.get("mode"), build_s=step_seconds("Build and run BabylogAppTests"),
               failed_ui=info["failed_ui"], recovered=info["recovered"], retry_test_s=info["retry_test_s"])
    wait = info["slot_wait"]
    if info["waiting"] is not None:
        wait += timestamp(ci["completed_at"]) - info["waiting"]
    row["slot_wait_upper_s"] = wait

    a, b = info.get("archive_start"), info.get("archive_end")
    u, v = info.get("ui_start"), info.get("ui_end")
    row["ui_s"] = elapsed(u, v)
    if info.get("mode") == "skip":
        row["ui_s"] = 0
    if ci["name"] == "nightly":
        row["noop"] = info.get("noop", False) or (
            ci["conclusion"] == "success"
            and any(s["name"].startswith("Skip when") for s in steps)
            and not any(s["name"].startswith(("Run full checks", "Run checks", "scripts/ci.sh", "Upload to TestFlight")) for s in steps)
        )
        row["archive_s"] = elapsed(a, b)
        if row["archive_s"] is not None and u and v:
            overlap = max(0, min(b, v) - max(a, u))
            row["overlap_s"] = int(overlap)
            row["ui_archive_s"] = int(row["ui_s"] + row["archive_s"] - overlap)
        row["uploaded"] = info.get("uploaded")
        row["valid"] = info.get("valid")
        row["apple_s"] = elapsed(row["uploaded"], row["valid"])
        if v and b:
            row["export_s"] = elapsed(max(v, b), row["uploaded"])
        if u:
            row["before_ui_s"] = elapsed(timestamp(ci["started_at"]), u)
        if not row["noop"] and ci["conclusion"] == "success" and not row["valid"]:
            row["notes"].append("availability unconfirmed")
    return row


def analyze(run, attempts):
    start = timestamp(run["created_at"])
    last = attempts[-1]
    result = run.get("conclusion") or run["status"]
    if result == "skipped" or last.get("noop"):
        group = "skipped"
    elif run["path"].endswith("nightly.yml"):
        group = "Nightly"
    elif run["event"] == "pull_request":
        mode = next((r["mode"] for r in attempts if r.get("mode")), None)
        group = {"skip": "regular PR", "run": "UI PR"}.get(mode, "unclassified PR")
    elif run["event"] == "push":
        group = "main"
    else:
        group = "manual CI"
    seconds = elapsed(start, last["end"])
    notes = [note for a in attempts for note in a["notes"]]
    gaps = None
    if seconds is not None and all(a["seconds"] is not None for a in attempts):
        gaps = seconds - sum(a["seconds"] for a in attempts)
    if group != "skipped" and (len(attempts) != run["run_attempt"] or any(a["seconds"] is None for a in attempts)):
        notes.append("incomplete attempts")
    if group == "unclassified PR":
        notes.append("no UI decision")
    return dict(group=group, number=run["run_number"], url=run["html_url"], result=result,
                seconds=seconds, gaps_s=gaps, upload_s=elapsed(start, last.get("uploaded")),
                available_s=elapsed(start, last.get("valid")), notes=sorted(set(notes)), attempts=attempts)


def fetch(run):
    attempts = []
    if not run["path"].endswith(("/ci.yml", "/nightly.yml")):
        raise ValueError(f"Unsupported workflow: {run['path']}")
    for n in range(1, run["run_attempt"] + 1):
        path = f"runs/{run['id']}/attempts/{n}"
        meta = api(path) if run["run_attempt"] > 1 else run
        start = timestamp(run["created_at"])
        if n > 1:
            start = min(timestamp(meta["created_at"]), timestamp(meta.get("run_started_at")) or math.inf)
        jobs = api(path + "/jobs?per_page=100")["jobs"]
        attempts.append(attempt(meta, jobs, start, job_log))
    return analyze(run, attempts)


def summary(rows):
    groups = collections.defaultdict(list)
    for r in rows:
        groups[r["group"]].append(r)
    for group, items in sorted(groups.items()):
        counts = collections.Counter(r["result"] for r in items)
        qualified = [r for r in items if r["result"] == "success" and not r["notes"] and group != "skipped"]
        times = sorted(r["seconds"] for r in qualified)
        yield dict(group=group, results=dict(counts), first_pass=sum(len(r["attempts"]) == 1 for r in qualified),
                   n=len(times), median=statistics.median(times) if times else None,
                   p90=times[math.ceil(.9 * len(times)) - 1] if times else None, target=TARGET.get(group))


def duration(s):
    if s is None:
        return "-"
    m, s = divmod(round(s), 60)
    return f"{m}m {s:02}s" if m else f"{s}s"


def markdown(rows):
    print("| Cohort | Results | First attempt passes | Timed | Median | p90 | Target |")
    print("|---|---|---:|---:|---:|---:|---:|")
    for item in summary(rows):
        results = ", ".join(f"{n} {key}" for key, n in item["results"].items())
        n = item["n"]
        print(f"| {item['group']} | {results} | {item['first_pass']} | {n} | {duration(item['median'])} | {duration(item['p90'])} | {duration(item['target'])} |")
    print("\nOnly complete, successful runs count toward latency. With fewer than ten, p90 is the maximum.")
    print("\n| Run | Result | Total | Upload | VALID | Attempts and waits |")
    print("|---|---|---:|---:|---:|---|")
    for r in rows:
        details = []
        if r["gaps_s"]:
            details.append(f"Between attempts {duration(r['gaps_s'])}")
        for a in r["attempts"]:
            fields = [f"#{a['attempt']} {a['result']} {duration(a['seconds'])}"]
            if a.get("last_job", "").startswith("Fast checks"):
                fields.append("fast checks finished last")
            for label, key in [("dispatch", "dispatch_s"), ("runner", "runner_s"), ("slot ≤", "slot_wait_upper_s"),
                               ("build", "build_s"), ("before UI", "before_ui_s"), ("UI", "ui_s"),
                               ("archive", "archive_s"), ("overlap", "overlap_s"), ("UI + archive wall", "ui_archive_s"),
                               ("to upload after checks", "export_s"), ("Apple", "apple_s")]:
                if a.get(key):
                    fields.append(f"{label} {duration(a[key])}")
            if a.get("failed_ui"):
                fields.append(f"{len(a['failed_ui'])} UI failures, {len(a['recovered'])} recovered")
            if a.get("retry_test_s"):
                fields.append(f"observed retry work {duration(a['retry_test_s'])}")
            details.append(", ".join(fields))
        result = ", ".join([r["result"], *r["notes"]])
        print(f"| [{r['group']} {r['number']}]({r['url']}) | {result} | {duration(r['seconds'])} | {duration(r['upload_s'])} | {duration(r['available_s'])} | {'<br>'.join(details)} |")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workflow", choices=["ci"])
    parser.add_argument("--limit", type=int, default=20, help="Latest runs per workflow (1 to 100)")
    parser.add_argument("--run", action="append", type=int, help="GitHub Actions run ID, repeatable")
    parser.add_argument("--json", action="store_true", help="Output structured run details and summary")
    args = parser.parse_args()
    if not 1 <= args.limit <= 100:
        parser.error("--limit must be between 1 and 100")
    if args.run and args.workflow:
        parser.error("Choose --run or --workflow")
    if args.run:
        runs = [api(f"runs/{rid}") for rid in dict.fromkeys(args.run)]
    else:
        workflows = [args.workflow] if args.workflow else ["ci"]
        runs = [run for w in workflows for run in api(f"workflows/{w}.yml/runs?per_page={args.limit}")["workflow_runs"]]
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        rows = list(pool.map(fetch, runs))
    if args.json:
        print(json.dumps({"summary": list(summary(rows)), "runs": rows}, indent=2))
    else:
        markdown(rows)


if __name__ == "__main__":
    main()
