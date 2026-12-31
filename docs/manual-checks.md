# Manual checks on TestFlight

Automated tests cover the babylog core, the sync translation, and the key flows in the Simulator (`scripts/e2e-test.sh`). The checks below need real iPhones and iCloud accounts, so do them by hand on an internal TestFlight build before launch.

## One person, two devices

1. Sign both devices into the same iCloud account. Log an Entry on device A. Confirm it appears on device B, and that B shows one Family, not two.
2. Turn on Airplane Mode on A, log an Entry, then turn Airplane Mode off. Confirm the Entry arrives on B.
3. Log an Entry on A and swipe the app away at once. Reopen it, and confirm the Entry arrives on B.
4. Put both devices offline. Edit an Entry's notes on A and its contents on B. Bring both online. Confirm both edits survive on both devices.
5. Sign out of iCloud, log an Entry, then sign back in. Confirm the Entry uploads.
6. In CloudKit Console, open a record and confirm that `notes`, `name`, and `birthDate` are encrypted.

## Switch Apple Accounts on one device

Use a spare device and two test accounts with fictional data. Keep a second device signed in to A to verify what reaches iCloud. Use a build installed over the previous version for the upgrade check.

1. Start with an existing Family owned by A and a second Family A joined. In **Settings → Family**, check the Members. Log a Diaper change offline and record the Baby and author.
2. Sign out, log another Entry, and return to A. Confirm the earlier Family and both Entries retain their author. After syncing, check the second device.
3. Switch to B without inviting B to either Family. Try once with BabyKit open in the background and once after quitting. Check **Home**, **Settings → Family**, **Trash**, and **Export All Data** if available. B should see only B's data. Check a second device on B for unexpected uploads.
4. Leave an Entry editor open when switching accounts. Confirm it closes and that Shortcuts no longer suggests A's Babies or Medications. Check the paired Watch and widgets after refresh. A configured widget for A's Baby must not log for a different Baby. Old timer notifications and Live Activities should disappear.
5. Log an Entry as B, reopen BabyKit, and switch back to A. Check that A's records are intact, B's Entry stays with B, and only A's pending work syncs. Repeat with a pending edit to a shared Family.
6. On a fresh install with no previous account, log locally before the first sign-in. Confirm the first account receives those Entries and the Member gets credit.

For the upgrade check, use a Family that only B joined. On the previous build, sync that Family as B, then switch to A. Install the update and return to B. Confirm the Family and its earlier Entries reappear without another Member having to edit them.

If **Couldn't open this account's log** appears during a switch, check that widgets hide the previous Baby after refresh and that a Shortcut can't log an Entry. Tap **Try Again** once iCloud is available. Check that Home and widgets show the correct Family.

## Two people, two accounts

1. As the Family owner, open **Settings** and tap **Invite a Member** under Members. Send the link by Messages. On the partner's phone, tap the link and confirm it opens the Family. Each phone lists both Members.
2. Each person logs an Entry. Confirm each row shows "Logged by" with the right name.
3. Both log the same Diaper change within 5 minutes. Confirm both rows show "Possible duplicate".
4. As the owner, swipe to remove the partner. Confirm the Family leaves the partner's phone, and the partner's Entries stay credited by name.
5. On a throwaway Family, tap **Leave Family** as the partner, then **Delete Family** as the owner. Confirm the warning offers **Export first**, and the Family leaves both phones.

## Lock Screen and system surfaces

1. Start a Breastfeed. Lock the phone. Switch Sides in the Live Activity and tap **Pause**. Check that both times freeze. Tap **Play** within five minutes. Confirm that **Today** counts the feed once and excludes the break. Repeat with **Pumping**.
2. Edit the running Side's start in the app. Confirm the Live Activity updates.
3. Set **Each Side** to 15 min under **Timer limits** in **Settings**. Start a Breastfeed and leave it for 15 minutes. Confirm the check-in notification offers "Ended X min ago" and "Still going", and that each one does what it says.
4. Add the Home Screen widget and a Lock Screen widget. Log a Feed and a Diaper change. Confirm both widgets update.
5. Say "Log a bottle in BabyKit" and answer with an amount. Say "Repeat the last bottle in BabyKit". Confirm Siri says the same amount both times. Log a diaper and a dose, and confirm Siri asks for the type and reads the Dose back before saving. With two Babies, confirm it asks which one.
6. On iOS 27.3 with Siri AI, use a TestFlight build installed as an internal tester and open it once. Siri there chooses from the actions in `App/iOS/Shortcuts/SiriTools.swift` and ignores the App Shortcut phrases. Say "Log a 2 ounce bottle in BabyKit Dev" and confirm it logs 2 fl oz without asking. Leave out the amount and confirm it asks. Log a dirty diaper, a dose and a note, then start and end Sleep, Pumping and a Breastfeed. With two Babies, name one, then name none and confirm it asks.
7. Ask Siri to start a Breastfeed. Assign a babylog action to the Action button and to Control Center, and run each one. Confirm the Entries show "Logged by You".

## Lock Screen widgets

Use a test Baby. Start with a placed **One activity** widget and a Home Screen widget from the previous build. After updating, check that both still show the chosen Baby and activity.

