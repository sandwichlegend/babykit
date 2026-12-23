# BabyKit

The words parents and the app use for a family's baby log.

## People

**Family**:
The shared space a set of Members log into together. It holds one or more Babies.
_Avoid_: Log, household, account

**Member**:
A person in a Family. Every Member is either a Parent or a Caregiver, and can read every Entry.
_Avoid_: User, participant

**Parent**:
A Member who can change anything in the Family: its Babies, settings, and Members. The Family owner is always a Parent, and any Parent can invite, remove, promote, or demote any other Member except the Family owner. Members who joined before roles existed are Parents.
_Avoid_: Admin, owner, guardian

**Caregiver**:
A Member who helps look after a Family's Babies, such as a grandparent or nanny. A Caregiver can log and edit any Entry but delete only the ones they logged, and can manage Medications, Default doses, and Goals and change their own settings. A Caregiver can't change the Family's Babies, settings, or Members, can't Import, and can't Export. A Parent picks the role when inviting them.
_Avoid_: Helper, guest, sitter

**Family owner**:
The Parent whose iCloud holds the Family. The Family owner can't be removed or demoted, and only they can delete the Family. If the Family owner leaves, the Family goes with them unless ownership passes to another Member.
_Avoid_: Admin, creator, host

**Baby**:
A child in a Family, with a name, birth date, sex, and optional Birth time, due date, and photo or emoji. Every Entry belongs to exactly one Baby.
_Avoid_: Child, kid, profile

**Birth time**:
The time of day a Baby was born, on their birth date. Optional. With it, a Baby's days of life run in 24-hour blocks from birth, the first called "First 24 hours"; without it, they are whole calendar days from the birth date.
_Avoid_: Time of birth, birth hour

**Corrected age**:
A Baby's age counted from the due date instead of the birth date. Babies born more than 3 weeks early use it until 24 months.
_Avoid_: Adjusted age

## Entries

**Entry**:
One logged event for a Baby, attributed to the Member who logged it. Any Entry can carry notes.
_Avoid_: Log, record, event

**Timed entry**:
An Entry with a start time and an end time, both editable while it runs and after it ends.
_Avoid_: Session, activity

**Moment**:
An Entry logged at a single point in time with no duration. A Breastfeed, Pumping session, or timed Custom category can be logged as a Moment instead of a Timed entry. The choice is made when it is logged.
_Avoid_: Untimed entry, quick log

**Entry editor**:
Where a Member logs a new Entry or changes one. What it shows depends on the Entry's kind and its state: new, running, ended, a Moment, or a past Entry being edited.
_Avoid_: Log sheet, Entry detail screen

**Breastfeed**:
A feed at the breast, made of one or more ordered Sides. Either a Timed entry, where each Side has its own times, or a Moment, where the Sides carry no times.
_Avoid_: Nursing, feeding session

**Side**:
One stretch of a Breastfeed or Pumping session on one breast, with its own start and end time when timed. A Pumping session's Side may cover both breasts at once.
_Avoid_: Breast, segment

**Continue**:
To restart a paused timed Breastfeed or Pumping session after a break, with a new Side from now. The break is the gap between Sides and never counts toward its time. Continuing is offered from the Timer bar and Lock Screen for 5 minutes after pause, from the session's Quick action for 30 minutes (even after dismissing the stopped card), and from the session's editor. Moments can't be continued.
_Avoid_: Resume

**Bottle feed**:
An Entry recording a bottle, with optional amount and contents (breast milk, formula, or mixed).
_Avoid_: Bottle, formula feed

**Feed**:
Either a Breastfeed or a Bottle feed.

**Feed interval**:
The time between the starts of two consecutive Breastfeeds or two consecutive Bottle feeds. When a Member asks for all Feeds together, the interval runs from one Feed's start to the next, regardless of kind.

