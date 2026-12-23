#!/usr/bin/env python3
"""Writes the SF Symbol names the Medication icon picker searches, from this Mac's SF Symbols catalog.

Run with `python3 -I scripts/sf-symbols.py` on a Mac whose macOS is at least as new as the app's iOS
deployment target. Writes App/iOS/Settings/SFSymbols.txt, one name per line: Health first, then the
SF Symbols categories in the app's order, so the picker opens on medicine and ends on numbers and math.

Kept: symbols available at the deployment target, outline names only (the icon style adds `.fill`),
no localized script variants, and none Apple restricts to its own features.
"""
import pathlib
import plistlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
CATALOG = pathlib.Path("/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources")
OUT = ROOT / "App/iOS/Settings/SFSymbols.txt"


def version(text):
    return tuple(int(part) for part in text.split("."))


def deployment_target():
    match = re.search(r'iOS: "([\d.]+)"', (ROOT / "App/project.yml").read_text())
    return version(match.group(1))


def strings(name):
    with open(CATALOG / name, "rb") as file:
        return plistlib.load(file)


availability = strings("name_availability.plist")
releases = {year: version(platforms["iOS"]) for year, platforms in availability["year_to_release"].items()}
target = deployment_target()
available = {name for name, year in availability["symbols"].items() if releases[year] <= target}
restricted = set(strings("symbol_restrictions.strings"))
filled = set(strings("nofill_to_fill.strings").values())
localized = re.compile(r"\.(ar|hi|he|ja|ko|th|zh|zh\.traditional|rtl|bn|gu|kn|ml|mr|or|pa|ta|te|km|my|el|ru|mni|sat|ur|kk|si|lo|cy)$")

browsing = ["all", "whatsnew", "draw", "variable", "multicolor"]
order = ["health"] + [c["key"] for c in strings("categories.plist") if c["key"] not in browsing + ["health"]]
categories = strings("symbol_categories.plist")


def rank(name):
    return min((order.index(c) for c in categories.get(name, []) if c in order), default=len(order))


names = sorted(
    (
        name
        for name in strings("symbol_order.plist")
        if name in available and name not in restricted and name not in filled and not localized.search(name)
    ),
    key=rank,
)
OUT.write_text("\n".join(names) + "\n")
print(f"{len(names)} symbols for iOS {'.'.join(map(str, target))} -> {OUT.relative_to(ROOT)}")
