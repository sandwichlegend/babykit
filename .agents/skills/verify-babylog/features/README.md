# babylog verification map

The maintained source for checking babylog's screens in the Simulator. Read this index, then use the matching file as the recipe. Every screen in `App/iOS` has a file. Labels come from the running Dev build on the `week` seed.

## Baseline

- Follow Launch in `../SKILL.md`: `scripts/sim.sh udid`, `build`, `install`, then `device_open` on `babylog-<worktree folder>`.
- Set `AD` to the path `device_open` returned, and `APP` and `SCHEME` to what `scripts/sim.sh install` printed.
- Seed: `$AD open $APP "$SCHEME://seed/week"`, then `$AD alert accept`.
- Start each recipe from Home: `$AD open $APP --relaunch`. Re-seed after a recipe that changes data.
- Never drive a simulator this worktree's `sim.sh` didn't create.

## Conventions

- `$AD press 'label="…"' --settle` for taps; add `role=button` when a cell and a button share the label.
- `$AD snapshot -i` lists only what's on screen. Reach an older row with `$AD scroll down 0.5 --until 'label="…"' --max-passes 60`; plain scrolls skip past rows.
- Home rows read `<kind or name>, <detail>, [<notes>,] Logged by <You|Sam>, <time>`. Sleep rows read `Nap` or `Night sleep`, not Sleep. Times shift a few minutes per day, so copy labels from a snapshot.
- Links opened while babylog is in front skip the "Open in BabyKit Dev?" prompt, so `$AD alert accept` may answer `alert not found`. That's fine.
- Units follow the Simulator's region. A US-region Simulator shows lb, oz, fl oz, and in.

## Proof

- Capture the action and its result: a snapshot or screenshot before and after, in `build/shots/<feature>/`.
- A change that saves data needs a second view: the Home row, Data, Growth, or Trash.
- Report a path you couldn't drive with the command you tried and why. Don't report it as checked through another path.
- For UI and UX changes, follow [Evidence](../SKILL.md#evidence) before marking the PR ready or requesting Dev TestFlight.

## Entry contract

Each file opens with an H1 and one paragraph, then exactly these H2s in order: `Sub-features`, `How to get to it (user POV)`, `Driving it with agent-device`, `Gotchas`. Driving starts with `Preconditions:` and pairs each action with a command and what you should see.

## Features

Tabs and Home
- [Home](./home.md): Baby picker, day cards, Entry rows, Chapters, swipe to delete, Undo.
- [Quick actions](./quick-actions.md): tiles, tap and long-press, Continue prompt, All actions, Edit arrangement.
- [Running timers](./running-timers.md): running Side controls, pause, switch, End, timer conflicts.
- [Data](./data.md): Last 24 hours, Patterns, Daily charts.
- [Growth](./growth.md): Measurement charts, Percentiles, Add Measurement.

Entry editors
- [Entry editor](./entry-editor.md): Save, Cancel, Delete Entry, Notes, Logged by, How to log.
- [Breastfeed](./breastfeed.md), [Pumping session](./pumping.md), [Bottle feed](./bottle-feed.md), [Diaper change](./diaper-change.md), [Sleep](./sleep.md), [Measurement](./measurement.md), [Custom category Entry](./custom-entry.md), [Dose](./dose.md).

Settings
- [Settings](./settings.md): Units, Family defaults, Haptics, Family name.
- [Babies](./babies.md): Add Baby and Edit Baby.
- [Actions](./settings-actions.md): Logging style, Open editor when a timer starts.
- [Appearance](./settings-appearance.md): Icons, Log list style, and Chapters.
- [Medications](./settings-medications.md): add, edit, Default dose, Archive, Delete.
- [Timer limits](./settings-timer-limits.md).
- [Members and iCloud](./settings-members.md).
- [Custom categories](./settings-custom-categories.md).
- [Trash](./settings-trash.md).
- [Export and Import](./settings-export-import.md): Export All Data, Import Data (babylog or Mango).

Outside the app
- [Deep links and Shortcuts](./deep-links-and-shortcuts.md).
- [System surfaces](./system-surfaces.md): Home Screen widgets and Live Activities in Simulator, plus manual checks on iPhone.
