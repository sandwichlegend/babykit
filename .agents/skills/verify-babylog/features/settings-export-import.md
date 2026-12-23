# Export and Import

Your Data exports the Family as spreadsheets plus one complete file babylog imports back, and imports either that file or another app's (Mango) export through one `Import Data` button.

## Sub-features

- `export-all` shares a zip with `Export All Data`.
- `import-babylog` opens `Import Data`, picks a babylog Export (`.zip` or `.json`), shows `Detected a babylog Export.`, a Baby picker per Baby in the file, and how many Entries of each kind it adds. Into an empty Family it restores the name and settings too.
- `import-mango` opens `Import Data`, picks a Mango zip, shows `Detected a Mango export.`, then `Import into` a Baby or a `New Baby`.

## How to get to it (user POV)

- Settings > `Your Data`. The empty-Family welcome screen also offers `Import Data`.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Export.** Press `Export All Data`. The system share sheet opens with a zip. Use `Save to Files` to keep it, or Cancel.
- **Import a babylog Export.** Export first and `Save to Files`. Press `Import Data`, `Choose File`, pick the zip. Each kind's section reads `… already here, so skipped.`, because the seed already has every Entry, and `Import` stays disabled.
- **Import from Mango.** Copy a Mango export into the Simulator first: `xcrun simctl addmedia` doesn't take zips, so drag `Tests/BabylogCoreTests/Fixtures/mango-synthetic.zip` onto the Simulator window, or save it to Files. Then press `Import Data`, `Choose File`, pick the zip, pick `Robin`, press `Import`. A summary reads `Imported …`. Importing again skips them as already imported.
- **Restore into an empty Family.** No seed gives an empty Family. Export first, delete the Family, then press `Import Data` on the welcome screen.
- **Proof.** Snapshot the share sheet title, the import preview, and the import summary.

## Gotchas

- The share sheet and file picker are system UI; agent-device can drive them, but labels differ by iOS version.
- Dragging a file into the Simulator is a manual step for the agent's user unless the zip is already in Files.
- A file that is neither export shows `Couldn't import` over the Import Data sheet.
