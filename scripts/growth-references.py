#!/usr/bin/env python3
"""Downloads the WHO and CDC growth reference tables and writes the LMS columns babylog bundles.

Run with `python3 -I scripts/growth-references.py`. Writes Sources/BabylogCore/Growth/References/*.csv.
"""
import csv
import io
import pathlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile

OUT = pathlib.Path(__file__).resolve().parent.parent / "Sources/BabylogCore/Growth/References"

WHO = "https://cdn.who.int/media/docs/default-source/child-growth/child-growth-standards/indicators"
WHO_TABLES = {
    "weight": "weight-for-age/expanded-tables/wfa-{sex}-percentiles-expanded-tables.xlsx",
    "height": "length-height-for-age/expandable-tables/lhfa-{sex}-percentiles-expanded-tables.xlsx",
    "headCircumference": "head-circumference-for-age/expanded-tables/hcfa-{sex}-percentiles-expanded-tables.xlsx",
}
WHO_SEXES = {"male": "boys", "female": "girls"}
# WHO is used below 24 months (730.5 days). Day 731 keeps the last interval whole.
WHO_LAST_DAY = 731

CDC = "https://www.cdc.gov/growthcharts/data/zscore"
CDC_TABLES = {"weight": "wtage.csv", "height": "statage.csv", "headCircumference": "hcageinf.csv"}
CDC_SEXES = {"male": "1", "female": "2"}

NS = {"x": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}


def fetch(url, directory):
    path = pathlib.Path(directory) / url.rsplit("/", 1)[1]
    subprocess.run(["curl", "-fsSL", "-o", str(path), url], check=True)
    return path


def xlsx_rows(path):
    with zipfile.ZipFile(path) as book:
        strings = [
            "".join(t.text or "" for t in si.iter(f"{{{NS['x']}}}t"))
            for si in ET.fromstring(book.read("xl/sharedStrings.xml")).findall("x:si", NS)
        ]
        sheet = ET.fromstring(book.read("xl/worksheets/sheet1.xml"))
    for row in sheet.find("x:sheetData", NS).findall("x:row", NS):
        cells = {}
        for cell in row.findall("x:c", NS):
            column = re.match(r"[A-Z]+", cell.get("r")).group()
            value = cell.find("x:v", NS).text
            cells[column] = strings[int(value)] if cell.get("t") == "s" else value
        yield [cells[c] for c in sorted(cells, key=lambda c: (len(c), c))]


def write(name, age_column, rows):
    with open(OUT / f"{name}.csv", "w", newline="") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow([age_column, "L", "M", "S"])
        writer.writerows(rows)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as directory:
        for kind, template in WHO_TABLES.items():
            for sex, who_sex in WHO_SEXES.items():
                rows = list(xlsx_rows(fetch(f"{WHO}/{template.format(sex=who_sex)}", directory)))
                header = rows[0]
                assert header[0] in ("Age", "Day") and header[1:4] == ["L", "M", "S"], header
                data = [[r[0]] + [repr(float(v)) for v in r[1:4]] for r in rows[1:] if int(r[0]) <= WHO_LAST_DAY]
                assert [int(r[0]) for r in data] == list(range(WHO_LAST_DAY + 1))
                write(f"who-{kind}-{sex}", "day", data)
        for kind, file in CDC_TABLES.items():
            text = fetch(f"{CDC}/{file}", directory).read_text()
            rows = [r for r in csv.reader(io.StringIO(text)) if r and r[0] != "Sex"]
            for sex, cdc_sex in CDC_SEXES.items():
                write(f"cdc-{kind}-{sex}", "month", [r[1:5] for r in rows if r[0] == cdc_sex])
    print(f"Wrote {len(list(OUT.glob('*.csv')))} tables to {OUT}", file=sys.stderr)


if __name__ == "__main__":
    main()
