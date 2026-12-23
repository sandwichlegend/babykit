#!/usr/bin/env python3
"""Verify accessibility identifiers queried by App/UITests still exist in App/.

Known static limit: broad interpolated prefixes in App/ (such as `data.chart.\\(`,
`emoji.\\(`, and `intelligence.ack.\\(`) can mask renames of narrower sibling IDs under
the same prefix; E2E remains the source of truth for those.
"""

from __future__ import annotations

import bisect
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_DIR = ROOT / "App"
UI_TESTS_DIR = APP_DIR / "UITests"
EXCLUDED_APP_SUBDIRS = {"UITests", "AppTests", "SnapshotTests"}

# Helpers in App/UITests/ that prepend a fixed accessibility ID prefix to their first string arg.
PREFIX_HELPERS = {
    "timerBarButton": "timerBar.",
    "timerCard": "timerBar.card.",
    "field": "field.",
    "summary": "home.summary.",
    "summaryText": "home.summary.",
    "revealedSummary": "home.summary.",
    "openDetail": "data.open.",
    "stat": "feeding.stat.",
}

# Identifiers intentionally asserted absent in UI tests (e.g. removed UI elements).
REMOVED_IDS = {"home.goalsCard"}

# Dotted literals in App/UITests/ that are not standalone accessibility IDs (e.g. suffixes
# interpolated into a full ID elsewhere in the test).
IGNORED_LITERALS = {"custom.sample-category-tummy-time"}

NON_ID_PREFIXES = ("com.", "group.", "org.", "net.", "io.", "apple.")
FILE_EXTENSIONS = (
    ".zip",
    ".plist",
    ".json",
    ".csv",
    ".png",
    ".swift",
    ".txt",
    ".store",
    ".sqlite",
    ".ckdb",
)

ID_START_RE = re.compile(r"^[a-z][a-zA-Z0-9_-]*\.")
DECIMAL_RE = re.compile(r"^[0-9]+\.[0-9]+$")
CALL_PREFIX = r"(?:(?<![A-Za-z0-9_.])|\bself\.)"
PREFIX_HELPER_RE = re.compile(CALL_PREFIX + r"(" + "|".join(PREFIX_HELPERS) + r")\s*\(")
PREDICATE_LITERAL_RE = re.compile(
    r"\bidentifier\s*(?:(==|!=)(?:\[[^\]]+\])?|\s+(BEGINSWITH)(?:\[[^\]]+\])?)\s*'([^']+)'"
)
PREDICATE_PLACEHOLDER_RE = re.compile(
    r"\bidentifier\s*(?:(==|!=)(?:\[[^\]]+\])?|\s+(BEGINSWITH)(?:\[[^\]]+\])?)\s*%@"
)
FORMAT_SPEC_RE = re.compile(r"%%|%[@KdfisuxXoOeEgGaAcCp]|%l[dfiuxXo]")


def advance_string(text: str, start: int) -> tuple[int, str, bool, str | None]:
    n = len(text)
    i = start + 1
    buf: list[str] = []
    interpolated = False
    prefix: str | None = None

    while i < n:
        ch = text[i]
        if ch == "\\":
            if i + 1 < n and text[i + 1] == "(":
                if not interpolated:
                    interpolated = True
                    prefix = "".join(buf)
                i += 2
                depth = 1
                while i < n and depth > 0:
                    pc = text[i]
                    if pc == '"':
                        i, _, _, _ = advance_string(text, i)
                        continue
                    if pc == "(":
                        depth += 1
                    elif pc == ")":
                        depth -= 1
                    i += 1
                continue
            if i + 1 < n:
                buf.append(text[i : i + 2])
                i += 2
            else:
                i += 1
            continue
        if ch == '"':
            return i + 1, "".join(buf), interpolated, prefix
        buf.append(ch)
        i += 1
    return n, "".join(buf), interpolated, prefix


def skip_string(text: str, start: int) -> int:
    if text[start : start + 3] == '"""':
        end = text.find('"""', start + 3)
        return len(text) if end == -1 else end + 3
    end, _, _, _ = advance_string(text, start)
    return end


def strip_comments(text: str) -> str:
    out = list(text)
    n = len(text)
    i = 0
    while i < n:
        ch = text[i]
        if ch == '"':
            i = skip_string(text, i)
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                out[i] = " "
                i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            depth = 1
            out[i] = " "
            out[i + 1] = " "
            i += 2
            while i < n and depth > 0:
                if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
                    depth += 1
                    out[i] = " "
                    out[i + 1] = " "
                    i += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    out[i] = " "
                    out[i + 1] = " "
                    i += 2
                else:
                    if out[i] != "\n":
                        out[i] = " "
                    i += 1
            continue
        i += 1
    return "".join(out)


