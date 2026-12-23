# Quick actions

Quick actions are the tiles under QUICK ACTIONS on Home. A tap opens the kind's editor; a long-press starts a timer or logs a Moment straight away. The last tile, All actions, opens a menu of every kind the Family can log.

## Sub-features

- `qa-tap` opens the editor for the kind, ready to log.
- `qa-long-press` starts a timer or logs at once, per the Member's Logging style.
- `qa-next-side` shows `Next: Right` (or Left) on Breastfeed from the last feed.
- `qa-continue` asks "Continue the last feed?" within 30 minutes of a Breastfeed or Pumping session ending.
- `qa-all-actions` lists every built-in kind, Custom category, and Medication.
- `qa-arrange` edits which tiles show and their order.

## How to get to it (user POV)

- Home, under QUICK ACTIONS. Default tiles: Breastfeed, Pumping, Bottle feed, Diaper change, Sleep, Measurement, then All actions.
- `Edit` beside QUICK ACTIONS opens the arrangement.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Tap.** Run `$AD press 'label="Diaper change" role=button' --settle`. The Diaper change editor opens. Press `Save`; a new `Diaper change` row appears under Today.
- **Long-press.** Run `$AD longpress 'label="Bottle feed" role=button' --settle`. A Bottle feed row appears with no editor.
- **Long-press a timer.** Run `$AD longpress 'label="Sleep" role=button' --settle`. A running Sleep appears (see [Running timers](./running-timers.md)), and its editor opens unless Open editor when a timer starts is off.
- **Continue prompt.** Within 30 minutes of the last Breastfeed ending, press `Breastfeed`. A dialog `Continue the last feed?` offers `Continue Last Feed`, `New Feed`, and `Cancel`. Outside that window the editor opens directly.
- **All actions.** Run `$AD press 'label="All actions"' --settle`. The menu lists the built-in kinds, `Tummy time`, `Vitamin D`, and `Probiotic`. Choosing one opens its editor.
- **Arrange.** Run `$AD press 'label="Edit"' --settle`. A `Quick actions` sheet lists `On the Home Screen` and `More Quick actions`, with `Hide` per tile and `Add Quick actions`. Press `Done`. The order is per Member and per iPhone.
- **Proof.** Snapshot Home after each action and show the new row or running timer.

## Gotchas

- The `week` seed's last Breastfeed may have ended under 30 minutes ago, so a Breastfeed tap shows the Continue prompt first.
- A cell and a button share each tile label. Add `role=button`.
- Long-press logs at once. Re-seed afterwards so later recipes start clean.
