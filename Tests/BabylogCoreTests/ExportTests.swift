import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Export and restore")
struct ExportTests {
    private func busyFamily() throws -> (phone: Phone, robin: Baby, wren: Baby) {
        let phone = try Phone(now: utc(2026, 3, 10, 9))
        let log = phone.log
        try log.saveMember(Member(id: dad, familyID: phone.family.id, displayName: "Dad"))
        try log.updateFamily(phone.family.id) {
            $0.name = "The Robins"
            $0.settings.timerLimits.side = .seconds(30 * 60)
            $0.settings.timerLimits.sleep = nil
            $0.settings.bottleContentsDefault = .formula
            $0.settings.diaperContentsDefault = .dirty
            $0.settings.overnight = OvernightWindow(start: ClockTime(hour: 20, minute: 30), end: ClockTime(hour: 6))
        }
        let robin = try log.addBaby(to: phone.family.id, name: "Robin", birthDate: utc(2026, 1, 5), sex: .female, dueDate: utc(2026, 2, 1),
                                    birthTime: ClockTime(hour: 7, minute: 25))
        let wren = try log.addBaby(to: phone.family.id, name: "Wren", birthDate: utc(2026, 1, 6), sex: .male, avatar: .emoji("🦉"))
        try log.addBaby(to: phone.family.id, name: "Kit", birthDate: utc(2026, 1, 7), sex: .male, avatar: .photo(Data([0xFF, 0xD8, 0xFF, 0xE0])))
        try log.addBaby(to: phone.family.id, name: "Juno", birthDate: utc(2026, 1, 8), sex: .female, avatar: .emoji("🦊", color: .sky))
        let temperature = try log.createCustomCategory(
            in: phone.family.id, name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C",
            iconSymbol: "thermometer.medium", colorName: "orange"
        )
        let bath = try log.createCustomCategory(in: phone.family.id, name: "Bath", mode: .timed, timerLimit: .seconds(1200))
        let gone = try log.createCustomCategory(in: phone.family.id, name: "Walk", mode: .moment)

        try log.logDiaperChange(for: robin.id, contents: .both, at: utc(2026, 3, 9, 6), notes: "big one, \"really\"")
        try log.log(.breastfeed(Breastfeed(
            sides: [Side(breast: .left, start: utc(2026, 3, 9, 7), end: utc(2026, 3, 9, 7, 10)), Side(breast: .right, start: utc(2026, 3, 9, 7, 10), end: utc(2026, 3, 9, 7, 18))],
            endedAt: utc(2026, 3, 9, 7, 18)
        )), for: robin.id)
        try log.log(.bottle(BottleFeed(at: utc(2026, 3, 9, 8), amount: Volume(milliliters: 90), contents: .mixed)), for: wren.id)
        try log.log(.pumping(PumpingSession(
            sides: [Side(breast: .left, start: utc(2026, 3, 9, 9), end: utc(2026, 3, 9, 9, 20)), Side(breast: .both, start: utc(2026, 3, 9, 9, 20), end: utc(2026, 3, 9, 9, 35))],
            amounts: [.left: Volume(milliliters: 60), .right: Volume(milliliters: 25)],
            endedAt: utc(2026, 3, 9, 9, 35)
        )), for: robin.id)
        try log.log(.breastfeed(Breastfeed(.moment(at: utc(2026, 3, 9, 9, 40), sides: [.right, .left]))), for: robin.id)
        try log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, 9, 9, 50), sides: [.both]), amounts: [.both: Volume(milliliters: 30)])), for: wren.id)
        try log.log(.sleep(Sleep(start: utc(2026, 3, 9, 10), end: utc(2026, 3, 9, 11, 30), location: .crib)), for: robin.id)
        try log.log(.sleep(Sleep(start: utc(2026, 3, 10, 8))), for: wren.id)
        try log.log(.measurement(BabyMeasurement(at: utc(2026, 3, 9, 12), kind: .weight, value: 4.2)), for: robin.id)
        try log.log(.measurement(BabyMeasurement(at: utc(2026, 3, 9, 12, 1), kind: .headCircumference, value: 38.5)), for: robin.id)
        try log.logCustomMoment(temperature.id, for: robin.id, value: 37.4, at: utc(2026, 3, 9, 13))
        try log.log(.custom(CustomEntry(categoryID: bath.id, timing: .timed(start: utc(2026, 3, 9, 18), end: utc(2026, 3, 9, 18, 15)))), for: wren.id)
        try log.logCustomMoment(gone.id, for: wren.id, at: utc(2026, 3, 9, 14))
        try log.logCustomMoment(bath.id, for: robin.id, at: utc(2026, 3, 9, 19))
        try log.deleteCustomCategory(gone.id)
        let tylenol = try log.createMedication(in: phone.family.id, name: "Tylenol", unit: .milliliters, symbol: "cross.vial")
        let amoxicillin = try log.createMedication(in: phone.family.id, name: "Amoxicillin", unit: .other("capsules"))
        try log.createMedication(in: phone.family.id, name: "Saline", unit: .sprays)
        try log.setDefaultDose(2.5, of: tylenol.id, for: robin.id)
        try log.setDefaultDose(3.75, of: tylenol.id, for: wren.id)
        try log.logDose(tylenol.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 9, 20), notes: "fever")
        try log.logDose(amoxicillin.id, for: wren.id, at: utc(2026, 3, 9, 21))
        try log.archiveMedication(amoxicillin.id)
        log.currentMemberID = dad
        let mistake = try log.logDiaperChange(for: wren.id, contents: .wet, at: utc(2026, 3, 9, 15))
        try log.deleteEntry(mistake.id)
        log.currentMemberID = mum
        try log.log(.diaper(DiaperChange(at: utc(2026, 3, 9, 16), contents: .dirty)), for: robin.id, isImported: true)
        try addGoals(to: log, family: phone.family.id, robin: robin.id, wren: wren.id, temperature: temperature.id)
        return (phone, robin, wren)
    }

    /// A paired preset, a steady Goal with two targets, a Custom category's Goal, and an Archived one.
    private func addGoals(to log: BabyLog, family: FamilyID, robin: BabyID, wren: BabyID, temperature: CustomCategoryID) throws {
        try log.addGoals(GoalPresets.newbornDiaperChart(familyID: family, babyID: robin, now: log.now))
        let wets = try log.addGoal(Goal(
            familyID: family, babyID: wren, name: "Wren's wets", subject: .diaper(.wet), metric: .totalCount,
            schedule: .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 1), comparison: .atLeast(6))]),
            createdAt: log.now
        ))
        try log.updateGoalTarget(wets.id, comparison: .range(min: 6, max: 9), updatePastDays: false, calendar: .utc)
        try log.addGoal(Goal(
            familyID: family, babyID: robin, subject: .custom(temperature), metric: .averageCustomNumberPerEntry,
            schedule: .steady(window: .rollingDays(.seven), revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 1), comparison: .atMost(37.5))]),
            createdAt: log.now
        ))
        let stretch = try log.addGoal(GoalPresets.overnightSleepStretch(familyID: family, babyID: wren, now: log.now, calendar: .utc))
        try log.archiveGoal(stretch.id)
    }

    @Test("Restoring an Export into an empty Family gives back an equivalent Family")
    func roundTrip() throws {
        let (original, _, _) = try busyFamily()
        let exported = try original.log.archive(of: original.family.id)

        let newPhone = try Phone(now: utc(2026, 3, 11, 9))
        let summary = try newPhone.log.restore(try FamilyArchive.decode(try exported.encoded()), into: newPhone.family.id)
        let restored = try newPhone.log.archive(of: newPhone.family.id)

        #expect(summary.babies == 4 && summary.customCategories == 3 && summary.medications == 3 && summary.entries == 18 && summary.goals == 5)
        #expect(restored.withoutIDs == exported.withoutIDs)
        #expect(restored.family.name == "The Robins")
        #expect(try newPhone.log.family(newPhone.family.id)?.settings.timerLimits.sleep == nil)
        #expect(try newPhone.log.trash(in: newPhone.family.id).count == 1)
    }

    @Test("Restoring brings back each Baby's photo or emoji with its color, and a Baby with neither keeps their initials")
    func restoresAvatars() throws {
        let (original, robin, wren) = try busyFamily()
        let exported = try original.log.archive(of: original.family.id)
        let newPhone = try Phone(now: utc(2026, 3, 11, 9))

        try newPhone.log.restore(try FamilyArchive.decode(try exported.encoded()), into: newPhone.family.id)

        #expect(exported.version == 9)
        #expect(exported.babies.map(\.emoji) == [nil, "🦉", nil, "🦊"])
        #expect(exported.babies.map(\.emojiColor) == [nil, nil, nil, .sky])
        #expect(exported.babies.map(\.photo) == [nil, nil, "/9j/4A==", nil])
        let restored = try newPhone.log.babies(in: newPhone.family.id)
        #expect(restored.map(\.name) == [robin.name, wren.name, "Kit", "Juno"])
        #expect(restored.map(\.avatar) == [nil, .emoji("🦉"), .photo(Data([0xFF, 0xD8, 0xFF, 0xE0])), .emoji("🦊", color: .sky)])
    }

    @Test("A version 5 file, from before avatars, restores its Babies with initials")
    func restoresVersionFiveBabies() throws {
        let json = """
        {
          "format": "babylog.family", "version": 5, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {}}},
          "members": [], "customCategories": [], "medications": [], "entries": [],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male", "dueDate": null}]
        }
        """
        let phone = try Phone()

        try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)

        let baby = try #require(try phone.log.babies(in: phone.family.id).first)
        #expect(baby.name == "Kit")
        #expect(baby.avatar == nil)
    }

    @Test("A version 6 file, from before emoji colors, restores its emoji with the color the Baby's ID gives them")
    func restoresVersionSixEmoji() throws {
        let json = """
        {
          "format": "babylog.family", "version": 6, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {}}},
          "members": [], "customCategories": [], "medications": [], "entries": [],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male", "emoji": "🦉"}]
        }
        """
        let phone = try Phone()

        try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)

        #expect(try phone.log.babies(in: phone.family.id).map(\.avatar) == [.emoji("🦉")])
    }

    @Test("A Baby with both a photo and an emoji, a photo that isn't base64, or an emoji color without an emoji is refused", arguments: [
        #""photo": "/9j/4A==", "emoji": "🦉""#, #""photo": "not base64!""#,
        #""emojiColor": "sky""#, #""photo": "/9j/4A==", "emojiColor": "sky""#,
    ])
    func refusesInvalidAvatar(avatar: String) throws {
        let json = """
        {
          "format": "babylog.family", "version": 6, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {}}},
          "members": [], "customCategories": [], "entries": [],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male", \(avatar)}]
        }
        """
        let phone = try Phone()

        #expect(throws: FamilyArchiveError.invalidAvatar("b")) {
            try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)
        }
    }

    @Test("Restoring brings back every Medication, Archived ones too, with its icon, each Baby's Default doses, and the Doses")
    func restoresMedications() throws {
        let (original, _, _) = try busyFamily()
        let exported = try original.log.archive(of: original.family.id)
        let newPhone = try Phone()

        try newPhone.log.restore(try FamilyArchive.decode(try exported.encoded()), into: newPhone.family.id)

        let family = newPhone.family.id
        #expect(try newPhone.log.medications(in: family).map(\.name) == ["Saline", "Tylenol"])
        let medications = try newPhone.log.medications(in: family, includeArchived: true)
        let amoxicillin = try #require(medications.first { $0.name == "Amoxicillin" })
        let tylenol = try #require(medications.first { $0.name == "Tylenol" })
        #expect(amoxicillin.isArchived && amoxicillin.unit == .other("capsules"))
        #expect(tylenol.unit == .milliliters)
        #expect(tylenol.symbol == "cross.vial")
        #expect(amoxicillin.symbol == nil)
        let babies = try newPhone.log.babies(in: family)
        let robin = try #require(babies.first { $0.name == "Robin" })
        let wren = try #require(babies.first { $0.name == "Wren" })
        #expect(try newPhone.log.defaultDose(of: tylenol.id, for: robin.id) == 2.5)
        #expect(try newPhone.log.defaultDose(of: tylenol.id, for: wren.id) == 3.75)
        #expect(try newPhone.log.defaultDose(of: amoxicillin.id, for: wren.id) == nil)
        let fever = try #require(try newPhone.log.lastDose(of: tylenol.id, for: robin.id))
        #expect(fever.payload == .dose(Dose(medicationID: tylenol.id, at: utc(2026, 3, 9, 20), amount: 2.5)))
        #expect(fever.notes == "fever")
        #expect(try newPhone.log.lastDose(of: amoxicillin.id, for: wren.id)?.payload == .dose(Dose(medicationID: amoxicillin.id, at: utc(2026, 3, 9, 21))))
    }

    @Test("Restoring brings back the Family's Overnight, each Baby's Birth time, and every Goal, Archived ones too")
    func restoresGoals() throws {
        let (original, robin, wren) = try busyFamily()
        let exported = try original.log.archive(of: original.family.id)
        let newPhone = try Phone(now: utc(2026, 3, 11, 9))

        try newPhone.log.restore(try FamilyArchive.decode(try exported.encoded()), into: newPhone.family.id)

        let family = newPhone.family.id
        #expect(try newPhone.log.family(family)?.settings.overnight == OvernightWindow(start: ClockTime(hour: 20, minute: 30), end: ClockTime(hour: 6)))
        let babies = try newPhone.log.babies(in: family)
        #expect(babies.map(\.birthTime) == [ClockTime(hour: 7, minute: 25), nil, nil, nil])
        let newRobin = try #require(babies.first { $0.name == robin.name })
        let newWren = try #require(babies.first { $0.name == wren.name })
        let temperature = try #require(try newPhone.log.customCategories(in: family).first { $0.name == "Temperature" })
        #expect(try newPhone.log.goals(for: newRobin.id).count == 3)
        #expect(try newPhone.log.goals(for: newWren.id).map(\.name) == ["Wren's wets"])
        let wets = try #require(try newPhone.log.goals(for: newWren.id).first)
        #expect(wets.schedule == .steady(window: .calendarDay, revisions: [
            GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 1), comparison: .atLeast(6)),
            GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 10), comparison: .range(min: 6, max: 9)),
        ]))
        #expect(try newPhone.log.goals(for: newRobin.id).contains { $0.subject == .custom(temperature.id) })
        let archived = try newPhone.log.goals(in: family, includeArchived: true).filter(\.isArchived)
        #expect(archived.map(\.babyID) == [newWren.id])
        #expect(archived.map(\.preset?.kind) == [.overnightSleepStretch])
        #expect(archived.map(\.archivedAt) == [utc(2026, 3, 10, 9)])
    }

    @Test("A version 7 file, from before Goals, restores with the default Overnight, no Birth times, and no Goals")
    func restoresVersionSeven() throws {
        let json = """
        {
          "format": "babylog.family", "version": 7, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {}, "bottleContentsDefault": "formula"}},
          "members": [], "customCategories": [], "medications": [], "entries": [],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male", "emoji": "🦉", "emojiColor": "sky"}]
        }
        """
        let phone = try Phone()
        try phone.log.updateFamily(phone.family.id) { $0.settings.overnight = OvernightWindow(start: ClockTime(hour: 21), end: ClockTime(hour: 5)) }

        let summary = try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)

        #expect(summary.goals == 0)
        #expect(try phone.log.family(phone.family.id)?.settings.overnight == .default)
        #expect(try phone.log.family(phone.family.id)?.settings.bottleContentsDefault == .formula)
        #expect(try phone.log.babies(in: phone.family.id).map(\.birthTime) == [nil])
        #expect(try phone.log.goals(in: phone.family.id, includeArchived: true).isEmpty)
    }

    @Test("A hand-written version 8 file with Goals restores them as the Export format describes")
    func handWrittenGoals() throws {
        let json = """
        {
          "format": "babylog.family", "version": 8, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {}, "overnight": {"start": 1140, "end": 420}}},
          "members": [], "medications": [], "entries": [],
          "customCategories": [{"id": "c", "name": "Bath", "mode": "timed", "tracksNumber": false}],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-03-08T00:00:00Z", "sex": "male", "birthTime": 445}],
          "goals": [
            {"id": "g1", "babyID": "b", "subject": {"diaper": {"_0": "wet"}}, "metric": "totalCount",
             "schedule": {"ageStepped": {"steps": [{"dayNumber": 1, "comparison": {"atLeast": {"_0": 1}}}], "endsAfterLastStep": false}},
             "preset": {"groupID": "p", "kind": "newbornDiaperChart"}, "createdAt": "2026-03-08T12:00:00Z"},
            {"id": "g2", "babyID": "b", "name": "Baths", "subject": {"custom": {"_0": "c"}}, "metric": "totalDuration",
             "schedule": {"steady": {"window": {"calendarDay": {}}, "revisions": [
               {"effectiveDay": {"year": 2026, "month": 3, "day": 9}, "comparison": {"range": {"min": 600, "max": 1200}}}]}},
             "createdAt": "2026-03-09T12:00:00Z", "archivedAt": "2026-03-10T08:00:00Z"},
            {"id": "g3", "babyID": "b", "subject": {"bottle": {"_0": "any"}}, "metric": "totalVolume",
             "schedule": {"ageStepped": {"steps": [], "endsAfterLastStep": true}}, "createdAt": "2026-03-09T13:00:00Z"}
          ]
        }
        """
        let phone = try Phone()

        let summary = try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)
        #expect(summary.goals == 2)

        let family = phone.family.id
        let kit = try #require(try phone.log.babies(in: family).first)
        let bath = try #require(try phone.log.customCategories(in: family).first)
        #expect(bath.iconSymbol == nil)
        #expect(bath.colorName == nil)
        #expect(try phone.log.family(family)?.settings.overnight == .default)
        #expect(kit.birthTime == ClockTime(hour: 7, minute: 25))
        let goals = try phone.log.goals(for: kit.id, includeArchived: true)
        #expect(goals.map(\.subject) == [.diaper(.wet), .custom(bath.id)])
        #expect(goals.map(\.metric) == [.totalCount, .totalDuration])
        #expect(goals.map(\.schedule) == [
            .ageStepped(steps: [GoalAgeStep(dayNumber: 1, comparison: .atLeast(1))], endsAfterLastStep: false),
            .steady(window: .calendarDay, revisions: [
                GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 9), comparison: .range(min: 600, max: 1200)),
            ]),
        ])
        #expect(goals.map(\.preset?.kind) == [.newbornDiaperChart, nil])
        #expect(goals.map(\.name) == [nil, "Baths"])
        #expect(goals.map(\.archivedAt) == [nil, utc(2026, 3, 10, 8)])
    }

    @Test("A hand-written version 9 file with a custom schedule restores it as the Export format describes")
    func handWrittenCustomSchedule() throws {
        let json = """
        {
          "format": "babylog.family", "version": 9, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {}}},
          "members": [], "customCategories": [], "entries": [],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
          "goals": [
            {"id": "g", "babyID": "b", "subject": {"bottle": {"_0": "breastMilk"}}, "metric": "totalVolume",
             "schedule": {"custom": {"start": {"year": 2026, "month": 3, "day": 12}, "targets": [{"atMost": {"_0": 600}}, {"atMost": {"_0": 500}}]}},
             "createdAt": "2026-03-09T12:00:00Z"}
          ]
        }
        """
        let empty = json.replacingOccurrences(of: #"{"atMost": {"_0": 600}}, {"atMost": {"_0": 500}}"#, with: "")
        #expect(throws: FamilyArchiveError.notABabylogExport) { try FamilyArchive.decode(Data(empty.utf8)) }
        let phone = try Phone()

        try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)

        #expect(try phone.log.goals(in: phone.family.id).map(\.schedule) == [
            .custom(start: CalendarDay(year: 2026, month: 3, day: 12), targets: [.atMost(600), .atMost(500)]),
        ])
    }

    @Test("A Goal for a Custom category the file doesn't list is refused")
    func refusesGoalForUnknownCategory() throws {
        let json = """
        {"format": "babylog.family", "version": 8, "exportedAt": "2026-03-10T09:00:00Z",
         "family": {"id": "f", "name": "x", "settings": {"timerLimits": {}}}, "members": [], "customCategories": [], "entries": [],
         "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
         "goals": [{"id": "g", "babyID": "b", "subject": {"custom": {"_0": "gone"}}, "metric": "totalCount",
                    "schedule": {"steady": {"window": {"calendarDay": {}}, "revisions": [
                      {"effectiveDay": {"year": 2026, "month": 3, "day": 9}, "comparison": {"atLeast": {"_0": 1}}}]}},
                    "createdAt": "2026-03-09T12:00:00Z"}]}
        """
        let phone = try Phone()

        #expect(throws: FamilyArchiveError.unknownCustomCategory("gone")) {
            try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)
        }
        #expect(try phone.log.babies(in: phone.family.id).isEmpty)
    }

    @Test("A file from before Medications restores with none")
    func restoresWithoutMedications() throws {
        let json = """
        {"format": "babylog.family", "version": 3, "exportedAt": "2026-03-10T09:00:00Z",
         "family": {"id": "f", "name": "x", "settings": {"timerLimits": {}}}, "members": [], "customCategories": [],
         "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
         "entries": [{"id": "e", "babyID": "b", "kind": "diaper", "loggedBy": "m", "createdAt": "2026-03-09T11:00:00Z",
                      "details": {"at": "2026-03-09T11:00:00Z", "contents": "wet"}}]}
        """
        let phone = try Phone()

        let summary = try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)

        #expect(summary.medications == 0 && summary.entries == 1)
        #expect(try phone.log.medications(in: phone.family.id, includeArchived: true).isEmpty)
    }

    @Test("A Dose of a Medication the file doesn't list is refused")
    func refusesUnknownMedication() throws {
        let json = """
        {"format": "babylog.family", "version": 4, "exportedAt": "2026-03-10T09:00:00Z",
         "family": {"id": "f", "name": "x", "settings": {"timerLimits": {}}}, "members": [], "customCategories": [], "medications": [],
         "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
         "entries": [{"id": "e", "babyID": "b", "kind": "dose", "loggedBy": "m", "createdAt": "2026-03-09T11:00:00Z",
                      "details": {"medicationID": "gone", "at": "2026-03-09T11:00:00Z", "amount": 5}}]}
        """
        let phone = try Phone()

        #expect(throws: FamilyArchiveError.unknownMedication("gone")) {
            try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)
        }
        #expect(try phone.log.babies(in: phone.family.id).isEmpty)
    }

    @Test("Restoring into a Family that isn't the original gives every Baby, Custom category, Medication, and Entry a new ID")
    func restoreMintsIDs() throws {
        let (original, _, _) = try busyFamily()
        let exported = try original.log.archive(of: original.family.id)
        let newPhone = try Phone()

        try newPhone.log.restore(exported, into: newPhone.family.id)
        let restored = try newPhone.log.archive(of: newPhone.family.id)

        #expect(Set(restored.babies.map(\.id)).isDisjoint(with: exported.babies.map(\.id)))
        #expect(Set(restored.customCategories.map(\.id)).isDisjoint(with: exported.customCategories.map(\.id)))
        #expect(Set(restored.medications.map(\.id)).isDisjoint(with: exported.medications.map(\.id)))
        #expect(Set(restored.entries.map(\.id)).isDisjoint(with: exported.entries.map(\.id)))
        #expect(Set(restored.goals.map(\.id)).isDisjoint(with: exported.goals.map(\.id)))
        #expect(Set(restored.members.map(\.id)) == Set(exported.members.map(\.id)))
        let exportedGroups = Set(exported.goals.compactMap(\.preset?.groupID))
        let restoredPair = restored.goals.filter { $0.preset?.kind == .newbornDiaperChart }
        #expect(restoredPair.count == 2)
        #expect(Set(restoredPair.compactMap(\.preset?.groupID)).count == 1)
        #expect(Set(restored.goals.compactMap(\.preset?.groupID)).count == exportedGroups.count)
        #expect(Set(restored.goals.compactMap(\.preset?.groupID)).isDisjoint(with: exportedGroups))
    }

    @Test("Restoring into the Family that was exported keeps every ID")
    func restoreIntoOriginalKeepsIDs() throws {
        let (original, _, _) = try busyFamily()
        let exported = try original.log.archive(of: original.family.id)
        let fresh = BabyLog(container: try BabyLog.inMemoryContainer(), clock: original.clock, currentMemberID: mum)
        let family = try fresh.createFamily(named: "Home", memberDisplayName: "Mum")
        var sameFamily = exported
        sameFamily.family.id = family.id.rawValue

        try fresh.restore(sameFamily, into: family.id)

        let restored = try fresh.archive(of: family.id)
        #expect(restored.entries.map(\.id) == exported.entries.map(\.id))
        #expect(Set(restored.goals) == Set(exported.goals))
    }

    @Test("An Export is not restored into a Family that already has a Baby")
    func restoreNeedsEmptyFamily() throws {
        let (original, _, _) = try busyFamily()
        let exported = try original.log.archive(of: original.family.id)
        let other = try Phone()
        let existing = try other.addBaby("Finch")

        #expect(throws: FamilyArchiveError.familyNotEmpty) {
            try other.log.restore(exported, into: other.family.id)
        }
        #expect(try other.log.babies(in: other.family.id) == [existing])
    }

    @Test("An Export is not restored into a Family that already has a Medication")
    func restoreNeedsNoMedications() throws {
        let original = try Phone()
        _ = try original.addBaby("Robin")
        try original.log.createMedication(in: original.family.id, name: "Tylenol", unit: .milliliters)
        let exported = try original.log.archive(of: original.family.id)
        let other = try Phone()
        let existing = try other.log.createMedication(in: other.family.id, name: "Tylenol", unit: .milliliters)

        #expect(throws: FamilyArchiveError.familyNotEmpty) {
            try other.log.restore(exported, into: other.family.id)
        }
        #expect(try other.log.medications(in: other.family.id, includeArchived: true) == [existing])
        #expect(try other.log.babies(in: other.family.id).isEmpty)
    }

    @Test("A file from a newer babylog or from another app is refused")
    func refusesUnknownFiles() throws {
        let (original, _, _) = try busyFamily()
        var newer = try original.log.archive(of: original.family.id)
        newer.version = FamilyArchive.currentVersion + 1

        #expect(throws: FamilyArchiveError.newerVersion(FamilyArchive.currentVersion + 1)) {
            try FamilyArchive.decode(try newer.encoded())
        }
        #expect(throws: FamilyArchiveError.notABabylogExport) {
            try FamilyArchive.decode(Data(#"{"hello": "world"}"#.utf8))
        }
    }

    @Test("A hand-written file with dates without fractions and missing optional fields restores")
    func minimalDocument() throws {
        let json = """
        {
          "format": "babylog.family", "version": 1, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {"side": 2700, "pumping": null}}},
          "members": [{"id": "m", "displayName": "Sam"}],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
          "customCategories": [],
          "entries": [
            {"id": "e", "babyID": "b", "kind": "diaper", "details": {"at": "2026-03-09T06:00:00-05:00", "contents": "wet"},
             "loggedBy": "m", "createdAt": "2026-03-09T11:00:00Z"}
          ]
        }
        """
        let phone = try Phone()

        try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)

        let baby = try #require(try phone.log.babies(in: phone.family.id).first)
        let entry = try #require(try phone.log.entries(for: baby.id).first)
        #expect(entry.payload == .diaper(DiaperChange(at: utc(2026, 3, 9, 11), contents: .wet)))
        #expect(entry.loggedBy == MemberID(rawValue: "m"))
        #expect(entry.lastEditedBy == MemberID(rawValue: "m"))
        #expect(try phone.log.family(phone.family.id)?.settings.timerLimits == TimerLimits(side: .seconds(2700), pumping: nil, sleep: nil))
    }

    @Test("A version 1 file, from before a Pumping Side could be Both, restores its Pumping sessions")
    func restoresVersionOnePumping() throws {
        let json = """
        {
          "format": "babylog.family", "version": 1, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {}}},
          "members": [{"id": "m", "displayName": "Sam"}],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
          "customCategories": [],
          "entries": [
            {"id": "e", "babyID": "b", "kind": "pumping", "loggedBy": "m", "createdAt": "2026-03-09T09:20:00Z",
             "details": {"sides": [{"breast": "right", "start": "2026-03-09T09:00:00Z", "end": "2026-03-09T09:20:00Z"}],
                         "rightMilliliters": 40, "endedAt": "2026-03-09T09:20:00Z"}}
          ]
        }
        """
        let phone = try Phone()

        try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)

        let baby = try #require(try phone.log.babies(in: phone.family.id).first)
        let entry = try #require(try phone.log.entries(for: baby.id).first)
        #expect(entry.payload == .pumping(PumpingSession(
            sides: [Side(breast: .right, start: utc(2026, 3, 9, 9), end: utc(2026, 3, 9, 9, 20))],
            amounts: [.right: Volume(milliliters: 40)],
            endedAt: utc(2026, 3, 9, 9, 20)
        )))
    }

    @Test("A Moment's Sides are written without times next to its time, and read back as a Moment")
    func momentInFile() throws {
        let json = """
        {
          "format": "babylog.family", "version": 3, "exportedAt": "2026-03-10T09:00:00Z",
          "family": {"id": "f", "name": "Imported", "settings": {"timerLimits": {}}},
          "members": [{"id": "m", "displayName": "Sam"}],
          "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
          "customCategories": [],
          "entries": [
            {"id": "e", "babyID": "b", "kind": "breastfeed", "loggedBy": "m", "createdAt": "2026-03-09T20:31:00Z",
             "details": {"at": "2026-03-09T20:30:00Z", "sides": [{"breast": "left"}, {"breast": "right"}]}}
          ]
        }
        """
        let phone = try Phone()

        try phone.log.restore(try FamilyArchive.decode(Data(json.utf8)), into: phone.family.id)

        let baby = try #require(try phone.log.babies(in: phone.family.id).first)
        let entry = try #require(try phone.log.entries(for: baby.id).first)
        #expect(entry.payload == .breastfeed(Breastfeed(.moment(at: utc(2026, 3, 9, 20, 30), sides: [.left, .right]))))
        let written = try JSONSerialization.jsonObject(with: try phone.log.archive(of: phone.family.id).encoded()) as? [String: Any]
        let details = try #require((written?["entries"] as? [[String: Any]])?.first?["details"] as? [String: Any])
        #expect(details["sides"] as? [[String: String]] == [["breast": "left"], ["breast": "right"]])
        #expect(details["endedAt"] == nil)
        #expect(written?["version"] as? Int == FamilyArchive.currentVersion)
    }

    @Test("A timed Side with no start is refused rather than read as a Moment")
    func timedSideNeedsStart() throws {
        let json = """
        {"format": "babylog.family", "version": 3, "exportedAt": "2026-03-10T09:00:00Z",
         "family": {"id": "f", "name": "x", "settings": {"timerLimits": {}}}, "members": [], "customCategories": [],
         "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
         "entries": [{"id": "e", "babyID": "b", "kind": "pumping", "loggedBy": "m", "createdAt": "2026-03-09T11:00:00Z",
                      "details": {"sides": [{"breast": "both"}]}}]}
        """

        #expect(throws: DecodingError.self) { try FamilyArchive.decode(Data(json.utf8)) }
    }

    @Test("A Measurement in another unit is refused rather than misread")
    func refusesWrongUnit() throws {
        let json = """
        {"format": "babylog.family", "version": 1, "exportedAt": "2026-03-10T09:00:00Z",
         "family": {"id": "f", "name": "x", "settings": {"timerLimits": {}}}, "members": [], "customCategories": [],
         "babies": [{"id": "b", "name": "Kit", "birthDate": "2026-01-05T00:00:00Z", "sex": "male"}],
         "entries": [{"id": "e", "babyID": "b", "kind": "measurement", "loggedBy": "m", "createdAt": "2026-03-09T11:00:00Z",
                      "details": {"at": "2026-03-09T11:00:00Z", "kind": "weight", "value": 9.2, "unit": "lb"}}]}
        """

        #expect(throws: FamilyArchiveError.wrongUnit("lb")) { try FamilyArchive.decode(Data(json.utf8)) }
    }

    @Test("The Export has one CSV file per kind of Entry and per Custom category, plus the complete file")
    func exportFileNames() throws {
        let (phone, _, _) = try busyFamily()

        let files = try phone.log.exportFiles(of: phone.family.id, timeZone: TimeZone(identifier: "America/New_York")!)

        #expect(files.map(\.name) == [
            "Diaper changes.csv", "Breastfeeds.csv", "Bottle feeds.csv", "Pumping sessions.csv", "Sleep.csv",
            "Measurements.csv", "Doses.csv", "Notes.csv", "Bath.csv", "Temperature.csv", "Walk.csv", "babylog-family.json",
        ])
    }

    @Test("A CSV file shows local times next to ISO 8601 times and leaves out the Trash")
    func diaperCSV() throws {
        let (phone, _, _) = try busyFamily()

        let files = try phone.log.exportFiles(of: phone.family.id, timeZone: TimeZone(identifier: "America/New_York")!)

        let diapers = try #require(files.first { $0.name == "Diaper changes.csv" })
        #expect(String(decoding: diapers.data, as: UTF8.self) == lines(
            "Baby,Time,Time (ISO 8601),Contents,Notes,Logged by,Imported",
            #"Robin,2026-03-09 02:00:00,2026-03-09T02:00:00-04:00,Mixed,"big one, ""really""",Mum,No"#,
            "Robin,2026-03-09 12:00:00,2026-03-09T12:00:00-04:00,Dirty,,Mum,Yes"
        ))
    }

    @Test("Measurements and Custom categories put their units in the header")
    func unitsInHeaders() throws {
        let (phone, _, _) = try busyFamily()

        let files = try phone.log.exportFiles(of: phone.family.id, timeZone: TimeZone(identifier: "UTC")!)
        func text(_ name: String) throws -> String {
            String(decoding: try #require(files.first { $0.name == name }).data, as: UTF8.self)
        }

        #expect(try text("Measurements.csv") == lines(
            "Baby,Time,Time (ISO 8601),Weight (kg),Height (cm),Head circumference (cm),Notes,Logged by,Imported",
            "Robin,2026-03-09 12:00:00,2026-03-09T12:00:00Z,4.2,,,,Mum,No",
            "Robin,2026-03-09 12:01:00,2026-03-09T12:01:00Z,,,38.5,,Mum,No"
        ))
        #expect(try text("Temperature.csv").hasPrefix("Baby,Time,Time (ISO 8601),Value (°C),Notes,Logged by,Imported\r\nRobin,2026-03-09 13:00:00,2026-03-09T13:00:00Z,37.4,"))
        #expect(try text("Breastfeeds.csv").contains("Robin,2026-03-09 07:00:00,2026-03-09T07:00:00Z,2026-03-09 07:18:00,2026-03-09T07:18:00Z,18,10,8,Left,"))
        #expect(try text("Pumping sessions.csv") == lines(
            "Baby,Start,Start (ISO 8601),End,End (ISO 8601),Duration (min),Left (min),Right (min),Both (min),Left (ml),Right (ml),Both (ml),Total (ml),Notes,Logged by,Imported",
            "Robin,2026-03-09 09:00:00,2026-03-09T09:00:00Z,2026-03-09 09:35:00,2026-03-09T09:35:00Z,35,20,0,15,60,25,,85,,Mum,No",
            "Wren,2026-03-09 09:50:00,2026-03-09T09:50:00Z,,,,,,,,,30,30,,Mum,No"
        ))
        #expect(try text("Breastfeeds.csv").contains("Robin,2026-03-09 09:40:00,2026-03-09T09:40:00Z,,,,,,Right,"))
        #expect(try text("Bath.csv").contains("Robin,2026-03-09 19:00:00,2026-03-09T19:00:00Z,,,,"))
        #expect(try text("Doses.csv") == lines(
            "Baby,Time,Time (ISO 8601),Medication,Amount,Unit,Notes,Logged by,Imported",
            "Robin,2026-03-09 20:00:00,2026-03-09T20:00:00Z,Tylenol,2.5,ml,fever,Mum,No",
            "Wren,2026-03-09 21:00:00,2026-03-09T21:00:00Z,Amoxicillin,,capsules,,Mum,No"
        ))
        #expect(try text("Bath.csv").contains("Wren,2026-03-09 18:00:00,2026-03-09T18:00:00Z,2026-03-09 18:15:00,2026-03-09T18:15:00Z,15,"))
    }

    @Test("Exported Duration (min) for Breastfeeds and Pumping sessions leaves out breaks before a Continue and is blank while running")
    func continuedSessionDurationExcludesBreaks() throws {
        let phone = try Phone(now: utc(2026, 3, 10, 12))
        let robin = try phone.addBaby("Robin")
        let breastfeed = Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 9), end: utc(2026, 3, 10, 9, 10)),
            Side(breast: .right, start: utc(2026, 3, 10, 9, 30), end: utc(2026, 3, 10, 9, 40)),
        ], endedAt: utc(2026, 3, 10, 9, 40))
        let runningBreastfeed = Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 11, 30)),
        ])
        let pumping = PumpingSession(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 10), end: utc(2026, 3, 10, 10, 15)),
            Side(breast: .both, start: utc(2026, 3, 10, 10, 45), end: utc(2026, 3, 10, 11)),
        ], endedAt: utc(2026, 3, 10, 11))
        try phone.log.log(.breastfeed(breastfeed), for: robin.id)
        try phone.log.log(.breastfeed(runningBreastfeed), for: robin.id)
        try phone.log.log(.pumping(pumping), for: robin.id)

        let files = try phone.log.exportFiles(of: phone.family.id, timeZone: .gmt)
        func text(_ name: String) throws -> String {
            String(decoding: try #require(files.first { $0.name == name }).data, as: UTF8.self)
        }

        #expect(try text("Breastfeeds.csv") == lines(
            "Baby,Start,Start (ISO 8601),End,End (ISO 8601),Duration (min),Left (min),Right (min),First side,Notes,Logged by,Imported",
            "Robin,2026-03-10 09:00:00,2026-03-10T09:00:00Z,2026-03-10 09:40:00,2026-03-10T09:40:00Z,20,10,10,Left,,Mum,No",
            "Robin,2026-03-10 11:30:00,2026-03-10T11:30:00Z,,,,0,0,Left,,Mum,No"
        ))
        #expect(try text("Pumping sessions.csv") == lines(
            "Baby,Start,Start (ISO 8601),End,End (ISO 8601),Duration (min),Left (min),Right (min),Both (min),Left (ml),Right (ml),Both (ml),Total (ml),Notes,Logged by,Imported",
            "Robin,2026-03-10 10:00:00,2026-03-10T10:00:00Z,2026-03-10 11:00:00,2026-03-10T11:00:00Z,30,15,0,15,,,,,,Mum,No"
        ))

        let zip = try phone.log.exportZip(of: phone.family.id, timeZone: .gmt)
        let restored = try Phone(now: utc(2026, 3, 11, 9))
        try restored.log.restore(try FamilyArchive.decode(zip), into: restored.family.id)
        let restoredBaby = try #require(try restored.log.babies(in: restored.family.id).first)
        let restoredPayloads = try restored.log.entries(for: restoredBaby.id).map(\.payload)
        #expect(restoredPayloads.contains(.breastfeed(breastfeed)))
        #expect(restoredPayloads.contains(.pumping(pumping)))
    }

    @Test("The Export zip holds the same files, and babylog restores from the zip itself")
    func exportZip() throws {
        let (phone, _, _) = try busyFamily()
        let files = try phone.log.exportFiles(of: phone.family.id, timeZone: .gmt)

        let data = try phone.log.exportZip(of: phone.family.id, timeZone: .gmt)

        #expect(try ZipArchive(data).files == Dictionary(uniqueKeysWithValues: files.map { ($0.name, $0.data) }))
        #expect(try FamilyArchive.decode(data) == phone.log.archive(of: phone.family.id))
    }

    @Test("An Export made at 9 PM in Los Angeles is named by that day's local date")
    func exportFileNameUsesLocalDate() throws {
        let phone = try Phone(now: utc(2026, 12, 11, 5))

        #expect(phone.log.exportFileName(timeZone: TimeZone(identifier: "America/Los_Angeles")!) == "BabyKit Export 2026-12-10.zip")
    }

    @Test("An Export restores a Goal whose Custom category later stopped tracking a number")
    func restoresGoalAfterCustomCategoryChanged() throws {
        let original = try Phone(now: utc(2026, 3, 10, 9))
        let robin = try original.addBaby("Robin")
        let drops = try original.log.createCustomCategory(in: original.family.id, name: "Drops", mode: .moment, tracksNumber: true, unit: "drops")
        let goal = try original.log.addGoal(Goal(
            familyID: original.family.id,
            babyID: robin.id,
            subject: .custom(drops.id),
            metric: .totalCustomNumber,
            schedule: .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(year: 2026, month: 3, day: 10), comparison: .atLeast(5))]),
            createdAt: utc(2026, 3, 10, 9)
        ))
        try original.log.archiveGoal(goal.id)
        try original.log.updateCustomCategory(drops.id) { $0.tracksNumber = false }

        let archive = try original.log.archive(of: original.family.id)
        let restored = try Phone(now: utc(2026, 3, 11, 9))
        let summary = try restored.log.restore(archive, into: restored.family.id)

        #expect(summary.goals == 1)
        let restoredGoals = try restored.log.goals(in: restored.family.id, includeArchived: true)
        #expect(restoredGoals.count == 1)
        #expect(restoredGoals[0].metric == .totalCustomNumber)
        #expect(restoredGoals[0].isArchived)
    }

    @Test("A babylog-era Export zip restores into BabyKit with Babies, Entries, Medications, defaults, and avatar")
    func restoresBabylogEraExportFixture() throws {
        let (original, _, _) = try busyFamily()
        let babylogArchive = try original.log.archive(of: original.family.id)
        #expect(babylogArchive.format == "babylog.family")
        let zip = ZipArchive.make([
            ("babylog-family.json", try babylogArchive.encoded()),
            ("Diaper.csv", Data("Baby,Time\nRobin,2026-03-09 08:00:00\n".utf8))
        ])

        let decoded = try FamilyArchive.decode(zip)
        let fresh = try Phone(now: utc(2026, 12, 14, 12))
        let summary = try fresh.log.restore(decoded, into: fresh.family.id)

        #expect(summary.babies == babylogArchive.babies.count)
        #expect(summary.medications == babylogArchive.medications.count)
        #expect(summary.entries == babylogArchive.entries.count)
        let roundTripped = try fresh.log.archive(of: fresh.family.id)
        #expect(roundTripped.withoutIDs == babylogArchive.withoutIDs)
    }
}

