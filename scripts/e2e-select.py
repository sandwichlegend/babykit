"""Classify changed paths for PRs and for the corresponding push to main."""

import json
import os
import re
import subprocess
import sys
from pathlib import Path

smoke_targets = set(os.environ["SMOKE_TARGETS"].split())
extended_targets = os.environ["EXTENDED_TARGETS"].split()
ipad_classes = set(os.environ["IPAD_CLASSES"].split())
e2e_paths = ["App", "Sources", "Tests/BabylogCoreTests/Fixtures/mango-synthetic.zip"]
fmt_re = re.compile(
    r"%%|%(?:([-+#0]*[0-9]*(?:\.[0-9]+)?(?:hh|h|ll|l|q|L|z|t|j)?[@dDiuUxXoOfFeEgGaAcCsSp]))?"
)


def git_z(*args):
    out = subprocess.check_output(["git", *args], stderr=subprocess.DEVNULL)
    return [p for p in out.decode("utf-8").split("\0") if p]


def git_text(*args):
    return subprocess.check_output(["git", *args], text=True, stderr=subprocess.DEVNULL).strip()


def is_default_xcstrings_value(key, val):
    if val == key:
        return True
    n = 0
    ok = True

    def number(match):
        nonlocal n, ok
        if match.group(0) == "%%":
            return "%%"
        spec = match.group(1)
        if spec is None:
            ok = False
            return match.group(0)
        n += 1
        return f"%{n}${spec}"

    expected = fmt_re.sub(number, key)
    return ok and n >= 2 and val == expected


def xcstrings_overrides(catalog):
    out = {}
    for key, entry in catalog.get("strings", {}).items():
        if not isinstance(entry, dict):
            return None
        en = entry.get("localizations", {}).get("en")
        if en is None:
            continue
        if isinstance(en, dict) and set(en.keys()) == {"stringUnit"}:
            unit = en["stringUnit"]
            if isinstance(unit, dict) and set(unit.keys()).issubset({"state", "value"}):
                val = unit.get("value")
                if isinstance(val, str) and is_default_xcstrings_value(key, val):
                    continue
        out[key] = en
    return out


def xcstrings_only_default_keys(old_ref, new_ref, path):
    try:
        old = json.loads(git_text("show", f"{old_ref}:{path}"))
        if new_ref is None:
            new = json.loads(Path(path).read_text(encoding="utf-8"))
        else:
            new = json.loads(git_text("show", f"{new_ref}:{path}"))
    except (OSError, ValueError, subprocess.CalledProcessError):
        return False
    if old.get("sourceLanguage") != "en" or new.get("sourceLanguage") != "en":
        return False
    old_o, new_o = xcstrings_overrides(old), xcstrings_overrides(new)
    return old_o is not None and old_o == new_o


def is_ipad(target):
    return target.split("/", 1)[0] in ipad_classes


def read_policy():
    rows = {}
    for line in os.environ["AFFECTED_TABLE"].strip().splitlines():
        tier, prefix, *targets = line.split()
        if tier not in ("pr", "defer", "skip") or bool(targets) == (tier == "skip"):
            raise SystemExit(f"Invalid E2E policy: {line}")
        if prefix in rows:
            raise SystemExit(f"Duplicate E2E path: {prefix}")
        if prefix.startswith("App/UITests/") and tier != "pr":
            raise SystemExit(f"UI tests must run on the PR: {prefix}")
        rows[prefix] = tier, set(targets)
    return rows


