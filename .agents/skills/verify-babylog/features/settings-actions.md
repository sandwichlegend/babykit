# Actions

Actions holds each Member's Logging style: whether a kind's Quick action uses a timer or a Moment, and whether starting a timer opens its editor.

## Sub-features

- `actions-logging-style` picks `Timer` or `Moment` for Breastfeed, Pumping, and each timed Custom category.
- `actions-open-editor` toggles `Open editor when a timer starts`.

## How to get to it (user POV)

- Settings > `Actions`.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Open.** Settings, press `Actions`. See `Breastfeed, Timer`, `Pumping, Timer`, `Tummy time, Timer`.
- **Moment style.** Press `Breastfeed, Timer`, pick `Moment`. Back on Home, long-press `Breastfeed`: a Moment row appears and no timer runs.
- **Editor off.** Turn off `Open editor when a timer starts`. Long-press `Sleep`: the timer starts without an editor.
- **Proof.** Snapshot the setting and Home after the long-press.

## Gotchas

- These settings are per Member and per iPhone and survive re-seeding. Reset them by hand after a recipe.
