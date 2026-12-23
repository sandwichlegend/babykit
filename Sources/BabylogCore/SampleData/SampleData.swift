import Foundation

public enum SampleSeed: String, Sendable, CaseIterable {
    case week
    case running
    case timerbar
    case empty
    case carousel
    /// The week, seen by a Caregiver: Sam owns the Family, the Trash holds an Entry each of Sam and the Caregiver deleted,
    /// and Edit history holds changes by Sam, the Caregiver, and Grandma.
    case caregiver
    /// The week with the caregiver seed's Edit history, seen by a Parent. Grandma has left the Family.
    case history
    /// Three weeks for Robin whose last four days show one Highlight: fewer wet diapers and fewer Breastfeeds.
    case insights
    /// The week with one active Goal and one Archived Goal for Robin.
    case goals
    /// Yesterday’s Bottle feeds, today’s Diaper changes and an existing Entry in Trash.
    case editAndRestore

    var hasEditHistory: Bool { self == .caregiver || self == .history }
}

extension BabyLog {
    /// Replaces every Family with `seed`'s sample Family, its Edit history included.
    public func plantSample(_ seed: SampleSeed, calendar: Calendar) throws -> FamilyID {
        try transaction {
            let family = try replaceAll(with: .sample(seed, now: now, calendar: calendar, member: currentMemberID))
            guard seed.hasEditHistory else { return family }
            let week = SampleWeek(now: now, calendar: calendar, you: currentMemberID.rawValue)
            for edit in try week.edits(in: self) {
                try plant(edit, in: family)
            }
            return family
        }
    }

    /// Records `edit` as a change whose after values are what the record holds now.
    private func plant(_ edit: SampleWeek.Edit, in familyID: FamilyID) throws {
        let current: FieldMap? = switch edit.target {
        case .entry(let id): try entry(id)?.fields
        case .medication(let id): try medication(id)?.fields
        case .defaultDose(let medicationID, let babyID): try value(DefaultDose.ref(of: medicationID, for: babyID, in: familyID), as: DefaultDose.self)?.fields
        }
        guard let current else { return }
        let diffs = edit.before.keys.sorted { $0.rawValue < $1.rawValue }.map { key in
            EditFieldDiff(key: key, before: edit.before[key] ?? .null, after: current[key] ?? .null)
        }
        try insert(
            EditChange(familyID: familyID, target: edit.target, editedBy: MemberID(rawValue: edit.by), editedByName: edit.name, editedAt: edit.at, diffs: diffs),
            in: familyID
        )
    }
}

