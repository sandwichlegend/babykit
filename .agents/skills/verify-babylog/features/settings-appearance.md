# Appearance

Appearance sets how the app looks for this Member on this iPhone.

## Sub-features

- `appearance-icons` picks `Solid` or `Outline` icons across the app.
- `appearance-log-list` picks the Log list style: `Comfortable` (roomy rows, details on their own lines) or `Compact` (details beside the name).
- `appearance-chapters` picks `Off`, `Sleep`, `Feeds`, or `Pumping` to split each day on Home at those Entries. See [Home](./home.md).

## How to get to it (user POV)

- Settings > `Appearance`.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Open.** Settings, press `Appearance`. The first section is `Home Screen`, starting with `Quick actions`.
- **Icons.** Press `Outline`. Check the Quick action icons switch to outlines.
- **Log list.** Press `Compact` under `Log layout`. Return to Settings and press `Done`. Home rows put details beside the name.
- **Chapters.** Press `Sleep` under Chapters. After `Done`, Home shows `Awake` lines between Naps.
- **Proof.** Run the screenshot set on Appearance and on Home.

## Gotchas

- Per device, not synced. Set it back to `Solid`, `Comfortable`, and Chapters `Off` after.
