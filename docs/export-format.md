# babylog Export format

An Export is a zip holding two kinds of file:

- **CSV files** for reading in a spreadsheet: one per kind of Entry, plus one per Custom category.
- **`babylog-family.json`**, the complete Family. babylog imports from this file. This document describes it so other apps and scripts can read it or write it.

Settings > Import Data takes the JSON file on its own or the whole zip. It tells a babylog Export from a Mango export by this file: a zip that holds `babylog-family.json` is a babylog Export, even though its CSV files share names like `Sleep.csv` with Mango's. Finder's `__MACOSX` copies and `._` files don't count.

## The JSON document

UTF-8 JSON. Unknown keys are ignored when reading.

### Conventions

- **Times** are ISO 8601 strings with a UTC offset, such as `2026-03-09T07:10:00.000Z` or `2026-03-09T02:10:00-05:00`. Fractional seconds are optional.
- **Durations** are numbers of seconds.
- **Amounts are metric.** Volumes in milliliters, weight in kilograms, lengths in centimeters.
- **IDs** are opaque strings. babylog writes UUIDs, but any unique string works. IDs only need to be consistent within one file.
- **Optional fields** may be left out or set to `null`.

### Top level

| Key | Type | Notes |
| --- | --- | --- |
| `format` | string | Always `"babylog.family"`. |
| `version` | integer | `9`. babylog refuses a file whose version is newer than it knows. Version 2 lets a Pumping session's Side be `both`. Version 3 adds Moments: a Breastfeed or Pumping session with `at` and Sides without times. Version 4 adds Medications and Doses. Version 5 adds Notes. Version 6 adds a Baby's photo or emoji. Version 7 adds an emoji's background color. Version 8 adds Goals, the Family's Overnight, and a Baby's Birth time. Version 9 adds the `custom` Goal schedule. babylog still restores version 1 through 8 files. |
| `exportedAt` | time | When the Export was made. |
| `family` | Family | |
| `members` | [Member] | |
| `babies` | [Baby] | |
| `customCategories` | [Custom category] | Includes deleted categories. |
| `medications` | [Medication], optional | Includes Archived Medications. Empty when absent. |
| `entries` | [Entry] | Every Entry, oldest first, including Entries in the Trash. |
| `goals` | [Goal], optional | Includes Archived Goals, oldest first. Empty when absent. |

### Family

| Key | Type | Notes |
| --- | --- | --- |
| `id` | string | |
| `name` | string | |
| `settings.timerLimits.side` | seconds, optional | How long one Side of a Breastfeed runs before babylog checks in. `null` means no limit. |
| `settings.timerLimits.pumping` | seconds, optional | Same, for a Pumping session. |
| `settings.timerLimits.sleep` | seconds, optional | Same, for Sleep. |
| `settings.bottleContentsDefault` | string, optional | `breastMilk`, `formula`, or `mixed`. |
| `settings.diaperContentsDefault` | string, optional | `wet`, `dirty`, or `both`. |
| `settings.overnight` | object, optional | The Family's Overnight, as `{"start": minutes, "end": minutes}` counted from midnight, such as `{"start": 1140, "end": 420}` for 7:00 PM to 7:00 AM. That default when absent. |
| `ownerID` | string, optional | The Member ID of the Family owner. Absent from Exports made before Member roles. |

### Member

| Key | Type | Notes |
| --- | --- | --- |
| `id` | string | Entries name their Members by this ID. |
| `displayName` | string | |
| `role` | string, optional | `parent` or `caregiver`. Absent means `parent`. |

### Baby

| Key | Type | Notes |
| --- | --- | --- |
| `id` | string | |
| `name` | string | |
| `birthDate` | time | |
| `sex` | string | `female` or `male`. |
| `dueDate` | time, optional | |
| `photo` | string, optional | A square JPEG, base64 encoded. |
| `emoji` | string, optional | One emoji. A Baby has at most one of `photo` and `emoji`; with neither, babylog shows their initials. |
| `birthTime` | integer, optional | The time of day the Baby was born on `birthDate`, in minutes from midnight, such as `445` for 7:25 AM. |
| `emojiColor` | string, optional | The background behind `emoji`: `coral`, `peach`, `amber`, `sage`, `mint`, `sky`, `indigo`, `lavender`, `rose`, or `neutral`. Only with `emoji`. Without it, babylog picks a color from the Baby's `id`. |

### Custom category

| Key | Type | Notes |
| --- | --- | --- |
| `id` | string | |
| `name` | string | |
| `mode` | string | `moment` for a single moment, `timed` for a Timed entry. |
| `tracksNumber` | boolean | Whether its Entries carry a number. |
| `unit` | string, optional | The number's unit, such as `°C` or `ml`. Free text. |
| `timerLimit` | seconds, optional | Only for `timed`. No limit when absent. |
| `deletedAt` | time, optional | Set when the Family deleted the category. Its Entries stay. |

### Medication

