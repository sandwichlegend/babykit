# Members and iCloud

The Family page shows iCloud status, the Family's Members, invitations, and delete or leave. Sharing a Family with another person needs two iCloud accounts.

## Sub-features

- `members-icloud` shows `iCloud` as `Checking`, `Signed out`, `Unavailable`, `Syncing`, or `On`.
- `members-list` lists Members, with `Family owner` and `Invited` marks; your own name is editable.
- `members-invite` opens the system share sheet with `Invite a Member`.
- `members-remove` swipes to `Remove` a Member.
- `members-delete` offers `Delete Family` or `Leave Family`, with `Export first`.

## How to get to it (user POV)

- Settings > `Family`.

## Driving it with agent-device

Preconditions:

- `week` seed, app relaunched on Home.

- **Read.** Open `Family` in Settings and scroll to `Members`. See `Family owner`, a text field `Alex`, `Sam`, and `Invite a Member`. `iCloud` reads `Signed out` or `Unavailable`.
- **Rename yourself.** Fill the `Alex` field. Home rows still read `Logged by You`; Sam's stay `Sam`.
- **Delete Family.** Press `Delete Family`. The warning offers `Export first`. Cancel; don't delete the seed mid-recipe.
- **Proof.** Snapshot the Members section.

## Gotchas

- Seeding switches sync off, so Invite a Member can't produce a share here. Invites, joining, removing a Member, and two-device sync are manual: `docs/manual-checks.md` (One person, two devices; Two people, two accounts).
- Sam is a seeded Member record, not a real share participant.
