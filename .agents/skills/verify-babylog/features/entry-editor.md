# Entry editor

Every kind opens the same editor shell: kind fields, Notes, who logged and last edited it, and Save or Cancel. A new Entry also picks how to log it. A saved Entry can be deleted from here.

## Sub-features

- `editor-how-to-log` picks `Start timer`, `Log now`, or `Log earlier` for a new Entry.
- `editor-notes` adds notes under Notes.
- `editor-attribution` shows `Logged by` and `Last edited by`.
- `editor-save-cancel` saves or discards.
- `editor-delete` deletes with `Delete Entry`, sending it to Trash.

## How to get to it (user POV)

- Tap a Quick action, choose from All actions, or tap a row on Home.

## Driving it with agent-device

Preconditions:

- `week` seed on Home.

- **New Entry.** Press `Sleep` (role=button). The editor shows a `How to log` picker with `Start timer`, `Log now`, `Log earlier`. Press `Log earlier`, then `Save`. A Sleep row appears.
- **Notes.** Open a row, find the Notes field with `$AD snapshot -i`, `$AD fill <ref> "verify note" --settle`, press `Save`. Reopen the row and see the note.
- **Attribution.** Open a row logged by Sam. See `Logged by` with `Sam`.
- **Delete.** Open a row, scroll down, press `Delete Entry`. The row leaves Home and shows in Trash.
- **Proof.** Snapshot the editor before Save and the row after.

## Gotchas

- An editor opened from a widget tap or deep link is the same screen; see [Deep links](./deep-links-and-shortcuts.md).
- Times in the future are refused with "Times can't be in the future."
- Editors keep picked times across sync on device. On a seeded Simulator, sync is off, so `docs/manual-checks.md` (#38) stays manual.
