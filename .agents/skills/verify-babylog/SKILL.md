---
name: verify-babylog
description: Verify BabyKit with sample data in this worktree's Simulator. Use for UI or UX changes, including widgets and Live Activities, before a Dev TestFlight build of those changes, or when asked to run, capture, or check the app.
---

# Verify babylog in the Simulator

babylog is an iPhone app. Agents check it in an iOS Simulator that belongs to this worktree, seeded with a sample Family, and driven through the `agent-device` command that T3 Code's `device_open` returns. Read `GLOSSARY.md` for the words the app uses.

## Launch

1. **Simulator.** `scripts/sim.sh udid` finds or creates the simulator named `babylog-<worktree folder>` on the runtime `scripts/test.sh` uses, boots it, and prints its UDID. Run it every time. Never reuse a UDID from memory or another worktree.
2. **Build and install.** `scripts/sim.sh build` then `scripts/sim.sh install`. Both default to the `babylog-dev` scheme, built into `build/DerivedData`. `install` prints the bundle ID and URL scheme to use below.
   The simulator stays booted for 30 minutes after the last `sim.sh` call, then a reaper shuts it down. When the user wants to use it, run `scripts/sim.sh keep 2h` (or `keep forever`). Run `scripts/sim.sh release` when done.
3. **Open the device.** Call `device_list`, find the row whose name is `babylog-<worktree folder>`, then `device_open` with its `hostId` and `id`. Keep the `agent-device` path it returns as `AD`. Every launch, deep link, tap, screenshot, and recording goes through `$AD`. `sim.sh` only creates, boots, builds, installs, and deletes.
4. **Seed.** `$AD open <bundle-id> "<scheme>://seed/week"`, then `$AD alert accept` for the "Open in BabyKit Dev?" prompt. Ready means `$AD snapshot -i` shows the navigation bar `Robin` and a `Today` cell.

Seeds replace every Family on the simulator and switch iCloud sync off for good on that install. Delete the app or run cleanup to get sync back.

| Seed | What it holds |
|---|---|
| `week` | Family "Our Family" with Members Alex (You) and Sam. Robin, female, born 91 days ago. Seven days of Entries up to now: 6 Breastfeeds a day (one a Moment), 2 Bottle feeds, 2 Pumping sessions (timed Both or Left then Right, plus a Moment on Both), 7 Diaper changes, 5 Sleeps, 2 "Tummy time" Custom category Entries, and Doses of Vitamin D (1 mL) and Probiotic (5 drops), each with a Default dose. Weight, height, and head Measurements at birth, 1, 2, and 3 months. One Diaper change in Trash, notes "Logged twice". |
| `running` | `week` plus a Breastfeed running on Left since 8 minutes before seeding. |
| `timerbar` | `week` plus Robin's twin, Wren, a Breastfeed running on Left for Robin since 4 minutes before seeding, and a Sleep in the Crib running for Wren since 42 minutes before. |
| `empty` | The Family and Robin. No Entries, Medications, or Custom categories. |
| `carousel` | `week` plus four more Babies, oldest first: Robin 🦊 on coral, Wren 🐣 on amber (80 days old), Juno 🐻 on sage (70), Kit 🐳 on sky (60), and Sage 🦋 on lavender (50). For the Baby header carousel and emoji avatars. In Dev builds, the Baby menu's **Outer Avatars** switches how Babies two or more away peek: Smaller or Same Size. |
| `caregiver` | `week` seen by a Caregiver. Sam owns the Family; Members Alex (You, Caregiver), Sam (Parent), and Grandma (Caregiver). Trash holds a Diaper change of yours and a Bottle feed Sam deleted. Edit history holds four changes: you made a Diaper change Dirty, Grandma raised Vitamin D's Default dose from 0.5 to 1 mL, Sam changed a Bottle feed from 60 to 90 mL, and Sam renamed "Probiotic drops" to Probiotic. Only your change shows Undo. |
| `history` | `week` with the `caregiver` seed's Edit history, seen by a Parent. Grandma has left the Family but her change still names her. Every change shows Undo. |

The same seeds work as a launch argument for XCUITest and scripted launches: `-BabylogSeed week`, or `$AD open <bundle-id> --relaunch --launch-args -BabylogSeed --launch-args week`, which seeds on every launch that carries it. Both triggers exist only in Dev-channel simulator builds. Prod builds and device builds ignore them. A `-BabylogSeed` launch also clears the App Group defaults first, so per-device preferences such as Quick actions start fresh.

For repeatable checks of the key flows, run the XCUITest suite with `scripts/e2e-test.sh` (see "E2E tests" in `docs/ci-cd.md`).

