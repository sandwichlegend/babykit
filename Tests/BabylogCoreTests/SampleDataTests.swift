import BabylogCore
import Foundation
import Testing

@MainActor
@Suite("Sample data")
struct SampleDataTests {
    private let now = utc(2026, 3, 10, 21)

    @Test("The onboarding week shows the newborn diaper pair and seven days of timed Breastfeeds without Moments")
    func onboardingWeek() throws {
        let sample = DailyCharts.sampleNewbornWeek(ending: now, calendar: .utc)
        let feeds = try #require(sample.charts.breastfeed)
        #expect(feeds.points.count == 7)
        #expect(feeds.points.allSatisfy { $0.total > 0 })
        #expect(!feeds.hasMoments)
        #expect(sample.charts.bottle == nil)
        #expect(Set(sample.goals.map { $0.goal.subject }) == [.diaper(.wet), .diaper(.dirty)])
    }

    private func seeded(_ seed: SampleSeed) throws -> (phone: Phone, family: FamilyID, robin: Baby) {
        let phone = try Phone(now: now)
        let family = try phone.log.replaceAll(with: .sample(seed, now: now, calendar: .utc, member: mum))
        return (phone, family, try #require(try phone.log.babies(in: family).first))
    }

    @Test("A week seed logs a full day of every kind on each of the six days before today")
    func fullDays() throws {
        let (phone, _, robin) = try seeded(.week)
        let perDay: [EntryKind: Int] = [.breastfeed: 6, .bottle: 2, .pumping: 2, .diaper: 7, .sleep: 5, .custom: 2, .dose: 2, .note: 1]
        for day in -6 ... -1 {
            let start = Calendar.utc.date(byAdding: .day, value: day, to: utc(2026, 3, 10))!
            let end = Calendar.utc.date(byAdding: .day, value: 1, to: start)!
            let logged = Dictionary(grouping: try phone.log.entries(for: robin.id, from: start, to: end), by: \.kind).mapValues(\.count)
            #expect(logged.filter { $0.key != .measurement } == perDay, "day \(day)")
            #expect(logged[.measurement] == (day == -3 ? 3 : nil), "day \(day)")
        }
    }

    @Test("A week seed has every kind, Moments, a Pumping session on Both, and a Growth history, all before now")
    func coverage() throws {
        let (phone, _, robin) = try seeded(.week)
        let entries = try phone.log.entries(for: robin.id)

        #expect(Set(entries.map(\.kind)) == Set(EntryKind.allCases))
        #expect(entries.contains { if case .breastfeed(let feed) = $0.payload, case .moment = feed.timing { true } else { false } })
        #expect(entries.contains { if case .pumping(let pump) = $0.payload, case .moment = pump.timing { true } else { false } })
        #expect(entries.contains { if case .pumping(let pump) = $0.payload { pump.timing.breasts == [.both] } else { false } })
        #expect(try phone.log.entries(for: robin.id, kind: .measurement).count == 12)
        #expect(entries.allSatisfy { ($0.payload.endedAt ?? .distantFuture) <= now })
        #expect(try phone.log.runningEntries(for: robin.id).isEmpty)
        #expect(entries.contains { $0.loggedBy == mum } && entries.contains { $0.loggedBy != mum })
    }

    @Test("A week seed sets up Robin, about 3 months old, a Custom category, and two Medications with Default doses")
    func family() throws {
        let (phone, family, robin) = try seeded(.week)

        #expect(robin.name == "Robin")
        #expect(robin.birthDate == utc(2025, 12, 9))
        #expect(try phone.log.customCategories(in: family).map(\.name) == ["Tummy time"])
        let medications = try phone.log.medications(in: family)
        #expect(Set(medications.map(\.name)) == ["Vitamin D", "Probiotic"])
        for medication in medications {
            #expect(try phone.log.defaultDose(of: medication.id, for: robin.id) != nil)
            #expect(try phone.log.lastDose(of: medication.id, for: robin.id) != nil)
        }
        #expect(try phone.log.trash(in: family).count == 1)
        #expect(try phone.log.members(in: family).count == 2)
        #expect(try phone.log.goals(in: family, includeArchived: true).isEmpty)
    }

    @Test("A running seed adds one Breastfeed running on the left since 8 minutes ago")
    func running() throws {
        let (phone, _, robin) = try seeded(.running)
        let running = try phone.log.runningEntries(for: robin.id)

        #expect(running.count == 1)
        guard case .breastfeed(let feed) = running.first?.payload else {
            Issue.record("expected a running Breastfeed, got \(running)")
            return
        }
        #expect(feed.timing.breasts == [.left])
        #expect(feed.timing.startedAt == now.addingTimeInterval(-8 * 60))
    }

    @Test("A timerbar seed adds Robin's twin, Wren, with a Breastfeed running for Robin and a Sleep running for Wren")
    func timerbar() throws {
        let (phone, family, robin) = try seeded(.timerbar)

        #expect(try phone.log.babies(in: family).map(\.name) == ["Robin", "Wren"])
        let bar = try phone.log.timerBar(in: family)
        #expect(bar.map(\.entry.kind) == [.breastfeed, .sleep])
        #expect(bar.map(\.baby?.name) == ["Robin", "Wren"])
        #expect(bar.map(\.entry.startedAt) == [now.addingTimeInterval(-4 * 60), now.addingTimeInterval(-42 * 60)])
        #expect(try phone.log.runningEntries(for: robin.id).map(\.id) == [bar[0].id])
    }

    @Test("A carousel seed holds five Babies, oldest first, each with a colored emoji, and Robin's week")
    func carousel() throws {
        let (phone, family, robin) = try seeded(.carousel)

        let babies = try phone.log.babies(in: family)
        #expect(babies.map(\.name) == ["Robin", "Wren", "Juno", "Kit", "Sage"])
        #expect(babies.map(\.avatar) == [
            .emoji("🦊", color: .coral), .emoji("🐣", color: .amber), .emoji("🐻", color: .sage),
            .emoji("🐳", color: .sky), .emoji("🦋", color: .lavender),
        ])
        #expect(try !phone.log.entries(for: robin.id).isEmpty)
    }

    @Test("A caregiver seed makes the current Member a Caregiver in Sam's Family, with Entries and Trash from both")
    func caregiver() throws {
        let (phone, family, robin) = try seeded(.caregiver)
        let permissions = try phone.log.permissions(in: family)

        #expect(permissions.role == .caregiver)
        #expect(permissions.familyOwnerID == MemberID(rawValue: "sample-member-sam"))
        #expect(try phone.log.members(in: family).map(\.displayName).sorted() == ["Alex", "Grandma", "Sam"])
        let entries = try phone.log.entries(for: robin.id)
        #expect(entries.contains { permissions.canDelete($0) } && entries.contains { !permissions.canDelete($0) })
        let trash = try phone.log.trash(in: family)
        #expect(trash.count == 2)
        #expect(trash.filter { permissions.canRestore($0) }.count == 1)
    }

    @Test("A caregiver seed's Edit history holds changes by Sam, the Caregiver, and Grandma, and only the Caregiver's can be undone")
    func caregiverEditHistory() throws {
        let phone = try Phone(now: now)
        let family = try phone.log.plantSample(.caregiver, calendar: .utc)
        let permissions = try phone.log.permissions(in: family)
        let history = try phone.log.editHistory(in: family)

        #expect(history.map(\.editedByName) == ["Alex", "Grandma", "Sam", "Sam"])
        #expect(history.filter { permissions.canUndo($0) }.map(\.editedBy) == [mum])
        #expect(history.allSatisfy { !$0.diffs.isEmpty && $0.diffs.allSatisfy { $0.before != $0.after } })
    }

    @Test("A history seed's changes undo back to what they replaced, and Grandma is still named after leaving")
    func historyUndo() throws {
        let phone = try Phone(now: now)
        let family = try phone.log.plantSample(.history, calendar: .utc)
        let history = try phone.log.editHistory(in: family)

        #expect(try phone.log.permissions(in: family).role == .parent)
        #expect(try phone.log.members(in: family).map(\.displayName).sorted() == ["Alex", "Sam"])
        #expect(history.count == 4)
        for change in history {
            try phone.log.undoEdit(change.id, in: family)
        }
        let probiotic = try #require(try phone.log.medication(MedicationID(rawValue: "sample-medication-probiotic")))
        #expect(probiotic.name == "Probiotic drops")
        #expect(try phone.log.defaultDose(of: MedicationID(rawValue: "sample-medication-vitamin-d"), for: BabyID(rawValue: "sample-baby-robin")) == 0.5)
    }

    @Test("An empty seed holds only Robin")
    func empty() throws {
        let (phone, family, robin) = try seeded(.empty)

        #expect(try phone.log.babies(in: family).map(\.name) == ["Robin"])
        #expect(try phone.log.entries(for: robin.id).isEmpty)
        #expect(try phone.log.medications(in: family, includeArchived: true).isEmpty)
        #expect(try phone.log.customCategories(in: family).isEmpty)
    }

    @Test("Seeding replaces every Family already on the device")
    func replaces() throws {
        let phone = try Phone(now: now)
        let wren = try phone.addBaby("Wren")
        try phone.log.logDiaperChange(for: wren.id, contents: .wet)
        let other = try phone.log.createFamily(named: "Grandma's", memberDisplayName: "Mum")
        try phone.log.addBaby(to: other.id, name: "Finch", birthDate: utc(2026, 1, 1), sex: .male)

        let family = try phone.log.replaceAll(with: .sample(.week, now: now, calendar: .utc, member: mum))

        #expect(try phone.log.families().map(\.id) == [family])
        #expect(try phone.log.babies(in: family).map(\.name) == ["Robin"])
        #expect(try phone.log.baby(BabyID(rawValue: "sample-baby-robin"))?.name == "Robin")
        #expect(try phone.log.entries(for: wren.id).isEmpty)
        #expect(try phone.log.member(mum, in: family)?.displayName == "Alex")
    }

    @Test("Edit targets yesterday’s Bottle feed and Restore targets today’s Diaper change with another Entry in Trash")
    func editAndRestore() throws {
        let (phone, family, robin) = try seeded(.editAndRestore)
        let today = Calendar.utc.startOfDay(for: now)
        let yesterday = Calendar.utc.date(byAdding: .day, value: -1, to: today)!
        let tomorrow = Calendar.utc.date(byAdding: .day, value: 1, to: today)!
        let entries = try phone.log.entries(for: robin.id, from: today, to: tomorrow)
        let previous = try phone.log.entries(for: robin.id, from: yesterday, to: today)

        #expect(entries.map(\.kind) == [.diaper, .diaper])
        #expect(Dictionary(grouping: previous, by: \.kind).mapValues(\.count) == [.bottle: 2, .diaper: 1])
        #expect(try phone.log.trash(in: family).count == 1)
    }

    @Test("The same seed, time, and calendar give the same sample")
    func deterministic() {
        for seed in SampleSeed.allCases {
            #expect(FamilyArchive.sample(seed, now: now, calendar: .utc, member: mum) == .sample(seed, now: now, calendar: .utc, member: mum))
        }
    }
}