def scan_strings(code: str) -> list[tuple[int, int, str, bool, str | None]]:
    results: list[tuple[int, int, str, bool, str | None]] = []
    n = len(code)
    i = 0
    while i < n:
        if code[i] == '"':
            if code[i : i + 3] == '"""':
                end = code.find('"""', i + 3)
                i = n if end == -1 else end + 3
                continue
            end, inner, interpolated, prefix = advance_string(code, i)
            results.append((i, end, inner, interpolated, prefix))
            i = end
            continue
        i += 1
    return results


def balanced_slice(code: str, open_end: int, open_ch: str, close_ch: str) -> str:
    n = len(code)
    depth = 1
    i = open_end
    while i < n and depth > 0:
        ch = code[i]
        if ch == '"':
            i = skip_string(code, i)
            continue
        if ch == open_ch:
            depth += 1
        elif ch == close_ch:
            depth -= 1
        i += 1
    return code[open_end : max(open_end, i - 1)]


def read_swift_expr(code: str, start: int) -> str:
    n = len(code)
    i = start
    while i < n and code[i].isspace():
        i += 1
    expr_start = i
    depth = 0
    while i < n:
        ch = code[i]
        if ch == '"':
            i = skip_string(code, i)
            continue
        if ch in "([{":
            depth += 1
            i += 1
            continue
        if ch in ")]}":
            if depth == 0:
                break
            depth -= 1
            i += 1
            continue
        if depth == 0:
            if ch in ",;":
                break
            if ch == "\n":
                j = i + 1
                while j < n and code[j].isspace():
                    j += 1
                if j < n and code[j] in "?:+{":
                    i = j
                    continue
                break
        i += 1
    return code[expr_start:i]


def split_top_level_args(expr: str, base_offset: int = 0) -> list[tuple[int, str]]:
    args: list[tuple[int, str]] = []
    n = len(expr)
    depth = 0
    arg_start = 0
    i = 0
    while i < n:
        ch = expr[i]
        if ch == '"':
            i = skip_string(expr, i)
            continue
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            args.append((base_offset + arg_start, expr[arg_start:i]))
            arg_start = i + 1
        i += 1
    if arg_start < n or args:
        args.append((base_offset + arg_start, expr[arg_start:]))
    return args


def strip_arg_label(arg: str, arg_offset: int, label: str) -> tuple[int, str] | None:
    match = re.match(rf"\s*{re.escape(label)}\s*:\s*", arg)
    if not match:
        return None
    return arg_offset + match.end(), arg[match.end() :]


def parse_bare_string(arg: str, arg_offset: int) -> tuple[int, int, str, bool, str | None] | None:
    stripped_leading = len(arg) - len(arg.lstrip())
    trimmed = arg.strip()
    if not trimmed.startswith('"') or trimmed.startswith('"""'):
        return None
    end_rel, inner, interpolated, prefix = advance_string(trimmed, 0)
    if end_rel != len(trimmed):
        return None
    abs_start = arg_offset + stripped_leading
    return abs_start, abs_start + end_rel, inner, interpolated, prefix


def parse_first_string_arg(
    code: str, start_after_open: int
) -> tuple[int, int, str, bool, str | None] | None:
    i = start_after_open
    n = len(code)
    while i < n and code[i].isspace():
        i += 1
    if i >= n or code[i] != '"' or code[i : i + 3] == '"""':
        return None
    end, inner, interpolated, prefix = advance_string(code, i)
    return i, end, inner, interpolated, prefix


def is_accessibility_id(value: str, *, allow_prefix: bool = False) -> bool:
    if not value or any(c.isspace() or c in "/:?\\'\"" for c in value):
        return False
    if value.startswith(".") or DECIMAL_RE.match(value):
        return False
    if not allow_prefix and value.endswith("."):
        return False
    lower = value.lower()
    if lower.startswith(NON_ID_PREFIXES) or lower.endswith(FILE_EXTENSIONS):
        return False
    return bool(ID_START_RE.match(value))


def add_defined_strings(expr: str, exact_ids: set[str], interp_prefixes: set[str]) -> None:
    for _, _, inner, interpolated, prefix in scan_strings(expr):
        if interpolated:
            if prefix and is_accessibility_id(prefix, allow_prefix=True):
                interp_prefixes.add(prefix)
        elif inner and is_accessibility_id(inner):
            exact_ids.add(inner)


def collect_defined_ids_from_sources(sources: list[str]) -> tuple[set[str], set[str]]:
    exact_ids: set[str] = set()
    interp_prefixes: set[str] = set()

    for raw in sources:
        code = strip_comments(raw)
        for match in re.finditer(r"\.accessibilityIdentifier\s*\(", code):
            expr = balanced_slice(code, match.end(), "(", ")")
            add_defined_strings(expr, exact_ids, interp_prefixes)

        for match in re.finditer(r"\baccessibilityID\s*(?::|=(?!=))", code):
            expr = read_swift_expr(code, match.end())
            add_defined_strings(expr, exact_ids, interp_prefixes)

    return exact_ids, interp_prefixes


