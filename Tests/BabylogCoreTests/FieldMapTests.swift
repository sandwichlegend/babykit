import BabylogCore
import Foundation
import Testing

@Suite("Field maps")
struct FieldMapTests {
    static let family = FamilyID(rawValue: "family")
    static let baby = BabyID(rawValue: "baby")

    static let payloads: [EntryPayload] = [
        .diaper(DiaperChange(at: utc(2026, 3, 10, 9), contents: .both)),
        .breastfeed(Breastfeed(
            sides: [
                Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 12)),
                Side(breast: .right, start: utc(2026, 3, 10, 9, 13)),
            ]
        )),
        .breastfeed(Breastfeed(
            sides: [Side(breast: .right, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 20))],
            endedAt: utc(2026, 3, 10, 9, 20)
        )),
        .bottle(BottleFeed(at: utc(2026, 3, 10, 9))),
        .bottle(BottleFeed(
            at: utc(2026, 3, 10, 9),
            amount: Volume(milliliters: 120),
            contents: .formula,
            start: utc(2026, 3, 10, 9),
            end: utc(2026, 3, 10, 9, 25)
        )),
        .pumping(PumpingSession(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 15))],
            amounts: [.left: Volume(milliliters: 60), .right: Volume(milliliters: 45.5)],
            endedAt: utc(2026, 3, 10, 9, 15)
        )),
        .pumping(PumpingSession(sides: [Side(breast: .right, start: utc(2026, 3, 10, 9))])),
        .breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 9), sides: [.left, .right]))),
        .pumping(PumpingSession(.moment(at: utc(2026, 3, 10, 9), sides: [.left, .both]), amounts: [.right: Volume(milliliters: 20)])),
        .sleep(Sleep(start: utc(2026, 3, 10, 9))),
        .sleep(Sleep(start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 11), location: .stroller)),
        .measurement(BabyMeasurement(at: utc(2026, 3, 10, 9), kind: .weight, value: 4.82)),
        .measurement(BabyMeasurement(at: utc(2026, 3, 10, 9), kind: .headCircumference, value: 38.5)),
        .custom(CustomEntry(categoryID: CustomCategoryID(rawValue: "bath"), timing: .timed(start: utc(2026, 3, 10, 9), end: nil))),
        .custom(CustomEntry(
            categoryID: CustomCategoryID(rawValue: "bath"),
            timing: .timed(start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 10))
        )),
        .custom(CustomEntry(categoryID: CustomCategoryID(rawValue: "temp"), timing: .moment(at: utc(2026, 3, 10, 9)), value: 37.2)),
        .note(Note(at: utc(2026, 3, 10, 9))),
    ]

    static func roundTrip<Record: FieldMapConvertible>(_ value: Record) throws -> Record {
        try Record(recordID: value.recordID, familyID: family, fields: value.fields)
    }

    @Test("Every kind of Entry survives the trip through a field map", arguments: payloads)
    func entryRoundTrip(payload: EntryPayload) throws {
        let entry = Entry(
            babyID: Self.baby,
            payload: payload,
            notes: "fussy",
            loggedBy: mum,
            lastEditedBy: dad,
            isImported: true,
            deletedAt: utc(2026, 3, 11),
            createdAt: utc(2026, 3, 10, 9, 30)
        )

        #expect(try Self.roundTrip(entry) == entry)
    }

    @Test("A Baby survives the trip, with and without a due date", arguments: [nil, utc(2026, 2, 14)])
    func babyRoundTrip(dueDate: Date?) throws {
        let baby = Baby(familyID: Self.family, name: "Robin", birthDate: utc(2026, 1, 5), sex: .male, dueDate: dueDate)

        #expect(try Self.roundTrip(baby) == baby)
    }

    @Test("A Baby's photo, emoji with or without a color, or no avatar survives the trip", arguments: [
        nil, BabyAvatar.emoji("🦊"), BabyAvatar.emoji("👩🏽‍🍼"), BabyAvatar.photo(Data([0xFF, 0xD8, 0xFF, 0x00, 0x01])),
        BabyAvatar.emoji("🦊", color: .sky), BabyAvatar.emoji("👩🏽‍🍼", color: .neutral),
    ])
    func babyAvatarRoundTrip(avatar: BabyAvatar?) throws {
        let baby = Baby(familyID: Self.family, name: "Robin", birthDate: utc(2026, 1, 5), sex: .male, avatar: avatar)

        #expect(try Self.roundTrip(baby) == baby)
    }

    @Test("A Baby saved before avatars, with no avatar field, reads as having none")
    func babyWithoutAvatarField() throws {
        var fields = Baby(familyID: Self.family, name: "Robin", birthDate: utc(2026, 1, 5), sex: .male).fields
        fields[.encryptedAvatar] = nil

        #expect(try Baby(recordID: "baby", familyID: Self.family, fields: fields).avatar == nil)
    }

    @Test("An avatar field with an unknown tag, an empty emoji or photo, or bytes that aren't text is refused", arguments: [
        Data(), Data([0x03, 0x41]), Data([0x01]), Data([0x02]), Data([0x01, 0xFF, 0xFE]),
    ])
    func invalidAvatar(data: Data) throws {
        var fields = Baby(familyID: Self.family, name: "Robin", birthDate: utc(2026, 1, 5), sex: .male).fields
        fields[.encryptedAvatar] = .data(data)

        #expect(throws: FieldMapError.invalid(.encryptedAvatar)) {
            try Baby(recordID: "baby", familyID: Self.family, fields: fields)
        }
    }

    @Test("An unknown emoji color from a newer babylog falls back to the Baby's default color")
    func unknownEmojiColorFallsBack() throws {
        var fields = Baby(familyID: Self.family, name: "Robin", birthDate: utc(2026, 1, 5), sex: .male, avatar: .emoji("🦊")).fields
        fields[.encryptedEmojiColor] = .string("chartreuse")

        #expect(try Baby(recordID: "baby", familyID: Self.family, fields: fields).avatar == .emoji("🦊", color: nil))
    }

    @Test("A colored emoji still writes plain 0x01 bytes in encryptedAvatar so older clients can read it")
    func coloredEmojiKeepsLegacyAvatarBytes() throws {
        let fields = Baby(familyID: Self.family, name: "Robin", birthDate: utc(2026, 1, 5), sex: .male, avatar: .emoji("🦊", color: .sky)).fields

        #expect(fields[.encryptedAvatar] == .data(Data([0x01]) + Data("🦊".utf8)))
        #expect(fields[.encryptedEmojiColor] == .string("sky"))
    }

    @Test("A Family survives the trip with changed Timer limits and a Family default")
    func familyRoundTrip() throws {
        let family = Family(
            id: Self.family,
            name: "Home",
            settings: FamilySettings(
                timerLimits: TimerLimits(side: .seconds(30 * 60), pumping: nil, sleep: .seconds(3 * 60 * 60)),
                bottleContentsDefault: .breastMilk,
                diaperContentsDefault: .dirty
            ),
            createdAt: utc(2026, 1, 1)
        )

        #expect(try Self.roundTrip(family) == family)
    }

    @Test("A Family's Overnight survives the trip, and a Family saved before it, with neither field, has the default")
    func familyOvernight() throws {
        let overnight = OvernightWindow(start: ClockTime(hour: 21, minute: 15), end: ClockTime(hour: 5, minute: 45))
        let family = Family(id: Self.family, name: "Home", settings: FamilySettings(overnight: overnight), createdAt: utc(2026, 1, 1))
        var older = family.fields
        older[.overnightStart] = nil
        older[.overnightEnd] = nil

        #expect(try Self.roundTrip(family).settings.overnight == overnight)
        #expect(family.fields[.overnightStart] == .int(1275))
        #expect(try Family(recordID: Self.family.rawValue, familyID: Self.family, fields: older).settings.overnight == .default)
    }

    @Test("A Baby's Birth time survives the trip, and a Baby saved before it has none", arguments: [nil, ClockTime(hour: 0), ClockTime(hour: 23, minute: 59)])
    func babyBirthTime(birthTime: ClockTime?) throws {
        let baby = Baby(familyID: Self.family, name: "Robin", birthDate: utc(2026, 1, 5), sex: .male, birthTime: birthTime)
        var older = baby.fields
        older[.encryptedBirthTime] = nil

        #expect(try Self.roundTrip(baby) == baby)
        #expect(try Baby(recordID: "baby", familyID: Self.family, fields: older).birthTime == nil)
    }

    @Test("A Goal survives the trip", arguments: [
        Goal(familyID: family, babyID: baby, subject: .feed, metric: .totalCount,
             schedule: .steady(window: .rolling24Hours, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 1), comparison: .atLeast(8))]),
             createdAt: utc(2026, 3, 1)),
        Goal(familyID: family, babyID: baby, name: "Bottles", subject: .bottle(.breastMilk), metric: .dailyAverageVolume,
             schedule: .steady(window: .rollingDays(.thirty), revisions: [
                 GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 1), comparison: .range(min: 700, max: 900)),
                 GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 8), comparison: .atMost(1000)),
             ]),
             createdAt: utc(2026, 3, 1), archivedAt: utc(2026, 3, 9)),
        Goal(familyID: family, babyID: baby, subject: .diaper(.dirty), metric: .totalCount,
             schedule: .ageStepped(steps: [GoalAgeStep(dayNumber: 1, comparison: .atLeast(1))], endsAfterLastStep: true),
             preset: GoalPresetTag(groupID: "pair", kind: .newbornDiaperChart), createdAt: utc(2026, 3, 1)),
        Goal(familyID: family, babyID: baby, subject: .custom(CustomCategoryID(rawValue: "bath")), metric: .longestDuration,
             schedule: .steady(window: .daytime, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 1), comparison: .atLeast(600))]),
             createdAt: utc(2026, 3, 1)),
        Goal(familyID: family, babyID: baby, subject: .bottle(.breastMilk), metric: .totalVolume,
             schedule: .custom(start: CalendarDay(year: 2026, month: 3, day: 12), targets: [.atMost(600), .range(min: 400, max: 500)]),
             createdAt: utc(2026, 3, 1)),
    ] + [GoalSubject.breastfeed, .pumping, .sleep, .bottle(.any), .diaper(.any)].map {
        Goal(familyID: family, babyID: baby, subject: $0, metric: .totalCount,
             schedule: .steady(window: .overnight, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 1), comparison: .atLeast(1))]),
             createdAt: utc(2026, 3, 1))
    })
    func goalRoundTrip(goal: Goal) throws {
        #expect(try Self.roundTrip(goal) == goal)
    }

    @Test("Older builds can read the Goals list and skip a custom schedule")
    func olderScheduleReader() throws {
        enum PreviousSchedule: Decodable, Equatable {
            case steady(window: GoalWindow, revisions: [GoalTargetRevision])
            case ageStepped(steps: [GoalAgeStep], endsAfterLastStep: Bool)
        }
        let goal = Goal(
            familyID: Self.family, babyID: Self.baby, subject: .bottle(.any), metric: .totalVolume,
            schedule: .custom(start: CalendarDay(year: 2026, month: 3, day: 12), targets: [.atMost(600), .atMost(500)]),
            createdAt: utc(2026, 3, 1)
        )
        guard case .data(let data) = goal.fields[.schedule] else {
            Issue.record("Missing schedule")
            return
        }
        let old = try JSONDecoder().decode(PreviousSchedule.self, from: data)
        #expect(old == .ageStepped(steps: [], endsAfterLastStep: true))
        #expect(try Self.roundTrip(goal) == goal)
    }

    @Test("A Goal with an unknown subject, a filter it doesn't know, half a preset tag, or a schedule it can't read is refused", arguments: [
        (FieldKey.subjectKind, FieldValue.string("growth"), FieldMapError.invalid(.subjectKind)),
        (.filter, .string("mixed"), .invalid(.filter)),
        (.presetKind, .null, .invalid(.presetKind)),
        (.schedule, .data(Data("{}".utf8)), .invalid(.schedule)),
        (.metric, .string("medianCount"), .invalid(.metric)),
    ])
    func invalidGoal(key: FieldKey, value: FieldValue, error: FieldMapError) throws {
        let goal = Goal(familyID: Self.family, babyID: Self.baby, subject: .diaper(.wet), metric: .totalCount,
                        schedule: .ageStepped(steps: [GoalAgeStep(dayNumber: 1, comparison: .atLeast(1))], endsAfterLastStep: false),
                        preset: GoalPresetTag(groupID: "pair", kind: .newbornDiaperChart), createdAt: utc(2026, 3, 1))
        var fields = goal.fields
        fields[key] = value

        #expect(throws: error) { try Goal(recordID: goal.recordID, familyID: Self.family, fields: fields) }
    }

    @Test("A Member survives the trip")
    func memberRoundTrip() throws {
        let member = Member(id: mum, familyID: Self.family, displayName: "Mum")

        #expect(try Self.roundTrip(member) == member)
    }

    @Test("A Custom category survives the trip", arguments: [
        CustomCategory(familyID: family, name: "Bath", mode: .timed, timerLimit: .seconds(20 * 60)),
        CustomCategory(
            familyID: family, name: "Temperature", mode: .moment, unit: "°C", tracksNumber: true,
            iconSymbol: "thermometer.medium", colorName: "orange", deletedAt: utc(2026, 3, 1)
        ),
    ])
    func customCategoryRoundTrip(category: CustomCategory) throws {
        #expect(try Self.roundTrip(category) == category)
    }

    @Test("A field map missing a required field is refused")
    func missingField() throws {
        var fields = Baby(familyID: Self.family, name: "Robin", birthDate: utc(2026, 1, 5), sex: .male).fields
        fields[.birthDate] = nil

        #expect(throws: FieldMapError.missing(.birthDate)) {
            try Baby(recordID: "baby", familyID: Self.family, fields: fields)
        }
    }

    @Test("A field map holding an Entry kind this version does not know is refused")
    func unknownKind() throws {
        var fields = Entry(
            babyID: Self.baby,
            payload: .diaper(DiaperChange(at: utc(2026, 3, 10), contents: .wet)),
            loggedBy: mum,
            lastEditedBy: mum,
            createdAt: utc(2026, 3, 10)
        ).fields
        fields[.kind] = .string("solids")

        #expect(throws: FieldMapError.invalid(.kind)) {
            try Entry(recordID: "entry", familyID: Self.family, fields: fields)
        }
    }

    @Test("A babylog from before Moments reads a Moment as an ended feed of no length at its time")
    func momentBeforeMoments() throws {
        var fields = Entry(
            babyID: Self.baby,
            payload: .breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 9), sides: [.left, .right]))),
            loggedBy: mum,
            lastEditedBy: mum,
            createdAt: utc(2026, 3, 10, 9, 1)
        ).fields
        fields[.startedAt] = nil

        let read = try Entry(recordID: "entry", familyID: Self.family, fields: fields)

        #expect(read.breastfeed?.timing.timer?.state == .ended)
        #expect(read.breastfeed?.timing.timer?.sides == [Side(breast: .right, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9))])
        #expect(read.startedAt == utc(2026, 3, 10, 9))
    }

    @Test("A Moment whose times a babylog from before Moments edited reads as the edited timed feed")
    func momentTimesEditedBeforeMoments() throws {
        let moment = Entry(
            babyID: Self.baby,
            payload: .breastfeed(Breastfeed(.moment(at: utc(2026, 3, 10, 9), sides: [.left]))),
            loggedBy: mum,
            lastEditedBy: mum,
            createdAt: utc(2026, 3, 10, 9, 1)
        )
        let edited = Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 12))],
            endedAt: utc(2026, 3, 10, 9, 12)
        )
        var fields = moment.fields
        fields[.sides] = Entry(babyID: Self.baby, payload: .breastfeed(edited), loggedBy: mum, lastEditedBy: mum, createdAt: moment.createdAt).fields[.sides]
        fields[.endedAt] = .date(utc(2026, 3, 10, 9, 12))

        let read = try Entry(recordID: "entry", familyID: Self.family, fields: fields)

        #expect(read.payload == .breastfeed(edited))
    }

    @Test("Notes, a Baby's name, birth date, Birth time, avatar, and emoji color, and a Goal's name are the encrypted fields")
    func encryptedFields() {
        #expect(RecordType.entry.encryptedKeys == [.notes])
        #expect(RecordType.baby.encryptedKeys == [.name, .birthDate, .encryptedAvatar, .encryptedEmojiColor, .encryptedBirthTime])
        #expect(RecordType.goal.encryptedKeys == [.name])
        #expect(RecordType.family.encryptedKeys.isEmpty)
    }

    @Test("A Breastfeed is running on its open Side, paused between Sides, and ended once it has an end")
    func sideTimerState() {
        let open = Side<Breast>(breast: .right, start: utc(2026, 3, 10, 9, 13))
        let closed = Side<Breast>(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 12))
        let both = Side<PumpingBreast>(breast: .both, start: utc(2026, 3, 10, 9, 13))

        #expect(Breastfeed(sides: [closed, open]).timing.timer?.state == .running(open))
        #expect(Breastfeed(sides: [closed]).timing.timer?.state == .ended)
        #expect(Breastfeed(sides: [closed], endedAt: utc(2026, 3, 10, 9, 12)).timing.timer?.state == .ended)
        #expect(PumpingSession(sides: [both]).timing.timer?.state == .running(both))
    }
}