## Doctor

Run when anything looks off, before driving.

```sh
xcrun simctl list devices | grep "babylog-$(basename "$PWD") "   # one row, (Booted)
"$AD" snapshot -i                                              # app "BabyKit Dev", navigation bar "Robin"
```

If `snapshot` says the app isn't running, `$AD open <bundle-id> --relaunch`. If a deep link seems ignored, a system alert is holding it: `$AD alert accept`. If `$AD` is gone (T3 Code restarted), call `device_open` again.

## Drive

Use the feature map in [`features/README.md`](features/README.md). It covers every screen, with labels read from the running app. Conventions:

- Act with `$AD press 'label="Settings"' --settle`, `$AD fill <ref> "text" --settle`, `$AD scroll down --settle`, `$AD back --settle`. Prefer `label=` selectors over refs, and refs over coordinates.
- Read state with `$AD snapshot -i`. Lists show only what's on screen, so scroll before deciding something is missing.
- Start each recipe from a relaunched Home on a fresh `week` seed unless it says otherwise. Re-seed after a recipe that changes data.

## Evidence

Proof is the user's path through the real app, never a test-only setter. Capture the action and the state it leads to.

- A single shot: `$AD screenshot build/shots/<name>/<step>.png --pixel-density 2 --normalize-status-bar`.
- State as text: `$AD snapshot -i > build/shots/<name>/<step>.txt`.
- A change that saves data: show the saved value on a second screen (the Home row after the editor, Data after logging, Trash after a delete).

### Screenshots and video for UI and UX changes

Use sample data. Before marking the PR ready or requesting Dev TestFlight, capture every changed screen in light and dark at both default and XXXL text sizes:

```sh
.agents/skills/verify-babylog/scripts/screenshot-set.sh "$AD" <bundle-id> <name> [step ...]
```

Each step is one quoted `agent-device` command that leads from a relaunched Home to the screen, as in `'press label="Settings" --settle' 'press label="Trash" --settle'`. It writes `build/shots/<name>/{light,dark}-{default,xxxl}.png` and puts appearance and text size back afterwards. Inspect all four. For widgets and Live Activities, capture the actual system surface using [System surfaces](features/system-surfaces.md).

1. Record a short H.264 MP4 video showing how to reach the change, use it, and see the result. Run `"$AD" help record` for recording commands. One recording at default text size is enough if it covers all changed flows.
2. Watch the recording. Check that the action and result are visible and that the media contains only sample data.
3. Upload each checked file as a GitHub attachment. Run this from the repo root with the screenshot path and `image/png`, or the recording path and `video/mp4`.

   ```sh
   repo_id=$(gh api repos/{owner}/{repo} --jq .id)
   file=build/shots/settings-trash/light-default.png
   mime=image/png
   gh api https://uploads.github.com/user-attachments/assets --input "$file" \
     -H 'Content-Type: application/octet-stream' -f "name=${file##*/}" \
     -f "content_type=$mime" -f "repository_id=$repo_id" --jq .url
   ```

4. Use the returned attachment URLs in the PR's **Evidence** section. Embed screenshots as `![descriptive alt](url)` in a table with Light, Dark, Light XXXL, and Dark XXXL columns. Put each bare video URL on its own line with a blank line above and below. Keep captions separate. Links to files on an evidence branch open GitHub's file viewer.
5. Check the rendered PR. Confirm the screenshots appear inline and play each video without downloading it. Refresh affected media after further UI changes.
6. If a surface requires a real device, name the missing check on the PR and point to `docs/manual-checks.md`. If an upload fails, keep the files locally and report the blocker.

## Cleanup

```sh
# device_close with the same hostId and id, then:
scripts/sim.sh cleanup
```

`cleanup` shuts down and deletes only the simulator named for this worktree. It never touches other simulators. Screenshots stay in `build/shots/`, which `.gitignore` already excludes.

Snapshot tests catch layout regressions on every screen without driving the app: see "Snapshot tests" in `docs/ci-cd.md`.

## Live Activities

The Simulator shows Live Activities, and their buttons work. Seed `running`, then `$AD open com.apple.springboard` and pull down from the top-left corner with `$AD gesture pan 60 5 0 500 400` to show the Lock Screen. The first time, iOS asks to allow Live Activities under the card, and the card moves down once you tap Allow, so take a new screenshot before you tap its buttons. Buttons have no accessibility labels there, so tap them by coordinates read from a screenshot.

## What the Simulator can't check

Two people sharing a Family through iCloud, Control Center controls, the Action button, and Siri. Each feature file marks these. Do them by hand from `docs/manual-checks.md` on a TestFlight build.