| Key | Type | Notes |
| --- | --- | --- |
| `id` | string | |
| `name` | string | |
| `unit` | string | `milliliters`, `milligrams`, `drops`, `tablets`, `sachets`, `puffs`, `sprays`, `units`, or `other:` followed by free text, such as `other:capsules`. |
| `archivedAt` | time, optional | Set while the Medication is Archived. Its Doses stay. |
| `defaultDoses` | [Default dose] | At most one per Baby. A Default dose is `{"babyID": string, "amount": number}`, in the Medication's unit. |

### Goal

| Key | Type | Notes |
| --- | --- | --- |
| `id` | string | |
| `babyID` | string | A Baby in `babies`. |
| `name` | string, optional | A Member's own name. babylog makes one up when absent. |
| `subject` | object | What the Goal measures, as one key: `{"feed": {}}`, `{"breastfeed": {}}`, `{"bottle": {"_0": "any"}}` (or `breastMilk`, `formula`), `{"pumping": {}}`, `{"diaper": {"_0": "any"}}` (or `wet`, `dirty`), `{"sleep": {}}`, or `{"custom": {"_0": categoryID}}`. |
| `metric` | string | `totalCount`, `totalDuration`, `totalVolume`, `totalCustomNumber`, `longestDuration`, `averageDurationPerEntry`, `averageVolumePerEntry`, `averageCustomNumberPerEntry`, `dailyAverageCount`, `dailyAverageDuration`, `dailyAverageVolume`, or `dailyAverageCustomNumber`. Durations are seconds and volumes milliliters. |
| `schedule` | object | See below. |
| `preset` | object, optional | `{"groupID": string, "kind": string}` for a Goal a starter preset made. `kind` is `newbornDiaperChart`, `overnightSleepStretch`, or `dailyMilkAverage`. Goals made together share a `groupID`. |
| `createdAt` | time | |
| `archivedAt` | time, optional | Set while the Goal is Archived. |

A target is `{"atLeast": {"_0": number}}`, `{"atMost": {"_0": number}}`, or `{"range": {"min": number, "max": number}}`, in the metric's unit.

A `schedule` is one of:

- `{"steady": {"window": window, "revisions": [{"effectiveDay": {"year": 2026, "month": 3, "day": 9}, "comparison": target}]}}`. A `window` is `{"calendarDay": {}}`, `{"overnight": {}}`, `{"daytime": {}}`, `{"rolling24Hours": {}}`, or `{"rollingDays": {"_0": 7}}` (or `14`, `30`). Each revision's target holds from its day until the next; the earliest also covers the days before it.
- `{"ageStepped": {"steps": [{"dayNumber": 1, "comparison": target}], "endsAfterLastStep": false}}`. Day 1 is the day of birth, or the first 24 hours with a `birthTime`.
- `{"custom": {"start": {"year": 2026, "month": 3, "day": 12}, "targets": [target, target]}}`. The first target is for the `start` calendar day, and each one after it for the next day. The Goal ends with the last target. There must be at least one.

### Entry

| Key | Type | Notes |
| --- | --- | --- |
| `id` | string | |
| `babyID` | string | A Baby in `babies`. |
| `kind` | string | `diaper`, `breastfeed`, `bottle`, `pumping`, `sleep`, `measurement`, `custom`, `dose`, or `note`. |
| `details` | object | Depends on `kind`. See below. |
| `notes` | string, optional | Empty when absent. |
| `loggedBy` | string | A Member ID. |
| `lastEditedBy` | string, optional | A Member ID. `loggedBy` when absent. |
| `isImported` | boolean, optional | `true` for Entries brought in from another app. `false` when absent. |
| `createdAt` | time | When the Entry was logged. |
| `deletedAt` | time, optional | Set while the Entry is in the Trash. |

### Entry details

**`diaper`** (Diaper change)

| Key | Type | Notes |
| --- | --- | --- |
| `at` | time | |
| `contents` | string | `wet`, `dirty`, or `both`. |

**`breastfeed`** (Breastfeed)

| Key | Type | Notes |
| --- | --- | --- |
| `at` | time, optional | Set only for a Moment: a Breastfeed logged at one time with no duration. |
| `sides` | [Side] | In order. A Side is `{"breast": "left" or "right", "start": time, "end": time, optional}`. A Moment's Sides are just `{"breast": "left" or "right"}`. |
| `endedAt` | time, optional | Absent while the Breastfeed is running, and for a Moment. |

**`bottle`** (Bottle feed)

| Key | Type | Notes |
| --- | --- | --- |
| `at` | time | |
| `amountMilliliters` | number, optional | |
| `contents` | string, optional | `breastMilk`, `formula`, or `mixed`. |
| `start`, `end` | time, optional | When the bottle was timed. |

**`pumping`** (Pumping session)

| Key | Type | Notes |
| --- | --- | --- |
| `at` | time, optional | Set only for a Moment, as for a Breastfeed. |
| `sides` | [Side] | As for a Breastfeed, except `breast` may also be `"both"`, for both breasts at once. |
| `leftMilliliters`, `rightMilliliters` | number, optional | |
| `endedAt` | time, optional | Absent while the session is running, and for a Moment. |

