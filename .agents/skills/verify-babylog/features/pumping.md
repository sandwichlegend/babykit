# Pumping session

A Pumping session is timed Side by Side, or a Moment. A Side can be Left, Right, or Both, and the editor takes an amount per breast or for Both under Amounts.

## Sub-features

- `pump-sides` edits Sides, including Both.
- `pump-amounts` sets amounts under `Amounts`.
- `pump-moment` switches `Logged as` like Breastfeed.
- `pump-start-side` starts a long-press on Left or Both, per Settings > Actions.

## How to get to it (user POV)

- The `Pumping` Quick action, All actions, or a Pumping row.

## Driving it with agent-device

Preconditions:

- `week` seed on Home.

- **Both.** On even days the 7:30 AM session is one `Both` Side with 140 mL (4.73 fl oz). Open it from Home and see `Both` under `Sides` and one amount.
- **Left then Right.** On odd days it is Left 12 min then Right 10 min with 70 and 60 mL.
- **Moment.** The 10:30 PM session is a Moment on `Both` with 90 mL.
- **Edit amount.** Change an amount with `$AD fill <ref> "5" --settle`, Save, and see the Pumping summary on Home change.
- **Proof.** Snapshot the editor and the Today summary line `Pumping`.

## Gotchas

- Amounts show in the Member's Units (fl oz on a US-region Simulator).
- The Continue prompt applies to Pumping too: `Continue the last Pumping?`.
