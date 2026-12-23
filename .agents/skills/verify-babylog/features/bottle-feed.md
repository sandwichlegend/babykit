# Bottle feed

A Bottle feed records when, how much, and what was in the bottle: Breast milk, Formula, or Mixed. Start and end times are optional.

## Sub-features

- `bottle-amount` sets the amount.
- `bottle-contents` picks `Breast milk`, `Formula`, `Mixed`, or `Not set`.
- `bottle-times` turns on `Start and end times`.
- `bottle-family-default` starts new feeds with the Family default contents.

## How to get to it (user POV)

- The `Bottle feed` Quick action, All actions, or a Bottle feed row.

## Driving it with agent-device

Preconditions:

- `week` seed on Home.

- **Open.** Press a Bottle feed row (Sam logs them at 3 PM, Formula 90 mL, and 6:30 PM, Breast milk 120 mL).
- **New.** Press `Bottle feed` (role=button), set an amount, pick `Formula`, Save. The row reads the amount and `Formula`.
- **Default.** Set Settings > Logging > `Bottle contents` to `Mixed`, then open a new Bottle feed. Contents start as `Mixed`.
- **Proof.** Snapshot the row and the Data tab `Bottle feed` total.

## Gotchas

- A long-press logs a Bottle feed with no amount.
