# Trash

Trash holds deleted Entries for 7 days. Any Member can restore one.

## Sub-features

- `trash-list` shows each deleted Entry with kind, detail, time, notes, and `Deleted …`.
- `trash-restore` puts one back with `Restore`.

## How to get to it (user POV)

- Settings > Your Data > `Trash`.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Open.** Settings, scroll to `Your Data`, press `Trash`. See one cell `Diaper change` with `Dirty`, notes `Logged twice`, `Deleted yesterday`, and a `Restore` button.
- **Restore.** Press `Restore`. Trash is empty.
- **Second view.** Press `Settings` (back), `Done`. Run `$AD scroll down 0.5 --until 'label="Diaper change, Dirty, Logged twice, Logged by You, 8:51 AM"' --max-passes 60` (copy the time from the Trash cell). The row is back under `Yesterday`, whose summary now reads `4 wet · 3 dirty · 1 both` where other days read 2 dirty. Press the row: the editor shows `Dirty` and the note `Logged twice`.
- **Delete into Trash.** Delete any Home row, then reopen Trash and see it.
- **Proof.** Snapshot Trash before and after Restore, and the Yesterday rows.

## Gotchas

- Entries older than 7 days in Trash are purged at launch.
