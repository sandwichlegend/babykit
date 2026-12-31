# Deep links and Shortcuts

Widgets reach the app through links on the channel's URL scheme. App Shortcuts expose start, end, and toggle actions for Siri and the Shortcuts app.

## Sub-features

- `link-log` `<scheme>://log/<action>?baby=<id>` opens a kind's editor for a Baby. Actions: `breastfeed`, `bottle`, `diaper`, `pumping`, `sleep`, `measurement`, `custom:<id>`, `dose:<id>`.
- `link-act` `<scheme>://act/<kind>?baby=<id>&diaper=<wet|dirty|both>` starts or stops a timer, or logs a Diaper change or Bottle feed.
- `link-seed` `<scheme>://seed/<week|running|empty>` (Dev simulator builds only).
- `shortcuts` Start Breastfeed, End Breastfeed, Toggle Breastfeed, Log Diaper, Log Bottle, Log Dose, Start Sleep, End Sleep, Toggle Sleep, Toggle Pumping.

## How to get to it (user POV)

- Widget taps, Shortcuts, Siri, or a link opened by the agent.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Open an editor.** `$AD open $APP "$SCHEME://log/diaper?baby=sample-baby-robin"`, then `$AD alert accept`. The Diaper change editor opens for Robin.
- **Act.** `$AD open $APP "$SCHEME://act/diaper?baby=sample-baby-robin&diaper=dirty"`, accept. A Dirty Diaper change row appears with no editor.
- **Toggle a timer.** `$AD open $APP "$SCHEME://act/sleep?baby=sample-baby-robin"` twice. The first starts a Sleep, the second ends it.
- **Dose.** `$AD open $APP "$SCHEME://log/dose:sample-medication-vitamin-d?baby=sample-baby-robin"` opens a Vitamin D Dose.
- **Shortcuts app.** Open `com.apple.shortcuts` with `$AD open com.apple.shortcuts` and find BabyKit Dev's actions. Running one should log as `Logged by You`. **Log Bottle** asks for the amount and **Last** repeats the last one. With the `timerbar` seed, each asks "Which Baby?".
- **Proof.** Snapshot Home after each link.

## Gotchas

- Seeded IDs are fixed: Baby `sample-baby-robin`, Medications `sample-medication-vitamin-d` and `sample-medication-probiotic`, category `sample-category-tummy-time`.
- Every link opened from outside shows "Open in BabyKit Dev?". Answer it with `$AD alert accept`.
- The Simulator can't match Siri phrases or run Siri AI, in any build. See `docs/manual-checks.md`. `xcrun sirimetadataanalyzer <babylog.app>` checks what Siri AI reads about each action.