1. Set **At a glance** above the clock to Sleep. Try one, two and three rows below the clock. Tap each widget and **Open BabyKit**. Check that the app opens and the log stays unchanged.
2. In rectangular **Breastfeed**, start on Left, switch to Right and stop. Check that the timer keeps counting across the switch and Home shows one Breastfeed with two Sides. Check that the circular widget starts on the suggested Side.
3. Start and stop **Pumping**, **Sleep** and a timed Custom category. Check that Pumping starts on Both and Sleep counts time awake from the end of Sleep.
4. Log each Diaper type in the rectangle. Check that the circular badge follows the latest change until you choose a fixed type.
5. Tap a circular **Bottle feed** twice during the checkmark. Check for one Entry with the displayed amount. Set **Amount** to 120 ml, switch your units to Imperial, and check the widget still logs about 4.06 fl oz. Choose **Most recent** to clear a saved amount.
6. Check a numbered Custom category and a Medication with and without defaults. Confirm that **+** logs the displayed value for the selected Baby. Without a default, cancel the editor and check that nothing was logged.

## Home Screen widgets

Use two Babies in one Family, then a Family with one Baby. Keep a **Log anything** and a **Recent log** placed from the previous build.

1. After updating, check that the placed widgets keep their Baby and Quick actions. With one Baby, check that no widget shows the name.
2. In Settings > Appearance, give each Baby a different Outfit and print, then switch to Standard. Check that each widget follows its own Baby within a moment.
3. Tap a logged row in **Recent log**, a row in medium, large, or single-item small **At a glance**, and the summary on **One activity**. Check that each opens that Entry's editor for the right Baby. Delete the Entry first and check that the tap only opens the app. In a multi-row small **At a glance**, check that elapsed times show `ago`, there is no **+**, and tapping anywhere opens BabyKit normally.
4. Tap **+** on **Recent log** and pick a kind. Check that its editor opens for the widget's Baby. Tap **+** beside a medium, large, or single-item small **At a glance** row and check the same.
5. Tap a **Log anything** button that logs. Check that **Saved** shows only after the Entry appears. Set **Tap** to **Opens editor** and check that timers still start and stop.
6. Place a medium and a large **Timeline**. Check that the ticks line up with the clock labels across all six hours, even for empty lanes. Tap a lane to edit its latest Entry and **+** to add one. Check that **At a glance** offers no Layout setting.
7. In **Log anything**, check that **Bottle amount** fits on one line and the app’s unit comes first. Search for 2.5 fl oz, switch units, and check the button shows 74 ml. In **One activity**, log a 150 ml preset and confirm the saved amount. Choose **Most recent** to clear it.
8. In Light and Dark, check the six buttons for clipped labels, aligned icons and even text sizes. Check elapsed times after a day and compare the Awake bars with the gaps between recorded sleeps.
9. Start a Breastfeed. Check for **Stop** beside the live time in medium, large, and single-item small **At a glance**, **Timeline**, and **Recent log** (multi-row small **At a glance** stays plain and opens BabyKit). Tap the time to edit the running feed, then stop it from the widget. Check that **+** returns on idle rows and the timer pill disappears from **Recent log**.
10. Open **Edit Widget** on a new **At a glance**, **Timeline** and **Log anything**. Check that **Activities** starts with the rows or buttons you see. Replace one item and move another.
11. Turn on **Use Quick actions** for one copy, then change the order in BabyKit. Only linked widgets should follow it. **At a glance** and **Timeline** skip Measurement and Note. Turn the switch off and check that the widget’s own choices return in order.

## Entry editor after a cold launch

The E2E suite covers the Quick action, **Edit**, and **Growth** > **Add Measurement** editors in the Simulator, but without iCloud sync. On an iPhone signed in to iCloud, with at least one Baby:

1. Force quit babylog. Open it and tap a Quick action, such as Bottle feed, within about 2 seconds, while sync is still running. Wait 10 seconds. Confirm the editor is still open, then tap **Cancel**.
2. Force quit, then tap a Home Screen widget's Measurement button. Confirm the Measurement editor opens and stays open.
3. Start a timer from a Quick action, force quit, open babylog, and tap the running timer on the Timer bar. Confirm the editor stays open.

## Entry editor keeps the times you pick

The E2E suite covers Sleep's Start, End, and Duration, Breastfeed's **Log now** Time, and a Sleep timer's Start. Still check by hand, on an iPhone signed in to iCloud, opening each editor within about 2 seconds of a cold launch:

1. Tap Breastfeed, choose **Log earlier**, and set Side 1's Start 5 minutes later. Save, and confirm the row shows it.
2. Tap a timed Custom category, choose **Log earlier**, and set Start 10 minutes later. Confirm it saves without "Times can't be in the future."

## Log widget Tap

1. Place a Log widget before updating. Update babylog. Tap its Diaper change button. Confirm it logs without opening the app.
2. Edit the widget and set **Tap** to **Opens editor**. Tap Diaper change, then Bottle feed. Confirm each opens its editor for that widget's Baby, and **Cancel** logs nothing.
3. With **Opens editor** set, tap Sleep. Confirm it starts the timer without opening the app.
4. Add a Moment Custom category and choose it in the widget's Quick actions. With **Logs now**, tap it. Confirm it logs without opening the app and the Entry shows in Home. With **Opens editor**, tap it. Confirm its editor opens.

## Known limitation

If two phones change the same running Breastfeed before they sync, one pausing and the other correcting the start time, the pause is lost and the timer keeps running. Pause it again. The fix needs each Side's times to sync separately. That is out of scope for v1.
