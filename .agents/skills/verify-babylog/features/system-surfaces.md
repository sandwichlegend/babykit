# System surfaces

Check Home Screen and Lock Screen widgets and the timer Live Activity in Simulator. Check Control Center, the Action button, and Siri on an iPhone.

## Sub-features

- `widget-log` "Log anything": buttons per Quick action, Tap does Log now or Open editor.
- `widget-glance` "At a glance" and `widget-activity` "One activity": latest Entries and Baby status.
- `widget-open-app` "Open BabyKit".
- `live-activity` the timer on the Lock Screen and Dynamic Island. Breastfeed and Pumping offer Pause and Play. Sleep and timed Custom categories offer End.
- `controls` Breastfeed and Diaper change controls for Control Center and the Action button.
- `siri` App Shortcuts phrases.

## How to get to it (user POV)

- Long-press the Home Screen > Edit > Add Widget > BabyKit Dev.
- Lock the phone with a timer running.
- Control Center > add a control. Settings > Action Button.

## Driving it with agent-device

Start with the Dev build and the `week` seed. Use the device command from Launch in the verification skill.

### Lock Screen widgets

1. Run `"$AD" open com.apple.springboard` and `"$AD" gesture pan 60 5 0 500 400`. Long-press the wallpaper and tap **Customize**.
2. Tap **Add Widget** below the clock, choose **BabyKit Dev**, then tap **At a glance**. Close the picker, tap **Done**, then tap the wallpaper.
3. Check a screenshot for visible Feed, Diaper and Sleep rows. The accessibility tree can list all three even when the widget draws nothing.
4. With the `empty` seed, log a Wet Diaper change 59 minutes ago. Watch the time change to **1h ago**. The drop should stay just after **ago** and all three rows should remain visible.

### Home Screen widgets

1. Run `"$AD" open com.apple.springboard`. Take a screenshot and long-press an empty spot with `"$AD" longpress <x> <y> 1100`.
2. Press **Edit**, **Add Widget**, then **BabyKit Dev**. Use `"$AD" snapshot -i` to check the widget name, size, and page number.
3. Swipe left across the widget to switch pages. Press **Add Widget**, then **Done**. To configure the widget, tap it before pressing **Done**.
4. Capture the placed widget, tap an action, and check the result in BabyKit. For a timer, compare the running widget with **Recent log**. If SpringBoard still shows the old frame, swipe away and back to check whether the data changed.

## Gotchas

- If a widget stays gray or a Live Activity button has no effect, check `simslim status <udid> --dropped`. If it lists either service, run `simslim enable <udid> com.apple.linkd,com.apple.siriactionsd` on the worktree simulator. Both services resolve App Intents.
- A [deep link](./deep-links-and-shortcuts.md) checks routing only. Verify widget taps on the placed widget.
- Check the remaining system features with `docs/manual-checks.md` on an iPhone.