extension FamilyArchive {
    public static func sample(_ seed: SampleSeed, now: Date, calendar: Calendar, member: MemberID) -> FamilyArchive {
        var week = SampleWeek(now: now, calendar: calendar, you: member.rawValue)
        switch seed {
        case .empty: break
        case .week, .carousel, .history, .goals: week.logWeek()
        case .caregiver:
            week.logWeek()
            week.add(.bottle(BottleFeed(at: week.at(-1, 15, 5), amount: Volume(milliliters: 90), contents: .formula)),
                     by: SampleWeek.sam, notes: "Logged twice", deletedAt: week.at(-1, 15, 10))
        case .running:
            week.logWeek()
            week.add(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: now.addingTimeInterval(-8 * 60))])))
        case .timerbar:
            week.logWeek()
            week.add(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: now.addingTimeInterval(-4 * 60))])))
            week.add(.sleep(Sleep(start: now.addingTimeInterval(-42 * 60), location: .crib)), for: SampleWeek.wren)
        case .insights: week.logInsights()
        case .editAndRestore: week.logEditAndRestore()
        }
        let logs = seed != .empty
        var babies = [Baby(id: SampleWeek.robin, name: "Robin", birthDate: week.day(-91), sex: .female, dueDate: nil)]
        switch seed {
        case .timerbar, .insights:
            babies.append(Baby(id: SampleWeek.wren, name: "Wren", birthDate: week.day(-91), sex: .male, dueDate: nil))
        case .carousel:
            babies[0].emoji = "🦊"
            babies[0].emojiColor = .coral
            babies += [
                Baby(id: SampleWeek.wren, name: "Wren", birthDate: week.day(-80), sex: .male, dueDate: nil, emoji: "🐣", emojiColor: .amber),
                Baby(id: "sample-baby-juno", name: "Juno", birthDate: week.day(-70), sex: .female, dueDate: nil, emoji: "🐻", emojiColor: .sage),
                Baby(id: "sample-baby-kit", name: "Kit", birthDate: week.day(-60), sex: .male, dueDate: nil, emoji: "🐳", emojiColor: .sky),
                Baby(id: "sample-baby-sage", name: "Sage", birthDate: week.day(-50), sex: .female, dueDate: nil, emoji: "🦋", emojiColor: .lavender),
            ]
        case .week, .running, .empty, .caregiver, .history, .goals, .editAndRestore: break
        }
        var members = [Member(id: member.rawValue, displayName: "Alex"), Member(id: SampleWeek.sam, displayName: "Sam")]
        var family = Family(id: SampleWeek.familyID, name: "Our Family", settings: Settings(FamilySettings()))
        if seed == .caregiver {
            family.ownerID = SampleWeek.sam
            members = [
                Member(id: member.rawValue, displayName: "Alex", role: .caregiver),
                Member(id: SampleWeek.sam, displayName: "Sam", role: .parent),
                Member(id: SampleWeek.grandma, displayName: "Grandma", role: .caregiver),
            ]
        }
        return FamilyArchive(
            format: formatName,
            version: currentVersion,
            exportedAt: now,
            family: family,
            members: members,
            babies: babies,
            customCategories: logs ? [CustomCategory(
                id: SampleWeek.tummyTime, name: "Tummy time", mode: .timed, tracksNumber: false, unit: nil, timerLimit: 30 * 60, deletedAt: nil
            )] : [],
            medications: logs ? [
                Medication(id: SampleWeek.vitaminD, name: "Vitamin D", unit: .milliliters, archivedAt: nil,
                           defaultDoses: [DefaultDose(babyID: SampleWeek.robin, amount: 1)]),
                Medication(id: SampleWeek.probiotic, name: "Probiotic", unit: .drops, archivedAt: nil,
                           defaultDoses: [DefaultDose(babyID: SampleWeek.robin, amount: 5)]),
            ] : [],
            entries: week.entries,
            goals: seed == .goals ? week.sampleGoals() : []
        )
    }
}

extension DailyCharts {
    public static func sampleNewbornWeek(ending date: Date, calendar: Calendar) -> (charts: DailyCharts, goals: [GoalEvaluation]) {
        let evening = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: date) ?? date
        let member = MemberID(rawValue: "sample-member")
        var week = SampleWeek(now: evening, calendar: calendar, you: member.rawValue)
        week.logWeek()
        let range = ChartRange.sevenDays
        let days = (1 - range.rawValue...0).map(week.day)
        let baby = Baby(id: BabyID(rawValue: SampleWeek.robin), familyID: FamilyID(rawValue: SampleWeek.familyID), name: "Robin", birthDate: days[0], sex: .female)
        let entries = week.entries.filter { entry in
            switch entry.payload {
            case .breastfeed(let feed): feed.timing.timer != nil
            case .diaper: true
            default: false
            }
        }.map { entry in
            Entry(id: EntryID(rawValue: entry.id), babyID: baby.id, payload: entry.payload,
                  loggedBy: member, lastEditedBy: member, deletedAt: entry.deletedAt, createdAt: entry.createdAt)
        }
        let charts = DailyCharts(range: range, days: days, now: evening, calendar: calendar, entries: entries, categories: [])
        let goals = GoalPresets.newbornDiaperChart(familyID: baby.familyID, babyID: baby.id, now: evening).compactMap {
            GoalEvaluator.evaluate($0, baby: baby, settings: FamilySettings(), entries: entries, now: evening, calendar: calendar)
        }
        return (charts, goals)
    }
}

