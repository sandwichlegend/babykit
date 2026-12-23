# Medications

Medications lists the Family's medicines, vitamins, and supplements, with each Baby's Default dose. Members add, edit, Archive, Unarchive, and delete them here.

## Sub-features

- `meds-list` shows each Medication with its unit, Archived ones apart.
- `meds-add` adds one with `Add Medication`: name, `Unit`, Default dose.
- `meds-edit` changes name and Default dose. Unit locks once it has Doses.
- `meds-archive` Archives or Unarchives with `Archive Medication` / `Unarchive Medication`.
- `meds-delete` deletes one with no Doses.

## How to get to it (user POV)

- Settings > `Medications`. Also the `New Medication` button in the Quick actions arrangement.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **List.** Settings, press `Medications`. See `Probiotic, drops` and `Vitamin D, mL`.
- **Edit.** Press `Vitamin D`. `Edit Medication` shows the name, `Unit, mL` disabled with "The unit is locked because this Medication has Doses…", and Default dose `1`. Press `Cancel`.
- **Archive.** Open `Probiotic`, press `Archive Medication`. It moves under `Archived` and leaves All actions on Home.
- **Add and delete.** `Add Medication`, name `Saline`, Unit sprays, Save. Swipe it and Delete. It's gone.
- **Proof.** Snapshot the list after each change and All actions on Home.

## Gotchas

- Medications with Doses can't be deleted, only Archived.
- A Default dose of zero or less is refused ("A Default dose must be more than zero…").