**Pumping session**:
Milk expressed over one or more ordered Sides, with optional amounts per breast and for both together. Either a Timed entry or a Moment. The app labels it "Pumping".
_Avoid_: Pump, expression

**Diaper change**:
An Entry recording a diaper as wet, dirty, or mixed. A mixed diaper counts as both wet and dirty, and as one Diaper change overall.
_Avoid_: Diaper, nappy

**Sleep**:
A Timed entry for a stretch of sleep, with an optional location. A Sleep that starts in the Family's Overnight is night sleep; any other is a nap.
_Avoid_: Nap, rest

**Overlapping Sleeps**:
Two or more of one Baby's Sleeps whose times cross, such as a Sleep started on the Watch while another ran on an iPhone. Sleeps that only touch end to start don't overlap, and two running Sleeps always do. The app shows them for a Member to fix and never deletes, merges, or ends one itself.
_Avoid_: Duplicate sleeps, conflicting sleeps

**Measurement**:
An Entry recording the Baby's weight, height, or head circumference at a point in time.
_Avoid_: Growth entry

**Percentile**:
Where a Measurement falls on a reference growth curve for babies of the same age (or Corrected age) and sex: WHO up to 24 months, CDC after.
_Avoid_: Growth score, rank

**Note**:
An Entry recording something worth remembering that fits no other kind, as freeform text at a point in time. Its text is the Entry's notes.
_Avoid_: Journal entry, memo, comment

**Custom category**:
A kind of Entry a Family defines, either a single moment or timed, with an optional number and unit.
_Avoid_: Custom tracker, tag

**Medication**:
A medicine, vitamin, or supplement a Family sets up once so Members can log Doses of it for any Baby. It has a name, a unit, and an icon, which is the unit's glyph until a Member picks an SF Symbol.
_Avoid_: Medicine, med, drug, prescription

**Dose**:
An Entry recording one Medication given to a Baby at a point in time, with an optional amount in the Medication's unit.
_Avoid_: Medication entry, administration, intake

**Default dose**:
The amount of a Medication a Baby usually gets. Each Baby has their own, because doses depend on age and weight.
_Avoid_: Standard dose, preset amount

**Archived**:
A Medication the Family no longer gives, such as a finished course, or a Goal a Baby has outgrown. An Archived Medication can't be logged, but its Doses stay in history; an Archived Goal leaves Data but keeps its history. Any Member can bring either back.
_Avoid_: Deleted, inactive, hidden

**Goal**:
A target a Family sets for one Baby, such as at least 6 wet diapers a day or a 4-hour Sleep overnight. It measures one kind of Entry or Custom category, by a total, the longest one, an average per Entry, or a daily average. Its schedule is steady, age-stepped, or custom. Steady judges the same window every day. Age-stepped has a target per day of the Baby's life. Custom has a target for each calendar day from a start day to an end day the Member picks, and shows before it starts without being judged. Changing a steady Goal's target applies from today on, unless the Member updates past days too.
_Avoid_: Target, milestone, reminder

**Overnight**:
The Family's night, as a start and end time of day, 7:00 PM to 7:00 AM unless a Parent changes it. It decides which Sleeps are night sleep and bounds Overnight Goals, and Daytime is the rest of the day. Each Overnight belongs to the evening it starts.
_Avoid_: Night, bedtime, night mode

**Family default**:
A preset a Family sets so it doesn't have to answer the same detail every time, such as a Bottle feed's usual contents or a Diaper change's usual contents.
_Avoid_: Preference, setting

**Quick action**:
A button on the Home Screen for a kind of Entry. A tap opens the editor to choose details; a long-press starts or logs it straight away. Starting a timer, from a long-press or a Side button, also opens that timer's editor, unless the Member turned that off. Within 30 minutes of a Breastfeed or Pumping session pausing, its Quick action first asks whether to Continue it or start a new one, even after its stopped controls are dismissed. Widgets and Shortcuts always start a new one. Each Member arranges their own.
_Avoid_: Shortcut, button, tile