def line_starts(text: str) -> list[int]:
    starts = [0]
    pos = text.find("\n")
    while pos != -1:
        starts.append(pos + 1)
        pos = text.find("\n", pos + 1)
    return starts


def line_number(starts: list[int], offset: int) -> int:
    return bisect.bisect_right(starts, offset)


def extract_ui_test_queries_from_code(raw: str) -> list[tuple[int, str, bool]]:
    code = strip_comments(raw)
    starts = line_starts(code)
    consumed_spans: set[tuple[int, int]] = set()
    queries: list[tuple[int, str, bool]] = []

    def add(offset: int, value: str, is_prefix: bool) -> None:
        if value in REMOVED_IDS or value in IGNORED_LITERALS:
            return
        if is_accessibility_id(value, allow_prefix=is_prefix):
            queries.append((line_number(starts, offset), value, is_prefix))

    for match in PREFIX_HELPER_RE.finditer(code):
        parsed = parse_first_string_arg(code, match.end())
        if not parsed:
            continue
        str_lo, str_hi, inner, interpolated, prefix = parsed
        consumed_spans.add((str_lo, str_hi))
        base = PREFIX_HELPERS[match.group(1)]
        if interpolated:
            add(match.start(), base + (prefix or ""), True)
        else:
            add(match.start(), base + inner, inner.endswith("."))

    for match in re.finditer(r"\bNSPredicate\s*\(", code):
        expr_start = match.end()
        expr = balanced_slice(code, expr_start, "(", ")")
        args = split_top_level_args(expr, expr_start)
        if not args:
            continue

        fmt_arg = strip_arg_label(args[0][1], args[0][0], "format")
        if not fmt_arg:
            continue
        fmt_lit = parse_bare_string(fmt_arg[1], fmt_arg[0])
        if not fmt_lit:
            continue
        fmt_lo, fmt_hi, fmt, _, _ = fmt_lit
        consumed_spans.add((fmt_lo, fmt_hi))

        placeholder_args: list[tuple[int, str]]
        if len(args) == 2:
            array_arg = strip_arg_label(args[1][1], args[1][0], "argumentArray")
            if array_arg:
                val_offset, val = array_arg
                lead = len(val) - len(val.lstrip())
                trimmed = val.strip()
                if trimmed.startswith("[") and trimmed.endswith("]"):
                    placeholder_args = split_top_level_args(trimmed[1:-1], val_offset + lead + 1)
                else:
                    placeholder_args = []
            else:
                placeholder_args = args[1:]
        else:
            placeholder_args = args[1:]

        parsed_placeholder_args: list[tuple[int, int, str, bool, str | None] | None] = []
        for arg_offset, arg_text in placeholder_args:
            lit = parse_bare_string(arg_text, arg_offset)
            if lit:
                consumed_spans.add((lit[0], lit[1]))
            parsed_placeholder_args.append(lit)

        for pm in PREDICATE_LITERAL_RE.finditer(fmt):
            clause_is_prefix = bool(pm.group(2))
            val = pm.group(3)
            add(match.start(), val, clause_is_prefix or val.endswith("."))

        for pm in PREDICATE_PLACEHOLDER_RE.finditer(fmt):
            arg_idx = sum(
                1 for m in FORMAT_SPEC_RE.finditer(fmt[: pm.start()]) if m.group(0) != "%%"
            )
            if arg_idx < len(parsed_placeholder_args) and parsed_placeholder_args[arg_idx]:
                arg_lo, _, arg_inner, arg_interp, arg_prefix = parsed_placeholder_args[arg_idx]
                clause_is_prefix = bool(pm.group(2))
                if arg_interp:
                    if arg_prefix:
                        add(arg_lo, arg_prefix, True)
                else:
                    add(arg_lo, arg_inner, clause_is_prefix or arg_inner.endswith("."))

    for lo, hi, inner, interpolated, prefix in scan_strings(code):
        if (lo, hi) in consumed_spans:
            continue
        if interpolated:
            if prefix:
                add(lo, prefix, True)
        else:
            add(lo, inner, inner.endswith("."))

    return queries


def id_exists(
    queried: str, is_prefix: bool, exact_ids: set[str], interp_prefixes: set[str]
) -> bool:
    if is_prefix or queried.endswith("."):
        return any(eid.startswith(queried) for eid in exact_ids) or any(
            p.startswith(queried) or queried.startswith(p) for p in interp_prefixes
        )
    return queried in exact_ids or any(queried.startswith(p) for p in interp_prefixes)