private struct SampleWeek {
    static let familyID = "sample-family"
    static let robin = "sample-baby-robin"
    static let wren = "sample-baby-wren"
    static let sam = "sample-member-sam"
    static let grandma = "sample-member-grandma"
    static let tummyTime = "sample-category-tummy-time"
    static let vitaminD = "sample-medication-vitamin-d"
    static let probiotic = "sample-medication-probiotic"

    let now: Date
    let calendar: Calendar
    let you: String
    var entries: [FamilyArchive.Entry] = []

    func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
    }

    func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        let drift = [0, 7, -5, 12, 3, -8, 5][(day % 7 + 7) % 7]
        return calendar.date(byAdding: .minute, value: hour * 60 + minute + drift, to: self.day(day))!
    }

    struct Edit {
        let target: EditTarget
        let by: String
        let name: String
        let at: Date
        /// What each changed detail held before the change. The record holds what it holds after.
        let before: FieldMap
    }

    /// Sam topped up a Bottle feed, you fixed a Diaper change, Grandma raised a Default dose, and Sam renamed a Medication.
    @MainActor
    func edits(in store: BabyLog) throws -> [Edit] {
        let robin = BabyID(rawValue: Self.robin)
        func entry(_ kind: EntryKind, at time: Date) throws -> EditTarget? {
            try store.entries(for: robin, kind: kind, from: time, to: time.addingTimeInterval(1)).first.map { .entry($0.id) }
        }
        var edits: [Edit] = []
        if let bottle = try entry(.bottle, at: at(-2, 15, 0)) {
            edits.append(Edit(target: bottle, by: Self.sam, name: "Sam", at: at(-2, 15, 40), before: [.bottleAmount: .double(60)]))
        }
        if let diaper = try entry(.diaper, at: at(-1, 19, 15)) {
            edits.append(Edit(target: diaper, by: you, name: "Alex", at: at(-1, 19, 20), before: [.diaperContents: .string(DiaperContents.wet.rawValue)]))
        }
        edits.append(Edit(
            target: .defaultDose(medicationID: MedicationID(rawValue: Self.vitaminD), babyID: robin),
            by: Self.grandma, name: "Grandma", at: at(-1, 9, 5), before: [.amount: .double(0.5)]
        ))
        edits.append(Edit(
            target: .medication(MedicationID(rawValue: Self.probiotic)),
            by: Self.sam, name: "Sam", at: at(-3, 19, 35), before: [.name: .string("Probiotic drops")]
        ))
        return edits
    }

    func sampleGoals() -> [FamilyArchive.Goal] {
        let start = CalendarDay(day(-2), in: calendar)
        let active = FamilyArchive.Goal(
            id: "sample-goal-diaper-total", babyID: Self.robin, name: "Diaper total",
            subject: .diaper(.any), metric: .totalCount,
            schedule: .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: start, comparison: .atLeast(6))]),
            preset: nil, createdAt: at(-2, 9, 0), archivedAt: nil
        )
        var archived = active
        archived.id = "sample-goal-archived-check"
        archived.name = "Archived check"
        archived.archivedAt = at(-1, 10, 0)
        return [active, archived]
    }

    mutating func add(_ payload: EntryPayload, for babyID: String = SampleWeek.robin, by member: String? = nil, notes: String = "", deletedAt: Date? = nil) {
        let loggedAt = payload.endedAt ?? payload.startedAt ?? now
        guard loggedAt <= now else { return }
        let logger = member ?? you
        entries.append(FamilyArchive.Entry(
            id: "sample-entry-\(entries.count + 1)",
            babyID: babyID,
            payload: payload,
            notes: notes,
            loggedBy: logger,
            lastEditedBy: logger,
            isImported: false,
            createdAt: loggedAt,
            deletedAt: deletedAt
        ))
    }

    mutating func logWeek() {
        logGrowthHistory()
        for day in -6...0 { log(day) }
    }

    mutating func logEditAndRestore() {
        add(.diaper(DiaperChange(at: clock(-1, 8, 46), contents: .dirty)), notes: "Logged twice", deletedAt: clock(-1, 8, 50))
        add(.diaper(DiaperChange(at: clock(-1, 14, 50), contents: .both)), by: Self.sam)
        add(.bottle(BottleFeed(at: clock(-1, 15, 0), amount: Volume(milliliters: 90), contents: .formula)), by: Self.sam)
        add(.bottle(BottleFeed(at: clock(-1, 18, 30), amount: Volume(milliliters: 120), contents: .breastMilk)), by: Self.sam)
        add(.diaper(DiaperChange(at: clock(0, 6, 0), contents: .wet)), by: Self.sam)
        add(.diaper(DiaperChange(at: clock(0, 8, 45), contents: .dirty)))
    }

    private mutating func logGrowthHistory() {
        for (day, weight, height, head) in [(-91, 3.3, 49.5, 34.2), (-61, 4.3, 53.7, 36.6), (-30, 5.2, 57.0, 38.3), (-3, 5.85, 59.6, 39.4)] {
            let checkup = at(day, 10, 30)
            add(.measurement(BabyMeasurement(at: checkup, kind: .weight, value: weight)), by: Self.sam)
            add(.measurement(BabyMeasurement(at: checkup, kind: .height, value: height)), by: Self.sam)
            add(.measurement(BabyMeasurement(at: checkup, kind: .headCircumference, value: head)), by: Self.sam)
        }
    }

    private mutating func log(_ day: Int) {
        let odd = day % 2 != 0
        let firstSide = 10 + (day + 6) % 4
        let secondSide = 6 + (day + 6) % 3

        add(.diaper(DiaperChange(at: at(day, 2, 35), contents: .wet)))
        add(.breastfeed(Breastfeed(.moment(at: at(day, 2, 40), sides: [odd ? .right : .left]))))
        add(.sleep(Sleep(start: at(day, 2, 55), end: at(day, 5, 50), location: .crib)))
        add(.diaper(DiaperChange(at: at(day, 6, 0), contents: .wet)), by: Self.sam)
        feed(day, 6, 10, startingOn: odd ? .left : .right, firstSide, secondSide)
        pump(day, odd)
        add(.diaper(DiaperChange(at: at(day, 8, 45), contents: .dirty)), notes: day == -4 ? "Blowout, changed outfit too" : "")
        if day == -1 {
            add(.diaper(DiaperChange(at: at(day, 8, 46), contents: .dirty)), notes: "Logged twice", deletedAt: at(day, 8, 50))
        }
        add(.dose(Dose(medicationID: MedicationID(rawValue: Self.vitaminD), at: at(day, 9, 0), amount: 1)))
        feed(day, 9, 20, startingOn: odd ? .right : .left, firstSide, secondSide)
        add(.sleep(Sleep(start: at(day, 10, 0), end: at(day, 11, 20), location: .crib)))
        add(.diaper(DiaperChange(at: at(day, 11, 25), contents: .wet)))
        tummyTime(day, 11, 40, minutes: 12, notes: day == -2 ? "Rolled onto her side" : "")
        feed(day, 12, 0, startingOn: odd ? .left : .right, firstSide + 2, secondSide)
        add(.sleep(Sleep(start: at(day, 13, 30), end: at(day, 14, 45), location: .contact)))
        note(day, 14, 15)
        add(.diaper(DiaperChange(at: at(day, 14, 50), contents: .both)), by: Self.sam)
        add(.bottle(BottleFeed(at: at(day, 15, 0), amount: Volume(milliliters: 90), contents: .formula)), by: Self.sam)
        feed(day, 16, 0, startingOn: odd ? .right : .left, firstSide, secondSide - 2)
        add(.sleep(Sleep(start: at(day, 16, 30), end: at(day, 17, 15), location: .stroller)), by: Self.sam)
        add(.diaper(DiaperChange(at: at(day, 17, 25), contents: .wet)), by: Self.sam)
        tummyTime(day, 17, 40, minutes: 10)
        add(.bottle(BottleFeed(at: at(day, 18, 30), amount: Volume(milliliters: 120), contents: .breastMilk)), by: Self.sam)
        add(.diaper(DiaperChange(at: at(day, 19, 15), contents: .dirty)))
        add(.dose(Dose(medicationID: MedicationID(rawValue: Self.probiotic), at: at(day, 19, 30), amount: 5)))
        feed(day, 19, 40, startingOn: odd ? .left : .right, firstSide + 3, secondSide + 2, notes: day == -2 ? "Fussy on the right" : "")
        add(.sleep(Sleep(start: at(day, 20, 15), end: at(day + 1, 2, 30), location: .crib)))
        add(.pumping(PumpingSession(.moment(at: at(day, 22, 30), sides: [.both]), amounts: [.both: Volume(milliliters: 90)])))
    }

    private mutating func feed(_ day: Int, _ hour: Int, _ minute: Int, startingOn first: Breast, _ firstMinutes: Int, _ secondMinutes: Int, notes: String = "") {
        let start = at(day, hour, minute)
        let switched = start.addingTimeInterval(Double(firstMinutes * 60))
        let end = switched.addingTimeInterval(Double(secondMinutes * 60))
        add(.breastfeed(Breastfeed(
            sides: [Side(breast: first, start: start, end: switched), Side(breast: first.other, start: switched, end: end)],
            endedAt: end
        )), notes: notes)
    }

    private mutating func pump(_ day: Int, _ odd: Bool) {
        let start = at(day, 7, 30)
        if odd {
            let switched = start.addingTimeInterval(12 * 60)
            let end = switched.addingTimeInterval(10 * 60)
            add(.pumping(PumpingSession(
                sides: [Side(breast: .left, start: start, end: switched), Side(breast: .right, start: switched, end: end)],
                amounts: [.left: Volume(milliliters: 70), .right: Volume(milliliters: 60)],
                endedAt: end
            )))
        } else {
            let end = start.addingTimeInterval(15 * 60)
            add(.pumping(PumpingSession(sides: [Side(breast: .both, start: start, end: end)], amounts: [.both: Volume(milliliters: 140)], endedAt: end)))
        }
    }

    private mutating func note(_ day: Int, _ hour: Int, _ minute: Int) {
        let notes = [
            "Grabbed her toes for the first time",
            "Slept through the vacuum cleaner",
            "Lots of cooing at the ceiling fan",
            "First big social smile during playtime",
            "Pediatrician said her growth curve looks great",
            "Grandma visited, Robin loved the singing",
            "Found her hands and won't stop chewing them",
        ]
        let index = (day % 7 + 7) % 7
        add(.note(Note(at: at(day, hour, minute))), by: index.isMultiple(of: 2) ? you : Self.sam, notes: notes[index])
    }

    private mutating func tummyTime(_ day: Int, _ hour: Int, _ minute: Int, minutes: Int, notes: String = "") {
        let start = at(day, hour, minute)
        add(.custom(CustomEntry(
            categoryID: CustomCategoryID(rawValue: Self.tummyTime),
            timing: .timed(start: start, end: start.addingTimeInterval(Double(minutes * 60)))
        )), by: Self.sam, notes: notes)
    }
}

