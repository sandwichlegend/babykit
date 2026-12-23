# Timer limits

Timer limits set how long a Side, a Pumping session, or a Sleep may run before babylog asks whether it was forgotten. They're Family defaults. A timed Custom category carries its own limit.

## Sub-features

- `limits-side` picks the limit for `Each Side` (default 45 min).
- `limits-pumping` picks `Pumping` (40 min).
- `limits-sleep` picks `Sleep` (4 hr), or `No limit`.

## How to get to it (user POV)

- Settings > `Timer limits`.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Read.** Settings shows `Each Side, 45 min`, `Pumping, 40 min`, `Sleep, 4 hr`.
- **Change.** Press `Each Side, 45 min`, pick 15 min. The row reads `Each Side, 15 min`.
- **Proof.** Snapshot the row. Relaunch and see it kept.

## Gotchas

- The check-in when a timer passes its limit is a notification after real minutes. Check it by hand per `docs/manual-checks.md` (Lock Screen and system surfaces, step 3).
