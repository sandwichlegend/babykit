"""Check XCTest ran the requested journeys and compare suites on a full run."""

import argparse
import json
import os
import re
import subprocess
from pathlib import Path


def nodes(tree, kind):
    for node in tree:
        if node["nodeType"] == kind:
            yield node
        else:
            yield from nodes(node.get("children", []), kind)


def read_results(bundles):
    cases = {}
    for bundle in bundles:
        try:
            output = subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle])
        except subprocess.CalledProcessError:
            print(f"Cannot read {bundle}")
            continue
        for case in nodes(json.loads(output)["testNodes"], "Test Case"):
            name = case["nodeIdentifier"].removesuffix("()")
            cases[name] = case
    return cases


def expected_tests():
    for source in Path("App/UITests").glob("*Tests.swift"):
        for method in re.findall(r"^\s*func (test\w+)\(", source.read_text(), re.MULTILINE):
            yield f"{source.stem}/{method}"


def report(cases, selected, smoke, extended):
    failed = set()
    recovered = set()
    known = set()
    seconds = {}
    for name, case in cases.items():
        runs = list(nodes(case.get("children", []), "Repetition")) or [case]
        seconds[name] = sum(run.get("durationInSeconds", 0) for run in runs)
        if case["result"] == "Expected Failure":
            known.add(name)
            print(f"Expected failure: {name}")
        elif case["result"] != "Passed":
            failed.add(name)
            print(f'{name}: {case["result"]}')
            for error in nodes(case.get("children", []), "Failure Message"):
                location = error.get("sourceLocation", {})
                file = Path(location.get("filePath", "")).name
                print(f'  {error["name"]} ({file}:{location.get("lineNumber", "")})')
        elif any(run["result"] == "Failed" for run in runs):
            recovered.add(name)

    if recovered:
        print("Flaky E2E tests (passed on retry):")
        for name in sorted(recovered):
            print(f"  {name}")

    inventory = set(expected_tests())
    expected = set()
    for target in selected:
        matches = {name for name in inventory if name.startswith(target + "/")}
        expected.update(matches or {target})
    if not selected:
        expected = inventory | set(extended)
    missing = expected - cases.keys()
    for name in sorted(missing):
        print(f"No E2E result for {name}")

    if smoke:
        lines = [
            "### E2E comparison", "",
            "Cumulative test seconds include retries. Parallel tests overlap.", "",
            "| Suite | First pass | Final | Test seconds |", "|---|---:|---|---:|",
        ]
        for label, tests in [("Critical", smoke), ("Extended", extended), ("Full", expected | cases.keys())]:
            group = set(tests)
            first = len(group - failed - recovered - known - missing)
            if failed & group:
                verdict = "Failed"
            elif not group or group - cases.keys():
                verdict = "Incomplete"
            else:
                verdict = "Passed"
            duration = sum(seconds.get(name, 0) for name in group)
            lines.append(f"| {label} | {first}/{len(group)} | {verdict} | {duration:.0f} |")
        for name in sorted(missing):
            lines.append(f"\nMissing result: `{name}`")
        for name in sorted(known):
            lines.append(f"\nExpected failure: `{name}`")
        for name in sorted(failed - set(smoke)):
            lines.append(f"\nOutside critical journeys: `{name}`")
        comparison = "\n".join(lines)
        print(comparison)
        if os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
                print(comparison, file=summary)
    return bool(cases) and not missing and not failed


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", action="append", required=True)
    parser.add_argument("--selected", nargs="+", default=[])
    parser.add_argument("--smoke", nargs="+", default=[])
    parser.add_argument("--extended", nargs="+", default=[])
    args = parser.parse_args()
    if not report(read_results(args.bundle), args.selected, args.smoke, args.extended):
        raise SystemExit(1)
