# Running timers

A running Breastfeed, Pumping session, Sleep, or timed Custom category shows on the Timer bar, which floats above the tab bar on Home, Data, and Growth. It lists every Baby's running timers plus paused Breastfeed and Pumping sessions for 5 minutes after pause, each with its time and the buttons its Live Activity has: switch or Continue a Side, Pause Breastfeed or Pumping, or End Sleep and timed Custom timers.

## Sub-features

- `timer-bar-card` shows the Kind icon, title, time, and the running Side, paused state, or Sleep location. With more than one Baby it adds the Baby's name and a badge on the Kind icon.
- `timer-bar-buttons` play a Side (switch while running, Continue while paused), Pause Breastfeed or Pumping (which immediately completes and logs the Entry), or End Sleep and timed Custom timers.
- `timer-bar-dismiss` swipes left, right, or down on a stopped card (when alone or as an expanded row) to dismiss it on this device without changing saved data. Collapsed stacks and running cards do not dismiss.
- `timer-bar-edit` opens the timer's editor: the whole card when one card shows, the Kind icon when several do.
- `timer-bar-stack` collapses several cards under the top one (running above paused). A tap on the rest of the top card lists them all over a dimmed screen.
- `timer-conflict` asks before starting a second timer of the same kind ("A … is already running", `Keep it running`).

## How to get to it (user POV)

- Seed `running` for a Breastfeed on Left, or long-press Sleep, Pumping, or Breastfeed on Home.
- Seed `timerbar` for two Babies with a timer each.

## Driving it with agent-device

Preconditions:

- `running` seed: `$AD open $APP "$SCHEME://seed/running"`, `$AD alert accept`.

- **See it.** Run `$AD snapshot -i`. The Breastfeed tile reads `Running 8:05`. The Timer bar shows `Breastfeed`, the Left time, `Left Side`, and buttons `Edit Breastfeed`, `Play Right`, and `Pause Breastfeed`.
- **Switch Side.** Press `Play Right`. The card reads `Right Side`.
- **Pause and log.** Press `Pause Breastfeed` (or open `Edit Breastfeed` and press `Pause Right` while keeping the editor open for notes). The Entry is immediately logged under Today, and the Timer bar keeps the card for 5 minutes reading `Paused on Right` with frozen time and `Play Left` / `Play Right` buttons (no End button).
- **Continue.** Press `Play Left` or `Play Right` on the stopped card. Today's Breastfeed count stays the same as it was after Pause. The Breastfeed tile shows the total time on both Sides without the break.
- **Dismiss.** After pausing again, swipe left, right, or down on the stopped card. The card clears from the Timer bar (and Lock Screen) while the logged Entry stays under Today, and tapping the Breastfeed Quick action still offers `Continue Last Feed` vs `New Feed` for 30 minutes.
- **Other tabs.** Start a timer, then press `Data` and `Growth`. The Timer bar stays, and the last row of each tab scrolls clear of it.
- **Editor zoom.** Record `Edit Breastfeed` and `Done` with the `running` seed. The editor grows out of the card into a rounded sheet below the status bar and shrinks back into the card. Reopen it, drag the title halfway down, pause, then slide it back up without lifting. The editor should shrink under your finger, hold its size, then grow back. Pull down again and release to close it. Check the recording frame by frame for a jump up on release. Repeat from the body and after starting a timer from a Quick action.
- **Stack.** Seed `timerbar`. The bar shows `Breastfeed` with `Robin · Left Side`. Press `Edit Breastfeed`. The editor grows out of the card. Press `Done` to shrink it back into the card. Press the card's title to list both timers. Tap the other row to open its editor. The stack collapses as the editor closes.
- **Conflict.** With a timer running, long-press the same tile. The prompt names the running kind and offers `Keep it running`.
- **Proof.** Snapshot running, paused (card + Today row), continued (tile + Timer bar excluding break), and dismissed states.

## Gotchas

- Elapsed time ticks. Don't assert on exact minutes in screenshots.
- Check the Lock Screen Live Activity in Simulator using [System surfaces](./system-surfaces.md).
- Timer limit check-ins need minutes of waiting and a notification. Leave them to `docs/manual-checks.md`.