def check_table():
    targets = smoke_targets.union(extended_targets, *(tests for _, tests in rows.values()))
    unknown = targets - methods - classes - {"SMOKE"}
    files = set(git_z("ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "App", "Sources"))
    files -= set(git_z("ls-files", "-z", "--deleted", "--", "App", "Sources"))
    prefixes = (*rows, "App/babylog.xcodeproj/", "App/SnapshotTests/__Snapshots__/")
    unmapped = {f for f in files if not f.startswith(prefixes)}
    for name in sorted(unknown):
        print(f"Unknown E2E target: {name}", file=sys.stderr)
    for name in sorted(unmapped):
        print(f"Map {name} to pr, defer or skip in scripts/e2e-test.sh", file=sys.stderr)
    if unknown or unmapped:
        raise SystemExit(1)


def normalize(targets):
    return {t for t in targets if "/" not in t or t.split("/")[0] not in targets}


def subtract(targets, covered):
    remaining = set()
    for target in normalize(targets) - covered:
        if target.split("/")[0] in covered:
            continue
        tests = {m for m in methods if m.startswith(target + "/")}
        remaining.update(tests - covered if tests & covered else {target})
    return remaining


def select(base, end=None):
    files = set(git_z("diff", "-z", "--name-only", "--no-renames", base, *([end] if end else []), "--", *e2e_paths))
    if not end:
        files.update(git_z("ls-files", "-z", "--others", "--exclude-standard", "--", *e2e_paths))
    blocking, deferred, required, reasons = set(), set(), set(), set()
    for path in files:
        if path == "App/iOS/Localizable.xcstrings" and xcstrings_only_default_keys(base, end, path):
            continue
        matches = [row for prefix, row in rows.items() if path.startswith(prefix)]
        if not matches:
            blocking.add("SMOKE")
            reasons.add("unmapped")
        for tier, targets in matches:
            if tier == "defer":
                deferred.update(targets)
            elif tier == "pr":
                blocking.update(targets)
                if "SMOKE" in targets:
                    reasons.add("shared")
                elif path.startswith("App/UITests/"):
                    required.update(targets)
                    reasons.add("edited-ui-tests")
                else:
                    required.update(t for t in targets if "/" in t or is_ipad(t))
                    reasons.add("ipad" if all(map(is_ipad, targets)) else "interaction")

    # Shared changes use the same smoke scope as full-width PRs on main.
    # Keep explicit interactions, edited test classes and iPad coverage.
    if "SMOKE" in blocking:
        return normalize(smoke_targets | required), set(), reasons
    if "SMOKE" in deferred:
        deferred = smoke_targets
    return normalize(blocking), subtract(deferred, blocking), reasons


def select_since(mode, ref, strict):
    try:
        base = git_text("rev-parse", "--verify", "--end-of-options", f"{ref}^{{commit}}")
        fork = git_text("merge-base", base, "HEAD")
    except subprocess.CalledProcessError:
        fork = None
    if not fork or (strict and fork != base):
        print("E2E: missing or unrelated base, running critical journeys")
        if mode == "affected":
            print("E2E policy: ui-risk (missing-base)")
        return smoke_targets

    blocking, deferred, reasons = select(fork)
    if mode == "affected":
        if blocking:
            print(f"E2E policy: ui-risk ({', '.join(sorted(reasons))})")
        else:
            print(f"E2E policy: regular ({'deferred-to-main' if deferred else 'none'})")
        for family, ipad in (("iPhone", False), ("iPad", True)):
            targets = sorted(t for t in deferred if is_ipad(t) == ipad)
            if targets:
                print(f"E2E deferred: {family}", *targets)
        return blocking

    if strict:
        # A single push may contain multiple PRs or the commits of one rebased PR.
        commits = git_text("rev-list", "--first-parent", "--reverse", f"{base}..HEAD").splitlines()
        if len(commits) > 1:
            for parent, commit in zip([base] + commits, commits):
                deferred.update(select(parent, commit)[1])
    return normalize(deferred)


rows = read_policy()
classes = {source.stem for source in Path("App/UITests").glob("*Tests.swift")}
methods = {
    f"{source.stem}/{method}"
    for source in Path("App/UITests").glob("*Tests.swift")
    for method in re.findall(r"^\s*func (test\w+)\(", source.read_text(), re.MULTILINE)
}
if sys.argv[1] == "check-table":
    check_table()
else:
    for target in sorted(select_since(sys.argv[1], sys.argv[2], sys.argv[3] == "1")):
        print("selected", target)