extension SampleWeek {
    mutating func logInsights() {
        logGrowthHistory()
        for day in -20...0 { logInsightsDay(day) }
        add(.note(Note(at: clock(-8, 11, 0))), notes: "Weighed at the pharmacy on the way home")
        add(.note(Note(at: clock(-4, 10, 0))), by: Self.sam, notes: "2-month shots at pediatrician")
        for day in -1...0 {
            add(.diaper(DiaperChange(at: clock(day, 8, 0), contents: .wet)), for: Self.wren, by: Self.sam)
            add(.bottle(BottleFeed(at: clock(day, 9, 0), amount: Volume(milliliters: 60), contents: .formula)), for: Self.wren, by: Self.sam)
            add(.sleep(Sleep(start: clock(day, 10, 0), end: clock(day, 11, 0), location: .contact)), for: Self.wren)
            add(.diaper(DiaperChange(at: clock(day, 14, 0), contents: .dirty)), for: Self.wren)
        }
        add(.note(Note(at: clock(-1, 16, 0))), for: Self.wren, notes: "Napped in the car seat on the way home")
    }

    /// No drift, unlike the week seed, so every routine time repeats exactly once in any 24 hours.
    private func clock(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(byAdding: .minute, value: hour * 60 + minute, to: self.day(day))!
    }

