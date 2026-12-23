import BabylogCore
import Foundation
import Testing
@testable import babylog

@MainActor
@Suite("AppModel")
struct AppModelTests {
    private func freshDefaults(_ name: String = UUID().uuidString) -> UserDefaults {
        let suite = "app-tests.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func makeModel(
        defaults: UserDefaults? = nil,
        now: Date = Date(timeIntervalSince1970: 1_781_704_800),
        member: MemberID = MemberID(rawValue: "member-alex")
    ) throws -> (AppModel, UserDefaults) {
        let defaults = defaults ?? freshDefaults()
        let store = BabyLog(container: try BabyLog.inMemoryContainer(), clock: FakeClock(now: now), currentMemberID: member)
        let model = try AppModel(store: store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        return (model, defaults)
    }

    @Test("Switching Babies persists selection and updates currentBaby")
    func switchingBabiesPersists() throws {
        let defaults = freshDefaults()
        let (model, _) = try makeModel(defaults: defaults)
        let robin = try model.store.addBaby(to: model.familyID, name: "Robin", birthDate: Date(timeIntervalSince1970: 1_770_000_000), sex: .female)
        let juno = try model.store.addBaby(to: model.familyID, name: "Juno", birthDate: Date(timeIntervalSince1970: 1_775_000_000), sex: .male)

        #expect(model.currentBaby?.id == robin.id)
        model.select(juno.id)
        #expect(model.currentBaby?.id == juno.id)

        let reloaded = try AppModel(store: model.store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        #expect(reloaded.currentBaby?.id == juno.id)
    }

    @Test("New installs get an introduction and cannot skip the terms by relaunching")
    func launchStageReadsTheStoreBeforeMakingAFamily() throws {
        let defaults = freshDefaults()
        let (fresh, _) = try makeModel(defaults: defaults)
        #expect(fresh.launchStage == .intro)

        #expect(try AppModel(store: fresh.store, defaults: defaults).launchStage == .intro)
        fresh.showTerms()
        #expect(fresh.launchStage == .terms)
        let quitBeforeAgreeing = try AppModel(store: fresh.store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        #expect(quitBeforeAgreeing.launchStage == .terms)

        quitBeforeAgreeing.agreeToTerms()
        #expect(quitBeforeAgreeing.launchStage == .ready)
        let agreed = try AppModel(store: fresh.store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        #expect(agreed.launchStage == .ready)
    }

    @Test("Existing Families skip the introduction and accept each version on each device")
    func existingFamilyNeedsCurrentTerms() throws {
        let (original, _) = try makeModel()
        let defaults = freshDefaults()
        let robin = try original.store.addBaby(to: original.familyID, name: "Robin", birthDate: original.store.now, sex: .female)
        let upgrade = try AppModel(store: original.store, defaults: defaults)
        #expect(upgrade.launchStage == .terms)
        upgrade.agreeToTerms()
        #expect(upgrade.currentBaby?.id == robin.id)

        let otherDevice = try AppModel(store: original.store, defaults: freshDefaults())
        #expect(otherDevice.launchStage == .terms)

        defaults.set("previous", forKey: "terms.acceptedVersion")
        let changed = try AppModel(store: original.store, defaults: defaults)
        #expect(changed.launchStage == .terms)
        changed.agreeToTerms()
        #expect(try AppModel(store: original.store, defaults: defaults).launchStage == .ready)
    }

    @Test("All documents open offline and the terms match the version BabyKit asks Members to accept")
    func bundledDocuments() {
        for document in LegalDocument.allCases {
            #expect(!document.paragraphs.dropFirst().isEmpty)
        }
        #expect(LegalDocument.terms.paragraphs.contains { $0.hasPrefix("Version \(LegalDocument.termsVersion) · Effective ") })
    }

    @Test("Device and member preferences persist across AppModel launches")
    func preferencesPersistAcrossLaunches() throws {
        let defaults = freshDefaults()
        let (model, _) = try makeModel(defaults: defaults)

        model.unitSystem = .metric
        model.dataChartRange = .fourteenDays
        model.logListStyle = .compact
        model.homeChapterAnchor = .sleep
        model.loggingStyle = LoggingStyle(moments: [.breastfeed])
        model.onDeviceOnlyIntelligence = true

        let reloaded = try AppModel(store: model.store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        #expect(reloaded.unitSystem == .metric)
        #expect(reloaded.dataChartRange == .fourteenDays)
        #expect(reloaded.logListStyle == .compact)
        #expect(reloaded.homeChapterAnchor == .sleep)
        #expect(reloaded.loggingStyle == LoggingStyle(moments: [.breastfeed]))
        #expect(reloaded.onDeviceOnlyIntelligence == true)
    }

    @Test("Member names resolve You, current Member, fallback, and former Member")
    func memberNameResolution() throws {
        let (model, _) = try makeModel()
        let family = try model.store.plantSample(.week, calendar: .current)
        model.select(family)
        let members = try model.store.members(in: family)
        let sam = try #require(members.first { $0.displayName == "Sam" })

        #expect(model.name(of: model.store.currentMemberID) == "You")
        #expect(model.name(of: sam.id) == "Sam")
        #expect(model.name(of: MemberID(rawValue: "gone"), fallback: "Jordan") == "Jordan")
        #expect(model.name(of: MemberID(rawValue: "gone"), fallback: "") == "A former Member")
    }

    @Test("Permissions reflect parent vs caregiver role in the current Family")
    func permissionsReflectRole() throws {
        let (model, _) = try makeModel()
        #expect(model.permissions.isParent == true)
        #expect(model.permissions.canEditFamilySetup == true)

        let family = try model.store.plantSample(.caregiver, calendar: .current)
        model.select(family)
        #expect(model.permissions.role == .caregiver)
        #expect(model.permissions.isParent == false)
        #expect(model.permissions.canEditFamilySetup == false)
    }

    @Test("attempt captures failures and clearing hasFailure resets failure")
    func attemptCapturesFailure() throws {
        struct SampleError: LocalizedError {
            var errorDescription: String? { "Disk full" }
        }
        let (model, _) = try makeModel()

        let succeeded = model.attempt { throw SampleError() }
        #expect(!succeeded)
        #expect(model.hasFailure)
        #expect(model.failure == "Disk full")

        model.hasFailure = false
        #expect(!model.hasFailure)
        #expect(model.failure == nil)
    }

    @Test("Dismissing a stopped timer clears the Timer bar, respects haptics, and keeps the saved Entry continuable")
    func dismissStoppedTimerRespectsHapticsAndKeepsData() throws {
        let now = Date(timeIntervalSince1970: 1_781_704_800)
        let (model, _) = try makeModel(now: now)
        let baby = try model.store.addBaby(to: model.familyID, name: "Robin", birthDate: now.addingTimeInterval(-90 * 86_400), sex: .female)
        let started = try model.store.log(.breastfeed(Breastfeed(sides: [Side(breast: .left, start: now)])), for: baby.id)
        _ = try model.store.perform(.end, on: started.id)
        #expect(try model.store.timerBar(in: model.familyID).map(\.entry.id) == [started.id])

        model.haptics = false
        model.dismissStoppedTimer(started.id)
        #expect(model.hapticCue == nil)
        #expect(try model.store.timerBar(in: model.familyID).isEmpty)
        #expect(try model.store.entry(started.id)?.deletedAt == nil)
        #expect(try model.store.continuableEntry(.breastfeed, for: baby.id)?.id == started.id)

        _ = try model.store.continueTimer(started.id, on: .breastfeed(.right))
        _ = try model.store.perform(.end, on: started.id)
        model.haptics = true
        model.dismissStoppedTimer(started.id)
        #expect(model.hapticCue?.haptic == .tapped)
        #expect(try model.store.timerBar(in: model.familyID).isEmpty)
    }

    @Test("The Data tab's Highlight loads synchronously on an iPhone without Apple Intelligence")
    func highlightLoadsWithoutAppleIntelligence() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 17, hour: 7, minute: 5))!
        let (model, _) = try makeModel(now: now)
        let family = try model.store.replaceAll(with: .sample(.insights, now: now, calendar: calendar, member: model.store.currentMemberID))
        model.select(family)
        let baby = try #require(model.currentBaby)

        try model.insights.load(for: baby, unitSystem: model.unitSystem, calendar: calendar)
        #expect(model.insights.babyID == baby.id)
        #expect(model.insights.availability.route == nil)
        #expect(model.insights.highlight?.routine == .diapers)
    }

    @Test("An offline Highlight updates, stays dismissed after relaunch, then gives way to another recurring change")
    func highlightLifecycle() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 12))!
        let clock = FakeClock(now: start)
        let defaults = freshDefaults()
        let store = BabyLog(container: try BabyLog.inMemoryContainer(), clock: clock, currentMemberID: MemberID(rawValue: "alex"))
        func open() throws -> AppModel {
            try AppModel(store: store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        }
        let model = try open()
        let baby = try store.addBaby(to: model.familyID, name: "Robin", birthDate: start.addingTimeInterval(-90 * 86_400), sex: .female)
        model.select(baby.id)
        func logDays(_ range: ClosedRange<Int>, wet: Int, pumped: Double) throws {
            try store.transaction {
                for offset in range {
                    let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: clock.now))!
                    for index in 0..<wet {
                        let at = day.addingTimeInterval(Double(index * 20 / (wet - 1) + 1) * 3600)
                        try store.log(.diaper(DiaperChange(at: at, contents: .wet)), for: baby.id)
                    }
                    let session = PumpingSession(.moment(at: day.addingTimeInterval(3600), sides: [.both]), amounts: [.both: Volume(milliliters: pumped)])
                    try store.log(.pumping(session), for: baby.id)
                }
            }
        }
        func load(_ model: AppModel) throws -> Highlight? {
            try model.insights.load(for: baby, unitSystem: .metric, calendar: calendar)
            return model.insights.highlight
        }

        try logDays(-11 ... -5, wet: 7, pumped: 100)
        try logDays(-4 ... -1, wet: 7, pumped: 160)
        #expect(try load(model)?.routine == .pumping)
        clock.advance(by: .seconds(4 * 86_400))
        try logDays(-4 ... -1, wet: 5, pumped: 160)
        let drop = try #require(try load(model))
        #expect(drop.lead.measure == .wetDiapers)
        try model.insights.dismissAndReload(drop, for: baby, unitSystem: .metric, calendar: calendar)
        let reopened = try open()
        #expect(try load(reopened) == nil)

        clock.advance(by: .seconds(4 * 86_400))
        try logDays(-4 ... -1, wet: 3, pumped: 160)
        let further = try #require(try load(reopened))
        #expect(further.lead.direction == .down)
        #expect(further.lead.recentLevel == 3)
        try reopened.insights.dismissAndReload(further, for: baby, unitSystem: .metric, calendar: calendar)
        #expect(try load(reopened) == nil)
        clock.advance(by: .seconds(4 * 86_400))
        try logDays(-4 ... -1, wet: 9, pumped: 160)
        #expect(try load(reopened)?.lead.direction == .up)
    }
}
