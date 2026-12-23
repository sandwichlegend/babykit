# Custom categories

Custom Categories lets the Family track anything else, like tummy time or temperature, as a single moment or timed, with an optional number and unit.

## Sub-features

- `custom-list` shows each category with `Timed` or single moment.
- `custom-add` opens `Add Custom Category`: name, `Kind` (`Single moment` or `Timed`), `Record a number` with unit, `Timer limit`.
- `custom-edit` opens `Edit Custom Category`.
- `custom-delete` swipes to `Delete`, keeping logged Entries.

## How to get to it (user POV)

- Settings, scroll to `Custom Categories`.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Read.** Scroll Settings to `Custom Categories`. See `Tummy time, Timed` and `Add Custom Category`.
- **Add.** Press `Add Custom Category`, name `Temperature`, `Kind` `Single moment`, turn on `Record a number`, unit `°C`, Save. All actions on Home lists `Temperature`.
- **Delete.** Swipe `Temperature`, press `Delete`, confirm `Delete Category`. It leaves All actions; logged Entries stay.
- **Proof.** Snapshot the list and All actions.

## Gotchas

- Logging a category's Entries is in [Custom category Entry](./custom-entry.md).
