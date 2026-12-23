# Measurement

A Measurement records weight, height, or head circumference at a time. It feeds the Growth tab.

## Sub-features

- `measurement-kind` picks Weight, Height, or Head under `Measurement`.
- `measurement-value` takes the value in the Member's Units.

## How to get to it (user POV)

- The `Measurement` Quick action, All actions, a Measurement row, or `Add Measurement` on Growth.

## Driving it with agent-device

Preconditions:

- `week` seed on Home.

- **New.** Press `Measurement` (role=button), pick the kind, type a value, Save. A Measurement row appears under Today.
- **Second view.** Open Growth. The new point is the latest on its chart.
- **Seeded.** The 3-month checkup (3 days ago) has weight, height, and head rows.
- **Proof.** Snapshot the row and Growth's latest point.

## Gotchas

- Values save in kg and cm, then show in the Member's Units.