    private mutating func logInsightsDay(_ day: Int) {
        let shifted = day >= -4
        let logger = day.isMultiple(of: 2) ? you : Self.sam

        let (night, woke) = (clock(day - 1, 20, 0), clock(day, 2, 30))
        if day > -20, night <= now { add(.sleep(Sleep(start: night, end: woke <= now ? woke : nil, location: .crib))) }
        add(.sleep(Sleep(start: clock(day, 3, 0), end: clock(day, 6, 30), location: .crib)))
        let naps: [(start: (Int, Int), end: (Int, Int), location: SleepLocation)] = [
            ((8, 30), (9, 45), .crib), ((11, 30), (12, 45), .crib), ((14, 0), (14, 45), .contact), ((16, 30), (17, 15), .contact),
        ]
        for nap in naps {
            add(.sleep(Sleep(start: clock(day, nap.start.0, nap.start.1), end: clock(day, nap.end.0, nap.end.1), location: nap.location)), by: logger)
        }
        if day == 0, clock(0, 20, 0) <= now { add(.sleep(Sleep(start: clock(0, 20, 0), location: .crib))) }

        let breastfeeds: [(Int, Int)] = shifted
            ? [(2, 40), (7, 0), (13, 0), (17, 45)]
            : [(2, 40), (7, 0), (10, 0), (13, 0), (15, 30), (17, 45)]
        for (index, time) in breastfeeds.enumerated() {
            insightsFeed(at: clock(day, time.0, time.1), day: day, index: index)
        }
        add(.bottle(BottleFeed(at: clock(day, 11, 0), amount: Volume(milliliters: 90), contents: .breastMilk)), by: logger)
        add(.bottle(BottleFeed(at: clock(day, 19, 30), amount: Volume(milliliters: 120), contents: .formula)), by: Self.sam)

        let wet: [(Int, Int)] = shifted
            ? [(2, 50), (7, 10), (11, 10), (15, 40), (19, 40)]
            : [(2, 50), (7, 10), (9, 40), (11, 10), (13, 40), (15, 40), (19, 40)]
        for (slot, time) in wet.enumerated() {
            add(.diaper(DiaperChange(at: clock(day, time.0, time.1), contents: .wet)), by: slot.isMultiple(of: 2) ? you : Self.sam)
        }
        for time in [(9, 45), (18, 0)] {
            add(.diaper(DiaperChange(at: clock(day, time.0, time.1), contents: .dirty)), by: Self.sam)
        }

        add(.dose(Dose(medicationID: MedicationID(rawValue: Self.vitaminD), at: clock(day, 9, 0), amount: 1)))
        add(.dose(Dose(medicationID: MedicationID(rawValue: Self.probiotic), at: clock(day, 19, 0), amount: 5)), by: Self.sam)
        let tummy = clock(day, 15, 0)
        add(.custom(CustomEntry(
            categoryID: CustomCategoryID(rawValue: Self.tummyTime),
            timing: .timed(start: tummy, end: tummy.addingTimeInterval(10 * 60))
        )), by: Self.sam)
        add(.pumping(PumpingSession(.moment(at: clock(day, 22, 0), sides: [.both]), amounts: [.both: Volume(milliliters: 100)])))
    }

    /// Every Breastfeed runs 8 minutes then 7, starting on alternating sides, so neither side's share or a feed's length shifts.
    private mutating func insightsFeed(at start: Date, day: Int, index: Int) {
        let first: Breast = (day + index).isMultiple(of: 2) ? .left : .right
        let switched = start.addingTimeInterval(8 * 60)
        let end = switched.addingTimeInterval(7 * 60)
        add(.breastfeed(Breastfeed(
            sides: [Side(breast: first, start: start, end: switched), Side(breast: first.other, start: switched, end: end)],
            endedAt: end
        )), by: index.isMultiple(of: 2) ? you : Self.sam)
    }
}
