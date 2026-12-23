# Growth

The Growth tab charts each Measurement against WHO percentile curves (CDC after 24 months), with Robin's age and the Percentile per point.

## Sub-features

- `growth-kind` switches `Weight`, `Height`, `Head`.
- `growth-points` list each Measurement with its Percentile.
- `growth-add` opens a new Measurement with `Add Measurement`.
- `growth-corrected-age` shows `Corrected age` for a Baby with a due date more than 3 weeks after birth.

## How to get to it (user POV)

- Tap `Growth` in the tab bar.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Weight.** Press `Growth`. Rows read like `12 lb 14.35 oz, Dec 6, 2026, 54th percentile`, newest first, four points from birth to 3 months.
- **Switch.** Press `Height`, then `Head`. Each lists four points.
- **Add.** Press `Add Measurement`, enter a value, Save. The editor closes back to Growth and the new point is first.
- **Corrected age.** In Settings > Family > Babies > Robin, turn on `Due date` and set it 5 weeks after the birth date. Growth shows `Corrected age`.
- **Proof.** Screenshot the chart and snapshot the rows.

## Gotchas

- Percentiles depend on sex and age, so editing Robin's birth date moves them.
- `docs/manual-checks.md` #37 covers Add Measurement after a cold launch.