def find_missing_ids(
    app_sources: list[str], ui_test_sources: list[tuple[str, str]]
) -> list[tuple[str, int, str]]:
    exact_ids, interp_prefixes = collect_defined_ids_from_sources(app_sources)
    missing: list[tuple[str, int, str]] = []
    seen_missing: set[tuple[str, int, str]] = set()

    for rel, code in ui_test_sources:
        for lineno, queried, is_prefix in extract_ui_test_queries_from_code(code):
            if not id_exists(queried, is_prefix, exact_ids, interp_prefixes):
                key = (rel, lineno, queried)
                if key not in seen_missing:
                    seen_missing.add(key)
                    missing.append(key)

    return sorted(missing)


def run_self_tests() -> int:
    def missing_ids(app_code: str, test_code: str) -> list[str]:
        return sorted(q for _, _, q in find_missing_ids([app_code], [("Test.swift", test_code)]))

    # 1. XCTAssertFalse(...exists) catches a renamed real ID while REMOVED_IDS still passes.
    assert missing_ids(
        '.accessibilityIdentifier("data.ask.v2")',
        'XCTAssertFalse(element("data.ask").exists)\nXCTAssertFalse(element("home.goalsCard").exists)',
    ) == ["data.ask"]

    # 2. Unrelated string literals (SF Symbol / UserDefaults key) do not mask deleted IDs.
    assert missing_ids(
        'let symbol = "chart.bar.fill"\nUserDefaults.standard.bool(forKey: "data.ask")',
        'app.buttons["data.ask"].tap()\napp.images["chart.bar.fill"].tap()',
    ) == ["chart.bar.fill", "data.ask"]

    # 3. Multi-line accessibilityID argument and computed property are recognized.
    assert (
        missing_ids(
            """
            Row(
                accessibilityID:
                    "home.entry.\\(dayKey)"
            )
            var accessibilityID: String {
                "home.computed.id"
            }
            """,
            """
            let row = app.buttons["home.entry.2026-06-17"]
            let comp = app.staticTexts["home.computed.id"]
            """,
        )
        == []
    )

    # 4. NSPredicate placeholder alignment, BEGINSWITH, !=, non-ID args, and compound clauses.
    assert missing_ids(
        '.accessibilityIdentifier("home.entry.\\(day)")',
        """
        _ = NSPredicate(format: "identifier BEGINSWITH %@", "home.typo.")
        _ = NSPredicate(format: "label == %@ AND identifier == %@", baby, "missing.id")
        _ = NSPredicate(format: "identifier == %@ AND label == %@", idVar, "v1.0")
        _ = NSPredicate(format: "identifier == %@ OR identifier != %@", "missing.a", "missing.b")
        _ = NSPredicate(format: "identifier == 'missing.lit' OR identifier BEGINSWITH 'missing.pre.'")
        """,
    ) == ["home.typo.", "missing.a", "missing.b", "missing.id", "missing.lit", "missing.pre."]

    # 5. Non-dotted interpolated prefix does not mask dotted IDs.
    assert missing_ids(
        '.accessibilityIdentifier("v\\(n)")',
        'app.buttons["v.missing"].tap()',
    ) == ["v.missing"]

    # 6. Variables, new helpers, ternaries, and prefix helpers are caught.
    assert missing_ids(
        '.accessibilityIdentifier("present.ok")\n.accessibilityIdentifier("field.amount")',
        """
        let id = "gone.one"
        settle("gone.two")
        let chosen = flag ? "gone.three" : "present.ok"
        _ = field("amount")
        _ = field("typo")
        """,
    ) == ["field.typo", "gone.one", "gone.three", "gone.two"]

    return 0


def main(argv: list[str]) -> int:
    if argv == ["--self-test"]:
        return run_self_tests()
    if argv:
        print("Usage: check-ui-test-ids.py [--self-test]", file=sys.stderr)
        return 2

    app_sources = [
        path.read_text(encoding="utf-8")
        for path in sorted(APP_DIR.rglob("*.swift"))
        if not (path.relative_to(APP_DIR).parts and path.relative_to(APP_DIR).parts[0] in EXCLUDED_APP_SUBDIRS)
    ]
    ui_test_sources = [
        (path.relative_to(ROOT).as_posix(), path.read_text(encoding="utf-8"))
        for path in sorted(UI_TESTS_DIR.rglob("*.swift"))
    ]

    missing = find_missing_ids(app_sources, ui_test_sources)
    if missing:
        for rel, lineno, queried in missing:
            print(f'{rel}:{lineno}: missing accessibility identifier "{queried}"', file=sys.stderr)
        print(
            "UI test references an accessibility identifier not found in App/ (excluding App/UITests/). "
            "Update the UI test or restore the .accessibilityIdentifier(...) in App/.",
            file=sys.stderr,
        )
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
