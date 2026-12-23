# Breastfeed

A Breastfeed is timed Side by Side, or logged as a Moment whose Sides have no times. The editor shows the Sides in order and lets the Member add a Side, switch to a Moment, or Continue an ended one.

## Sub-features

- `bf-timed` edits each Side's Start and End under `Sides`.
- `bf-add-side` adds a Side with `Add Side`.
- `bf-moment` switches `Logged as` between `Timed` and `Moment`; `Drop Times` confirms losing times.
- `bf-continue` restarts an ended feed on a Side (`Continue on Left` or `Continue on Right`).

## How to get to it (user POV)

- The `Breastfeed` Quick action, All actions, or a Breastfeed row on Home.

## Driving it with agent-device

Preconditions:

- `week` seed on Home.

- **Open a timed feed.** Press a row like `Breastfeed, L 12 min · R 6 min, …`. The editor shows `Sides` with `Side 1` and `Side 2` and their Start and End.
- **Switch to Moment.** Set `Logged as` to `Moment`. A `Drop the times?` dialog asks first. Confirm with `Drop Times`. Save. The row now shows the Sides without minutes.
- **Moment row.** The 2:40 AM feed on each day is already a Moment. Open it and see `Logged as` `Moment`.
- **Continue.** Open a feed that ended under 30 minutes ago. Press `Continue on Right`. A running Breastfeed appears on Home.
- **Proof.** Snapshot the editor and the updated row.

## Gotchas

- `Next: Right` on the tile comes from the last feed's last Side, so seeds alternate it by day.
- A Moment can't be continued.