**All actions**:
The last tile under Quick actions, always there. It opens a menu of every kind the Family can log, built-in and Custom categories, including ones the Member removed from Home. Choosing one opens its editor. It isn't a Quick action, so it can't be moved or removed.
_Avoid_: More, overflow menu

**Logging style**:
A Member's own choice, per kind, of whether a Quick action's long-press starts a timer or logs a Moment.
_Avoid_: Mode, logging preference

**Log list style**:
A Member's own choice of how densely the Home Screen shows each day's Entries. Comfortable gives every Entry roomy rows with its details on their own lines; Compact fits more Entries on screen by putting each one's details beside its name.
_Avoid_: Home style, log style, view mode, layout

**Chapters**:
A Member's own choice to split each day on the Home Screen at every Sleep, Feed, or Pumping session, folding what happened in between under one line that shows how long the stretch lasted. Off unless the Member turns it on.
_Avoid_: Legs, groups, sections, timeline

**Timer limit**:
How long a Side or Timed entry may run before the app asks whether it was forgotten. Every kind starts with a sensible Family default that the Family can change.
_Avoid_: Timeout, max duration

**Timer bar**:
Where every running Timed entry in the Family shows on each tab, for any Baby, with its time so far and the buttons to switch Sides, pause Breastfeed or Pumping, or end Sleep and Custom timers. Paused Breastfeed and Pumping sessions stay for 5 minutes with frozen time and Continue buttons, and can be swiped left, right, or down to dismiss when shown alone or in an expanded stack. Several cards stack under the top one (running above paused), and a tap lists them all.
_Avoid_: Now playing bar, mini player, floating banner, status pill

## Data

**Trash**:
Where deleted Entries wait for 7 days before they are gone for good. A Parent can restore any of them; a Caregiver only the ones they deleted.
_Avoid_: Recently deleted, archive, bin

**Edit history**:
Every change any Member made to a completed Entry, a Moment, a Medication, or a Default dose in the last 30 days, with who made it, when, and each changed detail before and after. Starting, pausing, ending, and Continuing a timer aren't changes. Every Member can see it, on the Entry and as one list for the Family. A Parent can undo any change; a Caregiver can undo their own.
_Avoid_: Audit log, activity, changelog, history

**Export**:
A copy of a Family's data that parents take with them: spreadsheet files for reading, plus one complete file babylog can import back.
_Avoid_: Backup, download

**Import**:
Bringing Entries into a Family from an Export or from another baby tracker app. Entries from another app are marked as imported, and importing the same data twice adds nothing new.
_Avoid_: Migration, restore

**Milk flow**:
Breast milk pumped in a Family against breast milk fed by bottle, day by day, with its 7-day rolling average of daily net and the average per day. Pumping sessions count what they recorded. Bottle feeds of breast milk count, and mixed ones count in full. Formula never counts, and a Bottle feed with no contents set is left out. It covers every Baby in the Family, so it reads the same on each Baby's Data tab, and shows only once a Pumping session in the range records an amount.
_Avoid_: Milk stash, supply, inventory

**Insight**:
A recurring change that stands out from a Baby's usual logged routine, even if only the timing has changed. Comparisons exclude standalone Notes and any text written in an Entry's notes.
_Avoid_: Alert, recommendation, tip, AI summary

**Highlight**:
The single card in Data that shows one Insight or combines related Insights from the same days or nights. It stays visible until the Member dismisses it or a stronger change replaces it.

**Ask**:
A private, temporary Q&A session where a Member asks read-only questions about one Baby's Entries and Notes. Nothing is saved or synced, and it clears when closed.
_Avoid_: Chat, assistant, AI, bot

## Look

**Outfit**:
A look a Member picks for the app on their own device: its tint, its background, and sometimes an animation, each with a light and a dark version. Widgets wear it too. It never changes a Baby's own colour, and other Members don't see it.
_Avoid_: Theme, skin, appearance
