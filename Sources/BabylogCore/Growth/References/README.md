# Growth reference tables

The L, M, and S columns babylog computes Percentiles from. Each file is one standard, Measurement kind, and sex, named `<standard>-<kind>-<sex>.csv`. The first column is the age, in days (`day`) or months (`month`), as the source publishes it. Values are copied unchanged, apart from WHO floats written in their shortest form.

`scripts/growth-references.py` downloads the sources and rewrites every file here. Run it with `python3 -I scripts/growth-references.py`.

## WHO Child Growth Standards

Used below 24 months. Daily tables, kept from day 0 to day 731.

| Files | Source |
| --- | --- |
| `who-weight-*.csv` | Weight-for-age, expanded percentile tables: https://cdn.who.int/media/docs/default-source/child-growth/child-growth-standards/indicators/weight-for-age/expanded-tables/wfa-boys-percentiles-expanded-tables.xlsx and `wfa-girls-percentiles-expanded-tables.xlsx` |
| `who-height-*.csv` | Length/height-for-age, expanded percentile tables: https://cdn.who.int/media/docs/default-source/child-growth/child-growth-standards/indicators/length-height-for-age/expandable-tables/lhfa-boys-percentiles-expanded-tables.xlsx and `lhfa-girls-percentiles-expanded-tables.xlsx` |
| `who-headCircumference-*.csv` | Head circumference-for-age, expanded percentile tables: https://cdn.who.int/media/docs/default-source/child-growth/child-growth-standards/indicators/head-circumference-for-age/expanded-tables/hcfa-boys-percentiles-expanded-tables.xlsx and `hcfa-girls-percentiles-expanded-tables.xlsx` |

The tables are listed on https://www.who.int/tools/child-growth-standards/standards.

## CDC 2000 growth charts

Used from 24 months. Monthly tables, kept whole.

| Files | Source |
| --- | --- |
| `cdc-weight-*.csv` | Weight-for-age, 2 to 20 years: https://www.cdc.gov/growthcharts/data/zscore/wtage.csv |
| `cdc-height-*.csv` | Stature-for-age, 2 to 20 years: https://www.cdc.gov/growthcharts/data/zscore/statage.csv |
| `cdc-headCircumference-*.csv` | Head circumference-for-age, birth to 36 months: https://www.cdc.gov/growthcharts/data/zscore/hcageinf.csv |

The tables are listed on https://www.cdc.gov/growthcharts/cdc-data-files.htm.
