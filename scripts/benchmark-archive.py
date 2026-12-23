#!/usr/bin/env python3
"""Compare unsigned Release archives alongside two critical UI test classes on the runner Mac."""

import argparse
import concurrent.futures
import json
import os
import plistlib
import re
import runpy
import shutil
import statistics
import subprocess
import tempfile
import time
from pathlib import Path


VARIANTS = ["2", "4", "6", "default", "serial"]
TARGETS = ["EditorColdLaunchTests", "EditorCrudTests/testEditExistingEntry"]


def output(*argv):
    return subprocess.check_output(argv, text=True).strip()


def busy_slots(ignore_own=False):
    held = []
    for line in output("scripts/sim.sh", "slots").splitlines():
        if line.endswith(": free"):
            continue
        if ignore_own and line.startswith("slot ") and re.sub(r" \[[^]]+\]$", "", line).endswith(f", {Path.cwd()}"):
            ignore_own = False
            continue
        held.append(line)
    return held


def memory():
    level, compressed, total = map(int, output(
        "sysctl", "-n", "kern.memorystatus_vm_pressure_level", "vm.compressor_bytes_used", "hw.memsize"
    ).split())
    return level, round(100 * compressed / total, 2)


def quiet_host():
    told = False
    while True:
        idle = int(output("iostat", "-n", "0", "-c", "2", "-w", "1").splitlines()[-1].split()[2])
        level, compressed = memory()
        held = busy_slots()
        if not held and idle >= 50 and level <= 1 and compressed <= 25:
            return idle
        if not told:
            print("Waiting for idle slots, normal memory pressure and 50% idle CPU.", *held, flush=True)
            told = True
        time.sleep(10)


def build_steps(log):
    text = log.read_text(errors="replace")
    return {"compile": len(re.findall(r"^SwiftCompile normal \S+ Compiling", text, re.M)),
            "link": len(re.findall(r"^Ld ", text, re.M))}


def archive_command(jobs, cache, archive, version):
    return [
        "xcodebuild", "-derivedDataPath", str(cache),
        *([] if jobs in ("default", "serial") else ["-jobs", jobs]),
        "-project", "App/babylog.xcodeproj", "-scheme", "babylog", "-configuration", "Release",
        "-destination", "generic/platform=iOS", "-archivePath", str(archive),
        f"CURRENT_PROJECT_VERSION={version}", "CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO",
        "CODE_SIGN_IDENTITY=", "PROVISIONING_PROFILE_SPECIFIER=", "archive",
    ]


def validate(archive, version):
    app = archive / "Products/Applications/babylog.app"
    bundles = [app, *app.glob("PlugIns/*.appex"), *app.glob("Watch/*.app"), *app.glob("Watch/*.app/PlugIns/*.appex")]
    ids = set()
    for bundle in bundles:
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        if info["CFBundleVersion"] != version or not (bundle / info["CFBundleExecutable"]).stat().st_size:
            raise ValueError(f"Wrong build number or empty executable in {bundle.name}")
        ids.add(info["CFBundleIdentifier"])
    expected = {"com.sandwichlegend.babykit" + suffix for suffix in ("", ".widgets", ".watchkitapp", ".watchkitapp.widgets")}
    if ids != expected or not any((archive / "dSYMs").glob("*.dSYM")):
        raise ValueError("Missing archive bundle or dSYM")


def timed(command, log):
    with log.open("w") as stream:
        start = time.monotonic()
        status = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT).returncode
        return start, time.monotonic(), status


