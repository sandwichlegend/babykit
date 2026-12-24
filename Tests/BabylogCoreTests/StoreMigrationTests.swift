import BabylogCore
import Foundation
import Testing

/// `Fixtures/v1-store.store` is an on-disk store written by the v1 app (`fbf0f19`).
/// Every later schema must still open it, read it, and write to it.
@MainActor
@Suite("Opening a v1 store")
struct StoreMigrationTests {
    let url: URL

    init() throws {
        let fixture = try #require(Bundle.module.url(forResource: "v1-store", withExtension: "store", subdirectory: "Fixtures"))
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appending(path: "v1-store.store")
        try FileManager.default.copyItem(at: fixture, to: url)
    }

    func open() throws -> BabyLog {
        BabyLog(container: try BabyLog.container(at: url), clock: FakeClock(now: utc(2026, 3, 10, 9)), currentMemberID: mum)
    }

    @Test("Family, Members, Babies, and Custom categories load")
    func familyLoads() throws {
        let log = try open()
        let family = try #require(try log.families().first)

        #expect(try log.families().count == 1)
        #expect(family.name == "Home")
        #expect(try log.members(in: family.id).map(\.displayName) == ["Dad", "Mum"])
        let babies = try log.babies(in: family.id).sorted { $0.name < $1.name }
        #expect(babies.map(\.name) == ["Robin", "Sky"])
        #expect(babies[0].birthDate == utc(2026, 1, 5))
        #expect(babies[0].sex == .female)
        #expect(babies[0].dueDate == nil)
        #expect(babies[1].sex == .male)
        #expect(babies[1].dueDate == utc(2026, 3, 1))
        #expect(babies.allSatisfy { $0.avatar == nil })

        let category = try #require(try log.customCategories(in: family.id).first)
        #expect(category.name == "Tummy time")
        #expect(category.mode == .timed)
        #expect(category.tracksNumber)
        #expect(category.unit == "min")
        #expect(category.timerLimit == .seconds(30 * 60))
        #expect(category.iconSymbol == nil)
        #expect(category.colorName == nil)
    }

    @Test("Every v1 Member reads as a Parent, and the Family has no owner yet")
    func membersAreParents() throws {
        let log = try open()
        let family = try #require(try log.families().first)

        #expect(try log.members(in: family.id).map(\.role) == [.parent, .parent])
        #expect(family.ownerID == nil)
        #expect(try log.permissions(in: family.id).isParent)
    }

