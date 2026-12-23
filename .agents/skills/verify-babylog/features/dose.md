# Dose

A Dose records one Medication given to a Baby, with an optional amount in the Medication's unit. The editor shows when it was last given and offers to save the typed amount as the Baby's Default dose.

## Sub-features

- `dose-medication` picks the Medication.
- `dose-amount` starts at the Default dose.
- `dose-last-given` shows `Last given`.
- `dose-default-banner` offers `Save … as Robin's Default dose` or `Set a Default dose for Robin`.

## How to get to it (user POV)

- All actions > `Vitamin D` or `Probiotic`, a Dose row on Home, or a Medication Quick action.

## Driving it with agent-device

Preconditions:

- `week` seed on Home.

- **Open.** Press `Vitamin D, 1 mL, Logged by You, 9:00 AM`. See `Medication` `Vitamin D`, amount `1`, and `Last given`.
- **New with Default.** All actions > `Probiotic`. The amount starts at 5. Save. A `Probiotic, 5 drops` row appears.
- **Banner.** In a new Vitamin D Dose type 2. A button `Save 2 mL as Robin's Default dose` appears. Press it, then open Settings > Medications > Vitamin D and see Default dose `2`.
- **Proof.** Snapshot the editor with the banner and the Medications editor after.

## Gotchas

- An Archived Medication isn't offered for new Doses.
