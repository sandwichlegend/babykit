import BabylogCore
import BabylogSync
import BabylogTestSupport
import Foundation

enum Samples {
    static let family = FamilyID(rawValue: "family")
    static let baby = BabyID(rawValue: "robin")
    static let nine = utc(2026, 3, 10, 9)
    /// A time no millisecond clock can hold, which iCloud would round if it were stored as a date.
    static let fine = Date(timeIntervalSinceReferenceDate: 794_826_000.123_456_7)

    static let left = Side<Breast>(breast: .left, start: nine, end: fine)
    static let right = Side<Breast>(breast: .right, start: fine)
    static let category = CustomCategoryID(rawValue: "tummy-time")
    static let medication = MedicationID(rawValue: "tylenol")

    static let payloads: [EntryPayload] = [
        .diaper(DiaperChange(at: fine, contents: .wet)),
        .diaper(DiaperChange(at: nine, contents: .both)),
        .breastfeed(Breastfeed(sides: [left, right])),
        .breastfeed(Breastfeed(sides: [left], endedAt: fine)),
        .breastfeed(Breastfeed(sides: [])),
        .bottle(BottleFeed(at: nine)),
        .bottle(BottleFeed(at: nine, amount: Volume(milliliters: 120), contents: .formula, start: nine, end: fine)),
        .pumping(PumpingSession(sides: [Side(breast: .right, start: fine)])),
        .pumping(PumpingSession(
            sides: [Side(breast: .left, start: nine, end: fine), Side(breast: .both, start: fine, end: fine + 60)],
            amounts: [.left: Volume(milliliters: 60), .right: Volume(milliliters: 45.5)],
            endedAt: fine + 60
        )),
        .sleep(Sleep(start: nine)),
        .sleep(Sleep(start: nine, end: fine, location: .crib)),
        .measurement(BabyMeasurement(at: nine, kind: .weight, value: 4.215)),
        .measurement(BabyMeasurement(at: nine, kind: .headCircumference, value: 38)),
        .custom(CustomEntry(categoryID: category, timing: .moment(at: nine))),
        .custom(CustomEntry(categoryID: category, timing: .timed(start: nine, end: nil), value: 3)),
        .custom(CustomEntry(categoryID: category, timing: .timed(start: nine, end: fine), value: 37.5)),
        .pumping(PumpingSession(sides: [Side(breast: .both, start: fine)])),
        .breastfeed(Breastfeed(.moment(at: fine, sides: [.left, .right]))),
        .pumping(PumpingSession(.moment(at: nine, sides: [.both]), amounts: [.both: Volume(milliliters: 30)])),
        .dose(Dose(medicationID: medication, at: fine, amount: 2.5)),
        .dose(Dose(medicationID: medication, at: nine)),
        .note(Note(at: fine)),
        .note(Note(at: nine)),
    ]

    static let entries: [Entry] = payloads.enumerated().map { index, payload in
        Entry(
            id: EntryID(rawValue: "entry-\(index)"),
            babyID: baby,
            payload: payload,
            notes: index.isMultiple(of: 2) ? "" : "rash 🍑",
            loggedBy: mum,
            lastEditedBy: index.isMultiple(of: 3) ? dad : mum,
            isImported: index.isMultiple(of: 4),
            deletedAt: index.isMultiple(of: 5) ? fine : nil,
            deletedBy: index.isMultiple(of: 5) ? dad : nil,
            createdAt: fine,
            checkInDismissedFor: index.isMultiple(of: 6) ? nine : nil
        )
    }

    static let families: [Family] = [
        Family(id: family, name: "Home", createdAt: fine),
        Family(
            id: family,
            name: "Home",
            settings: FamilySettings(
                timerLimits: TimerLimits(side: nil, pumping: .seconds(1800), sleep: nil),
                bottleContentsDefault: .breastMilk,
                diaperContentsDefault: .dirty,
                overnight: OvernightWindow(start: ClockTime(hour: 20, minute: 30), end: ClockTime(hour: 6))
            ),
            createdAt: nine,
            ownerID: mum
        ),
    ]

    static let members: [Member] = [
        Member(id: mum, familyID: family, displayName: "Mum"),
        Member(id: dad, familyID: family, displayName: "Dad", role: .caregiver),
    ]

    static let pendingRoles: [PendingRole] = [PendingRole(id: "_gran", familyID: family, role: .caregiver)]