def trial(variant, cache, archive, version, logs):
    idle = quiet_host()
    load = os.getloadavg()[0]
    ui = ["env", "BABYLOG_E2E_ITERATIONS=1", "BABYLOG_E2E_NICE=0",
          "scripts/e2e-test.sh", "--test-without-building", *TARGETS]
    build = archive_command(variant, cache, archive, version)
    if variant != "serial":
        build = ["nice", "-n", "10", *build]
    ui_log = logs / "ui.log"
    pressure = []
    contention = False

    def archive_run():
        if variant == "serial":
            tests.result()
        return timed(build, logs / "archive.log")

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        tests = pool.submit(timed, ui, ui_log)
        release = pool.submit(archive_run)
        while True:
            pressure.append(memory())
            if busy_slots(ignore_own=not tests.done()):
                contention = True
            if not concurrent.futures.wait([tests, release], timeout=5).not_done:
                break
    u0, u1, ui_status = tests.result()
    a0, a1, archive_status = release.result()
    errors = []
    if ui_status:
        errors.append(f"UI exited {ui_status}")
    if archive_status:
        errors.append(f"Archive exited {archive_status}")
    else:
        try:
            validate(archive, version)
        except (OSError, ValueError, KeyError, plistlib.InvalidFileException) as error:
            errors.append(str(error))
    log = ui_log.read_text(errors="replace")
    workers = re.search(r"E2E: slot \d+ using (\d+) worker", log)
    if not workers or workers[1] != "2" or "falling back to xcodebuild test" in log:
        errors.append("Expected two workers and prebuilt test products")
    results = runpy.run_path("scripts/e2e-results.py")
    cases = results["read_results"](["build/e2e/E2E.xcresult"])
    retries = 0
    for name in results["expected_tests"]():
        if name not in TARGETS and name.split("/")[0] not in TARGETS:
            continue
        case = cases.get(name, {})
        runs = list(results["nodes"](case.get("children", []), "Repetition"))
        retries += max(0, len(runs) - 1)
        if case.get("result") != "Passed":
            errors.append(f"{name} did not pass")
    shared = min(u1, a1) - max(u0, a0)
    return {
        "variant": variant, "total": round(max(u1, a1) - min(u0, a0), 2),
        "archive": round(a1 - a0, 2), "ui": round(u1 - u0, 2),
        "overlap": round(max(0, shared), 2), "gap": round(max(0, -shared), 2),
        "workers": int(workers[1]) if workers else None, "retries": retries, "errors": errors,
        "waited": "E2E: waiting" in log, "contention": contention, "steps": build_steps(logs / "archive.log"),
        "load_before": round(load, 2), "load_after": round(os.getloadavg()[0], 2), "idle_before": idle,
        "peak_pressure": max(level for level, _ in pressure), "peak_compressed_pct": max(pct for _, pct in pressure),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rounds", type=int, default=2, help="Reverse the order in alternate rounds")
    parser.add_argument("--variants", nargs="+", choices=VARIANTS, default=VARIANTS)
    args = parser.parse_args()
    if args.rounds < 1 or len(set(args.variants)) != len(args.variants):
        parser.error("Use positive rounds and distinct variants")
    os.chdir(Path(__file__).resolve().parent.parent)
    destination = Path("build/archive-benchmark") / time.strftime("%Y%m%d-%H%M%S")
    destination.mkdir(parents=True)
    revision = output("git", "rev-parse", "HEAD")
    print(f"Results in {destination} on {revision[:8]}", flush=True)
    quiet_host()
    subprocess.run(["scripts/test.sh", "--xcode-only", "--dev"], check=True)
    rows = []
    with tempfile.TemporaryDirectory() as scratch:
        cache, seed, archive = [Path(scratch) / name for name in ("DerivedData", "seed", "babylog.xcarchive")]
        quiet_host()
        warmup = destination / "warmup.log"
        start, end, code = timed(archive_command("default", cache, archive, "1"), warmup)
        if code:
            raise SystemExit(f"Archive warmup failed. See {warmup}")
        validate(archive, "1")
        steps = build_steps(warmup)
        print(f"Warmup {end - start:.1f}s, steps {steps}", flush=True)
        shutil.rmtree(archive)
        cache.rename(seed)
        for i in range(args.rounds):
            for variant in (reversed(args.variants) if i % 2 else args.variants):
                if output("git", "rev-parse", "HEAD") != revision:
                    raise SystemExit("Revision changed during the benchmark")
                logs = destination / f"{i + 1}-{variant}"
                logs.mkdir()
                # Xcode stores absolute paths. Restore the same warmed cache at the same path for every build.
                subprocess.run(["cp", "-cR", str(seed), str(cache)], check=True)
                print(f"Round {i + 1}, {variant}", flush=True)
                row = trial(variant, cache, archive, str(len(rows) + 2), logs)
                row.update(revision=revision, round=i + 1, warmup_seconds=round(end - start, 2), warmup_steps=steps)
                if not row["steps"]["compile"] or not row["steps"]["link"]:
                    row["errors"].append("Expected Swift compilation and linking")
                print(json.dumps(row), flush=True)
                with (destination / "results.jsonl").open("a") as stream:
                    print(json.dumps(row), file=stream)
                rows.append(row)
                shutil.rmtree(cache)
                if archive.exists():
                    shutil.rmtree(archive)
    incomplete = False
    for variant in args.variants:
        times = [r["total"] for r in rows if r["variant"] == variant
                 and not (r["errors"] or r["waited"] or r["retries"] or r["contention"])]
        if times:
            print(f"{variant}: {len(times)} clean runs, median {statistics.median(times):.1f}s, range {min(times):.1f}–{max(times):.1f}s")
        if len(times) != args.rounds:
            print(f"{variant}: {args.rounds - len(times)} trial(s) failed, waited, retried or overlapped other work")
            incomplete = True
    if incomplete:
        raise SystemExit("Incomplete comparison. See the trial logs.")


if __name__ == "__main__":
    main()
