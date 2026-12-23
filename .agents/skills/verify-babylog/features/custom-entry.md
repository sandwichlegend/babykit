# Custom category Entry

A Custom category is a kind the Family defines. Its Entries are a single moment or timed, with an optional number and unit. The seed has "Tummy time", timed, with a 30 min Timer limit.

## Sub-features

- `custom-timed` logs Start and End, or runs a timer (`Still going`).
- `custom-moment` logs one time.
- `custom-number` records a number when the category tracks one.

## How to get to it (user POV)

- All actions > `Tummy time`, a Tummy time row on Home, or its Quick action if added under Edit.

## Driving it with agent-device

Preconditions:

- `week` seed on Home.

- **Open.** Press a `Tummy time` row (Sam logs two a day). See `Category` `Tummy time` and Start and End.
- **New.** All actions > `Tummy time`, pick `Log earlier`, Save. A row appears and Data's `Tummy time` line grows.
- **Proof.** Snapshot the row and Data's `Tummy time` count.

## Gotchas

- Making, editing, and deleting categories lives in [Custom categories](./settings-custom-categories.md).
