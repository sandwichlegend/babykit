# Babies

The Family page lists the Family's Babies. Add Baby and Edit Baby share one editor with name, birth date, sex, and an optional due date.

## Sub-features

- `babies-list` shows each Baby with birth date.
- `babies-add` adds a Baby with `Add Baby`.
- `babies-edit` edits name, `Birth date`, `Sex` (`Female`, `Male`), and `Due date`.

## How to get to it (user POV)

- Settings > `Family` > `Babies`. Also Home's title menu > `Add Baby`.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Edit.** In Settings > Family press `Robin, Sep 9, 2026` (label carries the birth date). The `Edit Baby` sheet opens. Change the name, Save. Home's title shows the new name.
- **Add.** Press `Add Baby`, fill a name, Save. Home's title menu lists both Babies; pick the new one and Home is empty.
- **Proof.** Snapshot the Babies section and the Home title menu.

## Gotchas

- Adding a Baby changes which Baby Home shows only when you pick it.
- The empty seed still has Robin; there's no seed without a Baby.