    @Test("Every Entry kind loads with its fields")
    func entriesLoad() throws {
        let log = try open()
        let family = try #require(try log.families().first)
        let robin = try #require(try log.babies(in: family.id).first { $0.name == "Robin" })
        let tummy = try #require(try log.customCategories(in: family.id).first)

        let entries = try log.entries(for: robin.id)

        #expect(entries.map(\.payload) == [
            .breastfeed(Breastfeed(sides: [
                Side(breast: .left, start: utc(2026, 3, 10, 8, 30), end: utc(2026, 3, 10, 8, 40)),
                Side(breast: .right, start: utc(2026, 3, 10, 8, 40)),
            ])),
            .custom(CustomEntry(categoryID: tummy.id, timing: .timed(start: utc(2026, 3, 10, 7, 30), end: utc(2026, 3, 10, 7, 45)), value: 15)),
            .breastfeed(Breastfeed(
                sides: [
                    Side(breast: .left, start: utc(2026, 3, 10, 7), end: utc(2026, 3, 10, 7, 10)),
                    Side(breast: .right, start: utc(2026, 3, 10, 7, 10), end: utc(2026, 3, 10, 7, 20)),
                ],
                endedAt: utc(2026, 3, 10, 7, 20)
            )),
            .diaper(DiaperChange(at: utc(2026, 3, 10, 6, 30), contents: .both)),
            .bottle(BottleFeed(at: utc(2026, 3, 10, 6), amount: Volume(milliliters: 120), contents: .formula)),
            .pumping(PumpingSession(
                sides: [
                    Side(breast: .left, start: utc(2026, 3, 10, 5), end: utc(2026, 3, 10, 5, 15)),
                    Side(breast: .right, start: utc(2026, 3, 10, 5, 15), end: utc(2026, 3, 10, 5, 30)),
                ],
                amounts: [.left: Volume(milliliters: 60), .right: Volume(milliliters: 50)],
                endedAt: utc(2026, 3, 10, 5, 30)
            )),
            .sleep(Sleep(start: utc(2026, 3, 10, 1), end: utc(2026, 3, 10, 4), location: .crib)),
            .measurement(BabyMeasurement(at: utc(2026, 3, 9, 10), kind: .weight, value: 4.2)),
        ])
        #expect(entries.first { $0.kind == .diaper }?.notes == "rash cream")
        #expect(entries[0].loggedBy == dad)
        #expect(entries[1].loggedBy == mum)
    }

    @Test("A v1 Mixed Diaper change still reads as both wet and dirty")
    func mixedDiaperLoads() throws {
        let log = try open()
        let family = try #require(try log.families().first)
        let robin = try #require(try log.babies(in: family.id).first { $0.name == "Robin" })

        let diaper = try #require(try log.entries(for: robin.id).first { $0.kind == .diaper })

        #expect(diaper.payload == .diaper(DiaperChange(at: utc(2026, 3, 10, 6, 30), contents: .both)))
    }

    @Test("The running timer is still running")
    func runningTimerLoads() throws {
        let log = try open()
        let family = try #require(try log.families().first)
        let robin = try #require(try log.babies(in: family.id).first { $0.name == "Robin" })

        let running = try #require(try log.runningTimer(.side, for: robin.id))

        #expect(try log.runningEntries(for: robin.id) == [running])
        #expect(running.payload == .breastfeed(Breastfeed(sides: [
            Side(breast: .left, start: utc(2026, 3, 10, 8, 30), end: utc(2026, 3, 10, 8, 40)),
            Side(breast: .right, start: utc(2026, 3, 10, 8, 40)),
        ])))
    }

    @Test("The deleted Entry waits in the Trash")
    func trashLoads() throws {
        let log = try open()
        let family = try #require(try log.families().first)
        let sky = try #require(try log.babies(in: family.id).first { $0.name == "Sky" })

        let trash = try log.trash(in: family.id)

        #expect(trash.map(\.payload) == [.diaper(DiaperChange(at: utc(2026, 3, 10, 8), contents: .wet))])
        #expect(trash.first?.babyID == sky.id)
        #expect(trash.first?.deletedAt == utc(2026, 3, 10, 9))
        #expect(try log.entries(for: sky.id).isEmpty)
    }

    @Test("A v1 Sleep counts only the time inside the local day")
    func daySummaryCountsV1Sleep() throws {
        let log = try open()
        let family = try #require(try log.families().first)
        let robin = try #require(try log.babies(in: family.id).first { $0.name == "Robin" })

        #expect(try log.daySummaries(for: robin.id, calendar: .utc)[utc(2026, 3, 10)]?.sleep == 3 * 3600)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: -3 * 3600))
        let midnight = utc(2026, 3, 10, 3)
        #expect(try log.daySummaries(for: robin.id, days: 1, calendar: calendar)[midnight]?.sleep == 3600)
    }

    @Test("A new Entry saves and is there after reopening")
    func writeCommits() throws {
        let logged = try {
            let log = try open()
            let family = try #require(try log.families().first)
            let robin = try #require(try log.babies(in: family.id).first { $0.name == "Robin" })
            return try log.logDiaperChange(for: robin.id, contents: .dirty, at: utc(2026, 3, 10, 8, 50))
        }()

        let reopened = try open()

        #expect(try reopened.entry(logged.id) == logged)
    }

    @Test("A Baby's avatar saves to a v1 Baby and is there after reopening")
    func avatarCommits() throws {
        let robin = try {
            let log = try open()
            let family = try #require(try log.families().first)
            let robin = try #require(try log.babies(in: family.id).first { $0.name == "Robin" })
            return try log.updateBaby(robin.id) { $0.avatar = .emoji("🐻") }
        }()

        let reopened = try open()

        #expect(try reopened.baby(robin.id) == robin)
        #expect(robin.avatar == .emoji("🐻"))
    }

    @Test("A Baby's emoji with a picked color saves to a v1 Baby and is there after reopening")
    func coloredAvatarCommits() throws {
        let robin = try {
            let log = try open()
            let family = try #require(try log.families().first)
            let robin = try #require(try log.babies(in: family.id).first { $0.name == "Robin" })
            return try log.updateBaby(robin.id) { $0.avatar = .emoji("🐻", color: .sky) }
        }()

        let reopened = try open()

        #expect(try reopened.baby(robin.id)?.avatar == .emoji("🐻", color: .sky))
    }

    @Test("A Medication, its Default dose, and a Dose save and are there after reopening")
    func medicationsCommit() throws {
        let (medication, robin, dose) = try {
            let log = try open()
            let family = try #require(try log.families().first)
            let robin = try #require(try log.babies(in: family.id).first { $0.name == "Robin" })
            let medication = try log.createMedication(in: family.id, name: "Tylenol", unit: .milliliters)
            try log.setDefaultDose(2.5, of: medication.id, for: robin.id)
            return (medication, robin, try log.logDose(medication.id, for: robin.id, amount: 2.5, at: utc(2026, 3, 10, 8, 50)))
        }()

        let reopened = try open()

        #expect(try reopened.medication(medication.id) == medication)
        #expect(try reopened.defaultDose(of: medication.id, for: robin.id) == 2.5)
        #expect(try reopened.lastDose(of: medication.id, for: robin.id) == dose)
    }

    @Test("A v1 Family has the default Overnight, its Babies no Birth time, and no Goals")
    func goalsDefaults() throws {
        let log = try open()
        let family = try #require(try log.families().first)

        #expect(family.settings.overnight == .default)
        #expect(try log.babies(in: family.id).map(\.birthTime) == [nil, nil])
        #expect(try log.goals(in: family.id, includeArchived: true).isEmpty)
    }

    @Test("A Goal, an Overnight, and a Birth time save to a v1 store and are there after reopening")
    func goalsCommit() throws {
        let overnight = OvernightWindow(start: ClockTime(hour: 20), end: ClockTime(hour: 6, minute: 30))
        let (familyID, robin, goals) = try {
            let log = try open()
            let family = try #require(try log.families().first)
            let robin = try #require(try log.babies(in: family.id).first { $0.name == "Robin" })
            try log.updateFamily(family.id) { $0.settings.overnight = overnight }
            let updated = try log.updateBaby(robin.id) { $0.birthTime = ClockTime(hour: 7, minute: 25) }
            let goals = try log.addGoals(GoalPresets.newbornDiaperChart(familyID: family.id, babyID: robin.id, now: log.now))
            return (family.id, updated, goals)
        }()

        let reopened = try open()

        #expect(try reopened.family(familyID)?.settings.overnight == overnight)
        #expect(try reopened.baby(robin.id) == robin)
        #expect(try reopened.baby(robin.id)?.birthTime == ClockTime(hour: 7, minute: 25))
        #expect(Set(try reopened.goals(for: robin.id)) == Set(goals))
    }

    @Test("A Custom category's icon and color save to a v1 store and are there after reopening")
    func customCategoryStyleCommits() throws {
        let updated = try {
            let log = try open()
            let family = try #require(try log.families().first)
            let tummy = try #require(try log.customCategories(in: family.id).first)
            return try log.updateCustomCategory(tummy.id) {
                $0.iconSymbol = "figure.play"
                $0.colorName = "teal"
            }
        }()

        let reopened = try open()

        let loaded = try #require(try reopened.customCategory(updated.id))
        #expect(loaded == updated)
    }
}