**`sleep`** (Sleep)

| Key | Type | Notes |
| --- | --- | --- |
| `start` | time | |
| `end` | time, optional | Absent while the Sleep is running. |
| `location` | string, optional | `crib`, `contact`, or `stroller`. |

**`measurement`** (Measurement)

| Key | Type | Notes |
| --- | --- | --- |
| `at` | time | |
| `kind` | string | `weight`, `height`, or `headCircumference`. |
| `value` | number | |
| `unit` | string | `kg` for weight, `cm` otherwise. babylog refuses any other unit rather than guess. |

**`custom`** (an Entry of a Custom category)

| Key | Type | Notes |
| --- | --- | --- |
| `categoryID` | string | A category in `customCategories`. |
| `mode` | string | `moment` or `timed`. A `moment` category's Entries are always `moment`. A `timed` category's Entry may be either. |
| `at` | time | For a `moment`. |
| `start` | time | For `timed`. |
| `end` | time, optional | For `timed`. Absent while it runs. |
| `value` | number, optional | The number, in the category's unit. |

**`dose`** (Dose)

| Key | Type | Notes |
| --- | --- | --- |
| `medicationID` | string | A Medication in `medications`. |
| `at` | time | |
| `amount` | number, optional | In the Medication's unit. Absent when the Member wasn't sure how much was given. |

**`note`** (Note)

| Key | Type | Notes |
| --- | --- | --- |
| `at` | time | |

A Note's text is the Entry's `notes`.

### A minimal file

```json
{
  "format": "babylog.family",
  "version": 9,
  "exportedAt": "2026-03-10T09:00:00Z",
  "family": { "id": "f1", "name": "Our Family", "settings": { "timerLimits": { "side": 2700 } } },
  "members": [{ "id": "m1", "displayName": "Sam" }],
  "babies": [{ "id": "b1", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male" }],
  "customCategories": [],
  "entries": [
    {
      "id": "e1",
      "babyID": "b1",
      "kind": "diaper",
      "details": { "at": "2026-03-09T06:00:00-05:00", "contents": "wet" },
      "loggedBy": "m1",
      "createdAt": "2026-03-09T11:00:00Z"
    }
  ]
}
```

## Importing

babylog imports a file into the Family that's open, so the same file twice adds nothing new.

- **Babies.** Each Baby in the file goes into the Family's Baby with the same ID, or else the one with the same name, sex, and birth date within a day. A Baby with no match becomes a new Baby with the file's profile, including any `birthTime`. The person importing can pick another Baby for each.
- **Custom categories and Medications.** Each matches the Family's one with the same ID, or else the same name: a Custom category by name and mode, a Medication by name. A missing one is added. When a matched Medication or Custom category keeps another unit (or doesn't track numbers), the numeric value moves into its notes, as in `2.5 ml` or `37 °C`, so no number changes unit. Default doses are added only for a Medication in the same unit and a Baby that has none.
- **Entries.** An Entry the Baby already has, in the log or the Trash, is skipped: one with the same ID, or else the same details, times to the second, and notes. Each Entry keeps who logged it, when, and whether it came from another app.
- **Goals.** Each active Goal (and Archived Goals into an empty Family) is added for its matched Baby, skipping any Goal already imported. Paired preset Goals keep sharing one `preset.groupID`.
- **Empty Family.** Into a Family with no Babies, Custom categories, Medications, Entries, or Goals, babylog restores the file whole: the Family's name and settings (including `overnight`), every Member, Archived Goals, and the Trash too. Otherwise those stay as they are, and only Members credited with an imported Entry are added. A Member already in the Family keeps their role.

When the file came from a different Family, babylog gives each new Baby, Custom category, Medication, Entry, Goal, and preset group a new ID and rewrites the references to match.

## The CSV files

The CSV files are for people, not for importing. Each has a header row and one row per Entry, oldest first. Entries in the Trash are left out.

- `Diaper changes.csv`, `Breastfeeds.csv`, `Bottle feeds.csv`, `Pumping sessions.csv`, `Sleep.csv`, `Measurements.csv`, `Doses.csv`, and `Notes.csv`, always present. `Doses.csv` names each Dose's Medication and puts its unit in a `Unit` column, since each Medication has its own. `Notes.csv` has only a time, with each Note's text in `Notes`.
- One file per Custom category, named after it.

Every row starts with the Baby's name and ends with `Notes`, `Logged by`, and `Imported`. Times appear twice: local time as `2026-03-09 02:00:00`, then ISO 8601 with the offset. Timed kinds have `Start`, `End`, and `Duration (min)`. `Duration (min)` is the time between `Start` and `End` for Sleep and timed Custom categories, and the total time of the Sides for Breastfeeds and Pumping sessions (leaving out any break before a Continue); it is blank while a timer is running. A Moment of a timed kind fills in only `Start`: its `End`, `Duration (min)`, and minutes per Side are blank. Units are in the column headers, such as `Amount (ml)` and `Weight (kg)`.
