# Sleep

A Sleep is a Timed entry with an optional location. Whether it counts as a Nap or Night sleep comes from the time of day.

## Sub-features

- `sleep-times` edits Start and End, or Duration.
- `sleep-location` picks `Crib`, `Contact`, `Stroller`, or `None`.
- `sleep-counts-as` shows `Counts as` `Nap` or `Night sleep`.

## How to get to it (user POV)

- The `Sleep` Quick action, All actions, or a Sleep row.

## Driving it with agent-device

Preconditions:

- `week` seed on Home.

- **Rows.** Home lists Sleeps as `Nap, 1 hr, 20 min · Crib, …` or `Night sleep, …`.
- **Nap.** Open the 10:00 AM Nap. See `Location` `Crib` and `Counts as` `Nap`.
- **Night.** Open yesterday's 8:15 PM Sleep (scroll to Yesterday). `Counts as` reads `Night sleep`, and End is after midnight.
- **Log earlier.** Press `Sleep` (role=button), pick `Log earlier`, keep `Duration`, Save. A row appears ending now.
- **Proof.** Snapshot the editor and the Data tab `Sleep` total.

## Gotchas

- The night Sleep that starts today hasn't ended at seed time, so it isn't in the seed.
