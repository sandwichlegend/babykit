# Diaper change

A Diaper change records Wet, Dirty, or Mixed at a time.

## Sub-features

- `diaper-contents` picks `Wet`, `Dirty`, or `Mixed`.
- `diaper-time` sets the time.
- `diaper-family-default` starts new changes with the Family default, or `Like the last one`.

## How to get to it (user POV)

- The `Diaper change` Quick action, All actions, or a Diaper change row.

## Driving it with agent-device

Preconditions:

- `week` seed on Home.

- **New.** Press `Diaper change` (role=button), pick `Dirty` under `Contents`, Save. Today's `Diaper` summary adds one dirty.
- **Edit.** Open the 2:50 PM row (Mixed). Change to `Wet`, Save. The summary moves one from mixed to wet.
- **Proof.** Snapshot the Today summary before and after.

## Gotchas

- Rows and the picker read `Wet`, `Dirty`, or `Mixed`. The stored value and the `diaper=both` deep link stay `both`.
