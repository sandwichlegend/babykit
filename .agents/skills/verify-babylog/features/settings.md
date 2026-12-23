# Settings

Settings opens from the gear on Home. Family comes first. Your preferences, Logging, Custom Categories, Apple Intelligence when available, Timer limits, Overnight, and Your Data follow in that order.

## Sub-features

- `settings-units` picks `Units` (Metric or Imperial), per Member and iPhone.
- `settings-family-defaults` sets `Bottle contents` and `Diaper contents` for the Family.
- `settings-haptics` toggles `Haptics`.
- `settings-family-name` renames the Family on the Family page.
- Each other section has its own file: [Babies](./babies.md), [Actions](./settings-actions.md), [Appearance](./settings-appearance.md), [Medications](./settings-medications.md), [Timer limits](./settings-timer-limits.md), [Members](./settings-members.md), [Custom categories](./settings-custom-categories.md), [Trash](./settings-trash.md), [Export and Import](./settings-export-import.md).

## How to get to it (user POV)

- Home > gear button `Settings`. Close with `Done`.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Open.** Run `$AD press 'label="Settings"' --settle`. See `Family`, `Appearance`, `Watch`, `Actions`, `Units`, and `Haptics`.
- **Units.** Scroll down, press `Units, Imperial`, pick Metric. Press `Done`. Home and Data show mL and kg.
- **Logging.** Press `Diaper contents, Like the last one`, pick `Wet`. A new Diaper change starts as Wet.
- **Haptics.** Toggle the `Haptics` switch. No visible change in the Simulator; check the switch state.
- **Family name.** Open `Family` and fill the `Our Family` text field with a new name. Members and the Family picker show it.
- **Proof.** Snapshot each changed row, then the screen where it shows.

## Gotchas

- The snapshot lists only visible rows. Scroll three times to reach Your Data.
- Haptics can't be felt in the Simulator.
