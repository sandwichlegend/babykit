# Home

Home is the first tab. It shows the selected Baby, the Quick actions, and one card per day for the last 7 days, each with a summary and that day's Entries newest first.

## Sub-features

- `home-baby-picker` switches the Baby from the navigation title menu, or adds one.
- `home-day-cards` show Today, Yesterday, then weekday cards, each with per-kind summary lines.
- `home-rows` list Entries with detail, who logged it, and time. A tap opens the Entry editor.
- `home-delete` deletes a row by swipe, with an Undo banner.
- `home-chapters` splits each day at every Sleep, Feed, or Pumping session when the Member turns on Chapters in [Appearance](./settings-appearance.md). Anchor Entries sit on a tinted band. What happened between two anchors folds under one line (`Awake`, `Between feeds`, `Between sessions`) with how long the stretch lasted, or its time range. Tap the line to open it.
- `home-welcome` shows "Add your Baby to start logging." when the Family has no Baby.

## How to get to it (user POV)

- Open the app, or tap `Home` in the tab bar.
- Tap the title `Robin` for the Baby menu. Tap the gear for Settings.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched.

- **Day card.** Run `$AD snapshot -i`. See cell `Today` with text like `Wednesday, Dec 9`, summary lines `Breastfeed`, `Diaper`, `Sleep`, `Pumping`, and buttons like `Breastfeed, L 12 min · R 6 min, Logged by You, 9:20 AM`.
- **Older days.** Run `$AD scroll down --settle` until cell `Yesterday` shows. Rows from Sam read `Logged by Sam`.
- **Open a row.** Run `$AD press 'label="Vitamin D, 1 mL, Logged by You, 9:00 AM"' --settle` (copy the label from the snapshot). The Dose editor opens. Run `$AD press 'label="Cancel"' --settle`.
- **Delete and Undo.** Swipe a row left with `$AD gesture` (see `$AD help gestures`) and press `Delete`. A banner `Entry deleted` with `Undo` appears. Press `Undo` and the row comes back. Without Undo, the Entry shows in [Trash](./settings-trash.md).
- **Chapters.** In Settings > `Appearance`, press `Sleep` under Chapters, then `Done`. Day cards show `Awake` lines between Naps. Each line is a button labeled like `Awake, 1 hr, 45 min, 4 Entries` with id `home.chapter.<day>` and value `Collapsed` or `Expanded`. Press one to see its rows, then press a row to open its editor. On Today, the newest stretch starts open when no Sleep follows it. Press `Off` to go back.
- **Baby menu.** Run `$AD press 'label="Robin, Actions Menu"' --settle`. The menu lists `Robin`, `Add Baby`, and `Settings`.
- **Welcome.** Seed `empty` won't show it (Robin exists). Delete Robin is not offered, so the welcome screen is only reachable on a fresh install with no seed.
- **Proof.** `$AD screenshot build/shots/home/today.png --pixel-density 2 --normalize-status-bar`.

## Gotchas

- What Today shows depends on the time of day you seed: only Entries that ended before the seed are there. Seed again later in the day for a fuller Today.
- The tab bar floats over the bottom rows. Scroll a row up before pressing it.
- At XXXL text, Quick action titles truncate ("Diaper cha…"). That's current behavior, not a seed problem.