private func lines(_ lines: String...) -> String {
    lines.map { $0 + "\r\n" }.joined()
}

extension FamilyArchive {
    var withoutIDs: FamilyArchive {
        var copy = self
        let babies = Dictionary(uniqueKeysWithValues: babies.enumerated().map { ($1.id, "baby \($0)") })
        let categories = Dictionary(uniqueKeysWithValues: customCategories.enumerated().map { ($1.id, "category \($0)") })
        let medicationIDs = Dictionary(uniqueKeysWithValues: medications.enumerated().map { ($1.id, "medication \($0)") })
        copy.exportedAt = .distantPast
        copy.family.id = ""
        copy.members.sort { $0.id < $1.id }
        for index in copy.babies.indices { copy.babies[index].id = babies[copy.babies[index].id]! }
        for index in copy.customCategories.indices { copy.customCategories[index].id = categories[copy.customCategories[index].id]! }
        for index in copy.medications.indices {
            copy.medications[index].id = medicationIDs[copy.medications[index].id]!
            for dose in copy.medications[index].defaultDoses.indices {
                copy.medications[index].defaultDoses[dose].babyID = babies[copy.medications[index].defaultDoses[dose].babyID]!
            }
        }
        for index in copy.goals.indices {
            copy.goals[index].id = ""
            copy.goals[index].babyID = babies[copy.goals[index].babyID]!
            if case .custom(let id) = copy.goals[index].subject {
                copy.goals[index].subject = .custom(CustomCategoryID(rawValue: categories[id.rawValue]!))
            }
        }
        // Goals made at the same moment list by ID, which restoring elsewhere changes, so sort them without IDs first.
        func withoutGroup(_ goal: Goal) -> String {
            var goal = goal
            goal.preset?.groupID = ""
            return String(describing: goal)
        }
        copy.goals.sort { withoutGroup($0) < withoutGroup($1) }
        var groups: [String: String] = [:]
        for index in copy.goals.indices {
            guard let groupID = copy.goals[index].preset?.groupID else { continue }
            copy.goals[index].preset?.groupID = groups[groupID, default: "group \(groups.count)"]
            groups[groupID] = copy.goals[index].preset?.groupID
        }
        for index in copy.entries.indices {
            copy.entries[index].id = ""
            copy.entries[index].babyID = babies[copy.entries[index].babyID]!
            if case .custom(var custom) = copy.entries[index].payload {
                custom.categoryID = CustomCategoryID(rawValue: categories[custom.categoryID.rawValue]!)
                copy.entries[index].payload = .custom(custom)
            }
            if case .dose(var dose) = copy.entries[index].payload {
                dose.medicationID = MedicationID(rawValue: medicationIDs[dose.medicationID.rawValue]!)
                copy.entries[index].payload = .dose(dose)
            }
        }
        return copy
    }
}