    static let babies: [Baby] = [
        Baby(id: baby, familyID: family, name: "Robin", birthDate: fine, sex: .female),
        Baby(id: baby, familyID: family, name: "Robin", birthDate: nine, sex: .male, dueDate: fine),
        Baby(id: baby, familyID: family, name: "Robin", birthDate: nine, sex: .female, avatar: .emoji("🐣")),
        Baby(id: baby, familyID: family, name: "Robin", birthDate: nine, sex: .female, avatar: .photo(Data([0xFF, 0xD8, 0xFF, 0xD9]))),
        Baby(id: baby, familyID: family, name: "Robin", birthDate: nine, sex: .female, avatar: .emoji("🦊", color: .sky)),
        Baby(id: baby, familyID: family, name: "Robin", birthDate: nine, sex: .female, birthTime: ClockTime(hour: 7, minute: 25)),
    ]

    static let categories: [CustomCategory] = [
        CustomCategory(id: category, familyID: family, name: "Tummy time", mode: .timed),
        CustomCategory(
            id: category,
            familyID: family,
            name: "Temperature",
            mode: .moment,
            unit: "°C",
            tracksNumber: true,
            timerLimit: .seconds(600),
            iconSymbol: "thermometer.medium",
            colorName: "orange",
            deletedAt: fine
        ),
    ]

    static let medications: [Medication] = [
        Medication(id: medication, familyID: family, name: "Tylenol", unit: .milliliters, symbol: "cross.vial"),
        Medication(id: medication, familyID: family, name: "Saline", unit: .other("squirts"), archivedAt: fine),
    ]

    static let goals: [Goal] = [
        Goal(
            id: GoalID(rawValue: "wets"),
            familyID: family,
            babyID: baby,
            subject: .diaper(.wet),
            metric: .totalCount,
            schedule: .ageStepped(steps: [GoalAgeStep(dayNumber: 1, comparison: .atLeast(1)), GoalAgeStep(dayNumber: 5, comparison: .atLeast(6))], endsAfterLastStep: false),
            preset: GoalPresetTag(groupID: "newborn", kind: .newbornDiaperChart),
            createdAt: nine
        ),
        Goal(
            id: GoalID(rawValue: "temperature"),
            familyID: family,
            babyID: baby,
            name: "Fever watch 🌡️",
            subject: .custom(category),
            metric: .averageCustomNumberPerEntry,
            schedule: .steady(window: .calendarDay, revisions: [
                GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 1), comparison: .atMost(38)),
                GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 9), comparison: .range(min: 36.5, max: 37.5)),
            ]),
            createdAt: fine,
            archivedAt: fine
        ),
        Goal(
            familyID: family,
            babyID: baby,
            subject: .sleep,
            metric: .longestDuration,
            schedule: .steady(window: .overnight, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 10), comparison: .atLeast(14_400))]),
            createdAt: nine
        ),
    ]

    static let defaultDoses: [DefaultDose] = [DefaultDose(medicationID: medication, babyID: baby, amount: 1.25)]

    static let editChanges: [EditChange] = [
        EditChange(
            id: EditChangeID(rawValue: "change-entry"),
            familyID: family,
            target: .entry(EntryID(rawValue: "entry-1")),
            editedBy: dad,
            editedByName: "Dad",
            editedAt: fine,
            diffs: [
                EditFieldDiff(key: .diaperContents, before: .string("wet"), after: .string("both")),
                EditFieldDiff(key: .notes, before: .string(""), after: .string("rash 🍑")),
                EditFieldDiff(key: .startedAt, before: .date(nine), after: .date(fine)),
            ],
            undoOf: EditChangeID(rawValue: "change-earlier")
        ),
        EditChange(
            familyID: family,
            target: .medication(medication),
            editedBy: mum,
            editedByName: nil,
            editedAt: nine,
            diffs: [EditFieldDiff(key: .name, before: .string("Tylenol"), after: .string("Calpol"))]
        ),
        EditChange(
            familyID: family,
            target: .defaultDose(medicationID: medication, babyID: baby),
            editedBy: mum,
            editedByName: "Mum",
            editedAt: fine,
            diffs: [EditFieldDiff(key: .amount, before: .null, after: .double(1.25))]
        ),
    ]

    static func record(_ value: some FieldMapConvertible, at now: Date = fine) -> FieldRecord {
        var record = FieldRecord(ref: RecordRef(familyID: family, type: type(of: value).recordType, id: value.recordID))
        record.set(value.fields, at: now)
        return record
    }

    static var records: [FieldRecord] {
        entries.map { record($0) } + families.map { record($0) } + members.map { record($0) }
            + babies.map { record($0) } + categories.map { record($0) }
            + medications.map { record($0) } + defaultDoses.map { record($0) } + pendingRoles.map { record($0) }
            + editChanges.map { record($0) } + goals.map { record($0) }
    }
}

