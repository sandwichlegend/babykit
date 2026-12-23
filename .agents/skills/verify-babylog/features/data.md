# Data

The Data tab sums the last 24 hours per kind, lays the week out as Patterns (a timeline per day), and charts daily totals over 7, 14, or 30 days.

## Sub-features

- `data-last-24h` lists Feeds, Breastfeed sides, Bottle feed volume, Diaper change counts, Sleep, Pumping, and each Custom category.
- `data-patterns` filters by kind (Sleep, Breastfeed, Bottle, Diaper, Pumping, Custom) and opens a day.
- `data-daily` charts totals with a `7 days` / `14 days` / `30 days` picker.

## How to get to it (user POV)

- Tap `Data` in the tab bar.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Last 24 hours.** Run `$AD press 'label="Data"' --settle`. See cells like `Feeds, 6 Breastfeeds · 2 Bottle feeds, 8`, `Diaper change, 4 wet · 2 dirty · 1 mixed, 7`, `Sleep, 12 hr, 25 min`, `Pumping, 2 times, …`, `Tummy time, 2 times, 22 min`.
- **Patterns filter.** Press `Sleep` in Patterns. It toggles off and Sleep bars leave the chart.
- **Open a day.** Scroll down, press `Tuesday, December 8` (a day button). The chart shows that day's Entries. Press the day again to go back.
- **Daily range.** Press `14 days`. The chart widens. Days before the seed are empty.
- **Proof.** Snapshot Last 24 hours and screenshot Patterns.

## Gotchas

- Last 24 hours counts back from now, not from midnight. Numbers move with the time you seed.
- Chart bars have no accessibility labels per bar. Use screenshots for the chart itself.
