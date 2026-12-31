import BabylogCore
import Foundation
import Testing

final class TestDefaults: @unchecked Sendable {
    let name = "IntelligenceRuntimeTests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: name)!
    }

    deinit {
        defaults.removePersistentDomain(forName: name)
    }
}

@MainActor
struct IntelligenceLog {
    let phone: Phone
    let robin: Baby
    let wren: Baby
    let storage = TestDefaults()

    init(now: Date = utc(2026, 3, 10, 21)) throws {
        phone = try Phone(now: now)
        let family = try phone.log.replaceAll(with: .sample(.insights, now: now, calendar: .utc, member: mum))
        let babies = try phone.log.babies(in: family)
        robin = try #require(babies.first { $0.name == "Robin" })
        wren = try #require(babies.first { $0.name == "Wren" })
    }

    var log: BabyLog { phone.log }

    func preferences() -> IntelligencePreferences {
        IntelligencePreferences(defaults: storage.defaults)
    }

    func coordinator(_ backend: any IntelligenceBackend, acknowledged: Bool = false) -> InsightsCoordinator {
        let preferences = preferences()
        if acknowledged { preferences.hasAcknowledgedAI = true }
        return InsightsCoordinator(store: log, backend: backend, preferences: preferences)
    }

    func ask(_ backend: any IntelligenceBackend, about baby: Baby? = nil, seed: Highlight? = nil, acknowledged: Bool = true) -> AskSessionController {
        let preferences = preferences()
        if acknowledged { preferences.hasAcknowledgedAI = true }
        return AskSessionController(
            store: log,
            backend: backend,
            preferences: preferences,
            baby: baby ?? robin,
            unitSystem: .imperial,
            calendar: .utc,
            seedHighlight: seed
        )
    }
}

@MainActor
@Suite("Apple Intelligence routing")
struct IntelligenceRoutingTests {
    static let ready = PCCRoutingSnapshot(
        onDevice: .available,
        supportsPCC: true,
        isEntitled: true,
        isOnline: true,
        isQuotaReached: false,
        isPCCAvailable: true,
        onDeviceOnly: false
    )

    @Test("Private Cloud Compute serves first on iOS 27 when entitled, online, under quota, available, and allowed")
    func pccFirst() {
        #expect(IntelligenceRouter.resolve(Self.ready) == .available(.privateCloudCompute))
    }

    static let fallbacks: [(String, (inout PCCRoutingSnapshot) -> Void)] = [
        ("iOS 26", { $0.supportsPCC = false }),
        ("entitlement off", { $0.isEntitled = false }),
        ("offline", { $0.isOnline = false }),
        ("quota reached", { $0.isQuotaReached = true }),
        ("On-Device Only on", { $0.onDeviceOnly = true }),
        ("Private Cloud Compute unavailable", { $0.isPCCAvailable = false }),
    ]

    @Test("Any one missing condition falls back to the on-device model", arguments: 0..<6)
    func fallback(index: Int) {
        var snapshot = Self.ready
        Self.fallbacks[index].1(&snapshot)
        #expect(IntelligenceRouter.resolve(snapshot) == .available(.onDevice), "\(Self.fallbacks[index].0)")
    }

    @Test(
        "An ineligible iPhone or Apple Intelligence turned off leaves nothing to route to",
        arguments: [IntelligenceUnavailableReason.deviceNotEligible, .appleIntelligenceNotEnabled]
    )
    func unavailable(reason: IntelligenceUnavailableReason) {
        var snapshot = Self.ready
        snapshot.onDevice = .unavailable(reason)
        #expect(IntelligenceRouter.resolve(snapshot) == .unavailable(reason))
        #expect(!IntelligenceRouter.isOnDeviceOnlySettingVisible(snapshot))
    }

    @Test("A model still downloading blocks Ask only when Private Cloud Compute can't serve")
    func downloading() {
        var snapshot = Self.ready
        snapshot.onDevice = .unavailable(.modelNotReady)
        #expect(IntelligenceRouter.resolve(snapshot) == .available(.privateCloudCompute))
        snapshot.supportsPCC = false
        #expect(IntelligenceRouter.resolve(snapshot) == .unavailable(.modelNotReady))
    }

    @Test("On-Device Only shows only where a prompt could leave the iPhone")
    func onDeviceOnlySetting() {
        #expect(IntelligenceRouter.isOnDeviceOnlySettingVisible(Self.ready))
        var offline = Self.ready
        offline.isOnline = false
        #expect(IntelligenceRouter.isOnDeviceOnlySettingVisible(offline))
        let hidden: [(inout PCCRoutingSnapshot) -> Void] = [{ $0.supportsPCC = false }, { $0.isEntitled = false }]
        for change in hidden {
            var snapshot = Self.ready
            change(&snapshot)
            #expect(!IntelligenceRouter.isOnDeviceOnlySettingVisible(snapshot))
        }
    }

    @Test("An on-device conversation nears its limit past 3,200 of 4,096 tokens")
    func contextBudget() {
        #expect(!AskContextBudget.isApproaching(tokenCount: 3_199, contextSize: 4_096))
        #expect(AskContextBudget.isApproaching(tokenCount: 3_200, contextSize: 4_096))
    }

    @Test("The stub reaches the router with each launch mode's device state")
    func stubModes() {
        let expected: [StubIntelligenceMode: IntelligenceAvailability] = [
            .available: .available(.privateCloudCompute),
            .pccQuota: .available(.privateCloudCompute),
            .contextLimit: .available(.onDevice),
            .notEnabled: .unavailable(.appleIntelligenceNotEnabled),
            .downloading: .unavailable(.modelNotReady),
            .ineligible: .unavailable(.deviceNotEligible),
        ]
        for mode in StubIntelligenceMode.allCases {
            let snapshot = StubIntelligenceBackend(mode: mode).routingSnapshot(onDeviceOnly: false)
            #expect(IntelligenceRouter.resolve(snapshot) == expected[mode], "\(mode)")
        }
        #expect(StubIntelligenceBackend.fromLaunchArguments() == nil, "the launch flag only works in Dev simulator builds")
    }
}

@MainActor
@Suite("Highlight coordinator")
struct InsightsCoordinatorTests {
    @Test("The Highlight is the same with Apple Intelligence available, off, or missing, and Ask follows availability", arguments: StubIntelligenceMode.allCases)
    func independentOfAppleIntelligence(mode: StubIntelligenceMode) throws {
        let book = try IntelligenceLog()
        let insights = book.coordinator(StubIntelligenceBackend(mode: mode))

        try insights.load(for: book.robin, unitSystem: .imperial, calendar: .utc)

        let expected = try book.log.insights(for: book.robin.id, unitSystem: .imperial, calendar: .utc).highlight
        #expect(insights.highlight != nil)
        #expect(insights.highlight == expected)
        #expect((insights.availability.route != nil) == [.available, .pccQuota, .contextLimit].contains(mode))
    }

    @Test("A cached report serves the next load until the log, units, or hour changes")
    func cache() throws {
        let book = try IntelligenceLog()
        let insights = book.coordinator(StubIntelligenceBackend(mode: .ineligible))
        try insights.load(for: book.robin, unitSystem: .imperial, calendar: .utc)
        let cached = try #require(book.preferences().cachedReport(for: book.robin.id))
        #expect(cached.report == insights.report)

        let reopened = book.coordinator(StubIntelligenceBackend(mode: .ineligible))
        try reopened.load(for: book.robin, unitSystem: .imperial, calendar: .utc)
        #expect(reopened.report == insights.report)

        try book.log.log(.diaper(DiaperChange(at: book.log.now, contents: .wet)), for: book.robin.id)
        try insights.load(for: book.robin, unitSystem: .metric, calendar: .utc)
        #expect(insights.report?.fingerprint != cached.report.fingerprint)
        #expect(book.preferences().cachedReport(for: book.robin.id)?.cacheKey != cached.cacheKey)
    }

    @Test("Opening leaves the Highlight in place; Dismiss replaces it with the next change, sticks across launches, and stays with its Baby")
    func dismiss() throws {
        let book = try IntelligenceLog()
        let insights = book.coordinator(StubIntelligenceBackend(mode: .ineligible))
        try insights.load(for: book.robin, unitSystem: .metric, calendar: .utc)
        let diapers = try #require(insights.highlight)
        #expect(diapers.routine == .diapers)
        try insights.load(for: book.robin, unitSystem: .metric, calendar: .utc)
        #expect(insights.highlight == diapers)

        try insights.dismissAndReload(diapers, for: book.robin, unitSystem: .metric, calendar: .utc)
        let next = try #require(insights.highlight, "the next qualifying change takes its place")
        #expect(next.routine == .feeding)
        #expect(!next.observations.contains { [.breastfeeds, .totalFeeds].contains($0.measure) }, "a change the dismissed Highlight named came back")

        let reopened = book.coordinator(StubIntelligenceBackend(mode: .ineligible))
        try reopened.load(for: book.robin, unitSystem: .metric, calendar: .utc)
        #expect(reopened.highlight == next)
        #expect(book.preferences().dismissals(for: book.wren.id).isEmpty)

        try reopened.load(for: book.wren, unitSystem: .metric, calendar: .utc)
        #expect(reopened.babyID == book.wren.id)
        #expect(reopened.report?.babyID == book.wren.id)
        #expect(reopened.highlight == nil)

        book.preferences().clearDismissals(for: book.robin.id)
        try reopened.load(for: book.robin, unitSystem: .metric, calendar: .utc)
        #expect(reopened.highlight == diapers)
    }

    @Test("A report or dismissal cached before Highlights never brings a retired card back")
    func legacyCache() throws {
        let book = try IntelligenceLog()
        let legacy = Data(#"{"cacheKey":"x","generatedAt":0,"report":{"babyID":"\#(book.robin.id.rawValue)","generatedAt":0,"fingerprint":"x","insights":[{"id":"noteEvent.1","category":"noteEvent"}],"emptyReason":null}}"#.utf8)
        book.storage.defaults.set(legacy, forKey: "intelligence.insightReport.\(book.robin.id.rawValue)")
        book.storage.defaults.set(["noteEvent.1"], forKey: "intelligence.dismissedInsights.\(book.robin.id.rawValue)")

        let insights = book.coordinator(StubIntelligenceBackend(mode: .available))
        #expect(book.storage.defaults.object(forKey: "intelligence.insightReport.\(book.robin.id.rawValue)") == nil)
        #expect(book.storage.defaults.object(forKey: "intelligence.dismissedInsights.\(book.robin.id.rawValue)") == nil)
        try insights.load(for: book.wren, unitSystem: .metric, calendar: .utc)
        #expect(insights.highlight == nil)
    }

    @Test("The acknowledgment is for Ask, and lasts across launches")
    func acknowledgment() throws {
        let book = try IntelligenceLog()
        let insights = book.coordinator(StubIntelligenceBackend(mode: .available))
        #expect(!insights.hasAcknowledgedAI)
        insights.recordAcknowledgment()
        #expect(book.coordinator(StubIntelligenceBackend(mode: .available)).hasAcknowledgedAI)
    }
}

@MainActor
@Suite("Ask sessions")
struct AskSessionTests {
    @Test("Starter questions come from what this Baby's log holds")
    func starters() throws {
        let book = try IntelligenceLog()
        let ask = book.ask(StubIntelligenceBackend(mode: .available))

        #expect((3...4).contains(ask.starterQuestions.count))
        #expect(ask.starterQuestions == (try book.log.askStarterQuestions(for: book.robin.id, unitSystem: .imperial, calendar: .utc)))
        #expect(ask.starterQuestions.allSatisfy { $0.contains("Robin") })
    }

    @Test("Answers come from the read-only Ask queries, in the Member's units")
    func grounded() async throws {
        let book = try IntelligenceLog()
        let ask = book.ask(StubIntelligenceBackend(mode: .available))

        await ask.send("How many Feeds has Robin had in the last 24 hours?")

        let expected = try book.log.askSummary(for: book.robin.id, days: 1, unitSystem: .imperial, calendar: .utc).formattedForTool
        #expect(ask.messages.map(\.role) == [.member, .answer])
        #expect(ask.messages.last?.text == expected)
        #expect(ask.activeRoute == .privateCloudCompute)
        #expect(ask.errorMessage == nil)
    }

    @Test("Ask waits for the shared acknowledgment, and says so on an iPhone without Apple Intelligence")
    func gates() async throws {
        let book = try IntelligenceLog()
        let unacknowledged = book.ask(StubIntelligenceBackend(mode: .available), acknowledged: false)
        await unacknowledged.send("What did we log today?")
        #expect(unacknowledged.messages.isEmpty)

        let ineligible = book.ask(StubIntelligenceBackend(mode: .ineligible))
        await ineligible.send("What did we log today?")
        #expect(ineligible.messages.isEmpty)
        #expect(ineligible.errorMessage != nil)
    }

    @Test("Asking about a Highlight carries it into the session")
    func seeded() async throws {
        let book = try IntelligenceLog()
        let seed = try #require(try book.log.insights(for: book.robin.id, unitSystem: .imperial, calendar: .utc).highlight)
        let ask = book.ask(StubIntelligenceBackend(mode: .available), seed: seed)

        await ask.send("Why did this change?")

        #expect(ask.seedHighlight == seed)
        #expect(ask.messages.last?.text.hasPrefix("About “\(seed.headline)”") == true)
        let instructions = AskPrompt.instructions(babyName: "Robin", unitSystem: .imperial, today: book.log.now, calendar: .utc, seedHighlight: seed)
        #expect(instructions.contains(seed.headline))
        #expect(instructions.contains(seed.windowLabel))
    }

    @Test("A health question gets the logged numbers and a pointer to the pediatrician")
    func medical() async throws {
        let book = try IntelligenceLog()
        let ask = book.ask(StubIntelligenceBackend(mode: .available))

        await ask.send("Is it normal that Robin had only 3 wet diapers?")

        let reply = try #require(ask.messages.last?.text)
        #expect(reply.contains(try book.log.askSummary(for: book.robin.id, days: 7, unitSystem: .imperial, calendar: .utc).formattedForTool))
        #expect(reply.contains("pediatrician"))
        #expect(reply.contains("emergency services"))
    }

    @Test("Near the on-device limit Ask warns, and past it offers a new question instead of an error")
    func contextLimit() async throws {
        let book = try IntelligenceLog()
        let ask = book.ask(StubIntelligenceBackend(mode: .contextLimit))

        await ask.send("What did we log today?")
        #expect(!ask.approachingContextLimit)
        #expect(ask.activeRoute == .onDevice)
        await ask.send("How far apart were Feeds?")
        #expect(ask.approachingContextLimit)
        await ask.send("And Sleep?")
        #expect(ask.needsResetForContextLimit)
        #expect(ask.errorMessage == nil)
        #expect(ask.messages.count == 5)
        await ask.send("Still there?")
        #expect(ask.messages.count == 5, "nothing more is sent until the reset")

        ask.resetConversation()

        #expect(ask.messages.isEmpty)
        #expect(!ask.approachingContextLimit)
        #expect(!ask.needsResetForContextLimit)
        #expect(!ask.starterQuestions.isEmpty)
        await ask.send("What did we log today?")
        #expect(ask.messages.count == 2)
    }

    @Test("Out of Private Cloud Compute quota, Ask answers on-device and offers Apple's limit increase")
    func quota() async throws {
        let book = try IntelligenceLog()
        let backend = StubIntelligenceBackend(mode: .pccQuota)
        let ask = book.ask(backend)

        await ask.send("What did we log today?")

        #expect(ask.messages.last?.role == .answer)
        #expect(ask.activeRoute == .onDevice)
        let notice = try #require(ask.quotaNotice)
        #expect(notice.requestMore != nil)
        ask.requestMoreQuota()
        #expect(backend.limitIncreaseRequests == 1)
        #expect(IntelligenceRouter.resolve(backend.routingSnapshot(onDeviceOnly: false)) == .available(.onDevice))
    }

    @Test("On-Device Only keeps a new session off Private Cloud Compute")
    func onDeviceOnly() async throws {
        let book = try IntelligenceLog()
        book.preferences().onDeviceOnly = true
        let ask = book.ask(StubIntelligenceBackend(mode: .available))

        await ask.send("What did we log today?")

        #expect(ask.activeRoute == .onDevice)
        let insights = book.coordinator(StubIntelligenceBackend(mode: .available))
        #expect(insights.availability == .available(.onDevice))
        insights.setOnDeviceOnly(false)
        #expect(insights.availability == .available(.privateCloudCompute))
        #expect(!book.preferences().onDeviceOnly)
    }

    @Test("Closing Ask forgets the whole session")
    func close() async throws {
        let book = try IntelligenceLog()
        let ask = book.ask(StubIntelligenceBackend(mode: .pccQuota))
        await ask.send("What did we log today?")
        #expect(ask.quotaNotice != nil)

        ask.close()

        #expect(ask.messages.isEmpty)
        #expect(ask.quotaNotice == nil)
        #expect(ask.errorMessage == nil)
        #expect(ask.activeRoute == nil)
        #expect(!ask.isResponding)
    }
}

@Suite("Ask prompt")
struct AskPromptTests {
    @Test("Read-only tools, each with its own name and description")
    func tools() {
        let tools = AskPrompt.Tool.allCases
        #expect(tools.map(\.rawValue).sorted() == [
            "compare_bottles_to_pumping", "compare_periods", "compare_results", "get_custom_categories", "get_date_summary", "get_feeding_comparison", "get_growth", "get_intervals",
            "get_medications", "get_recent_entries", "get_recent_summary", "get_statistics", "get_trends", "search_notes",
        ])
        #expect(Set(tools.map(\.description)).count == tools.count)
    }

    @Test("Instructions name the Baby, the units, today, and the pediatrician")
    func instructions() {
        let text = AskPrompt.instructions(babyName: "Robin", unitSystem: .imperial, today: utc(2026, 3, 10, 21), calendar: .utc, seedHighlight: nil)
        #expect(text.contains("Robin's baby log"))
        #expect(text.contains("imperial"))
        #expect(text.contains("Tuesday, Mar 10, 2026"))
        #expect(text.contains("pediatrician"))
        #expect(text.contains("supports it, contradicts it or is too limited to tell"))
        #expect(text.contains("never proves a cause"))
        #expect(text.contains("everyday words"))
        #expect(text.contains("restate the last answer"))
        #expect(!text.contains("Copy it exactly"))
        #expect(!text.contains("Insight"))
    }

    @Test("Instructions route named dates to get_date_summary and give today as YYYY-MM-DD")
    func dateRouting() {
        let text = AskPrompt.instructions(babyName: "Robin", unitSystem: .metric, today: utc(2026, 3, 10, 21), calendar: .utc, seedHighlight: nil)
        #expect(text.contains("(2026-03-10)"))
        #expect(text.contains("get_date_summary"))
        #expect(text.contains("get_recent_summary"))
        #expect(text.contains("get_intervals for time gaps"))
        #expect(AskPrompt.Tool.dateSummary.description.contains("pumping volume per day and per session"))
    }

    @MainActor
    @Test("get_date_summary returns the summary for the dates, or says why it can't")
    func dateSummaryTool() throws {
        let book = try IntelligenceLog()
        let context = AskSessionContext(store: book.log, babyID: book.robin.id, babyName: "Robin", unitSystem: .imperial, calendar: .utc, seedHighlight: nil)

        let text = try context.dateSummary(startDate: "2026-03-02", endDate: "2026-03-04")
        #expect(try context.dateSummary(startDate: "2026-03-02", endDate: nil).hasPrefix("Mar 2, 2026 (1 day)"))
        #expect(text.hasPrefix("Mar 2 – Mar 4, 2026 (3 days):"))
        #expect(text.contains("Pumping"))
        #expect(!text.contains("mL"))

        #expect(try context.dateSummary(startDate: "2026-03-04", endDate: "2026-03-02") == AskDateRangeError.reversed(start: "2026-03-04", end: "2026-03-02").description)
        #expect(try context.dateSummary(startDate: "March 2", endDate: "2026-03-04").contains("YYYY-MM-DD"))
        #expect(try context.dateSummary(startDate: "2026-02-30", endDate: "2026-03-04").contains("not a real calendar date"))
        #expect(try context.dateSummary(startDate: "2026-03-10", endDate: "2026-03-12").contains("after today (2026-03-10)"))
    }

    @MainActor
    @Test("Ask compares unrounded results only within the conversation that produced them")
    func resultNumbers() throws {
        let book = try InsightLog()
        let context = AskSessionContext(store: book.log, babyID: book.baby.id, babyName: "Robin", unitSystem: .metric, calendar: .utc, seedHighlight: nil)
        let session = AskAnalyticsSession(context: context)
        let comparison = ComparisonArguments(value: 2, baseline: 1, statistic: "total", projectingDays: nil)
        for (day, amount) in [(1, 90.3), (2, 120.1)] {
            try book.add(.bottle(BottleFeed(at: utc(2026, 3, day, 9), amount: Volume(milliliters: amount), contents: .breastMilk)))
        }
        func query(_ day: String) throws -> String {
            try session.statistics(StatisticsArguments(metric: "bottleVolume", startDate: day, endDate: day, minimumSessionsPerDay: nil, groupBy: "none", bottleContents: "breastMilk", limits: nil))
        }
        #expect(try query("2026-02-30").contains("not a real calendar date"))
        #expect(try query("2026-03-01").hasPrefix("Result 1:"))
        #expect(try query("2026-03-02").hasPrefix("Result 2:"))
        #expect(session.compare(comparison).contains("+33%"))
        #expect(AskAnalyticsSession(context: context).compare(comparison).contains("Call get_statistics"))
        for _ in 0..<7 { _ = try query("2026-03-02") }
        #expect(session.compare(comparison).contains("Call get_statistics"))
    }

    @MainActor
    @Test(
        "Bottle limits count an exact match in either unit and format the limit naturally",
        arguments: [
            (UnitSystem.imperial, Volume(100, .milliliters), "how many bottles were 100 ml or less?", 1, "at most 3.4 oz, inclusive."),
            (.imperial, Volume(100, .milliliters), "how many bottles were over 100 ml?", 0, "over 3.4 oz."),
            (.metric, Volume(4, .fluidOunces), "how many bottles were over 4 oz?", 0, "over 118.3 mL."),
            (.metric, Volume(4, .fluidOunces), "how many bottles were 4 oz or less?", 1, "at most 118.3 mL, inclusive."),
            (.imperial, Volume(4, .fluidOunces), "how many bottles were over 4 oz?", 0, "over 4 oz."),
            (.imperial, Volume(4, .fluidOunces), "how many bottles were 4 oz or less?", 1, "at most 4 oz, inclusive."),
            (.metric, Volume(100, .milliliters), "how many bottles were over 100 ml?", 0, "over 100 mL."),
            (.metric, Volume(100, .milliliters), "how many bottles were 100 ml or less?", 1, "at most 100 mL, inclusive."),
        ]
    )
    func bottleLimitsAcrossUnits(units: UnitSystem, amount: Volume, question: String, expectedCount: Int, filterText: String) throws {
        let book = try InsightLog()
        try book.add(.bottle(BottleFeed(at: utc(2026, 3, 2, 9), amount: amount, contents: .breastMilk)))
        let session = AskAnalyticsSession(context: AskSessionContext(store: book.log, babyID: book.baby.id, babyName: "Robin", unitSystem: units, calendar: .utc, seedHighlight: nil))
        session.question = question

        let count = try session.statistics(StatisticsArguments(
            metric: "bottleCount", startDate: "2026-03-02", endDate: "2026-03-02", minimumSessionsPerDay: nil, groupBy: "none", bottleContents: nil, limits: nil
        ))
        #expect(count.contains("\(expectedCount) matching sessions."), "\(count)")

        let grouped = try session.statistics(StatisticsArguments(
            metric: "bottleCount", startDate: "2026-03-02", endDate: "2026-03-02", minimumSessionsPerDay: nil, groupBy: "day", bottleContents: nil, limits: nil
        ))
        #expect(grouped.contains("Filters: amount per session \(filterText)"), "\(grouped)")
    }

    @MainActor
    @Test("The analytics tools apply each filter, keep each comparison's direction, and read only this Baby's active entries")
    func analyticsTools() throws {
        let book = try InsightLog()
        let wren = try book.phone.addBaby("Wren")
        @discardableResult
        func pump(_ day: Int, _ hour: Int, _ amounts: [PumpingBreast: Double], for baby: Baby? = nil) throws -> Entry? {
            let session = PumpingSession(.moment(at: utc(2026, 3, day, hour), sides: Array(amounts.keys)), amounts: amounts.mapValues { Volume(milliliters: $0) })
            return try book.add(.pumping(session), for: baby)
        }
        @discardableResult
        func bottle(_ day: Int, _ hour: Int, _ milliliters: Double, _ contents: BottleContents?, for baby: Baby? = nil) throws -> Entry? {
            try book.add(.bottle(BottleFeed(at: utc(2026, 3, day, hour), amount: Volume(milliliters: milliliters), contents: contents)), for: baby)
        }
        for (day, hour, amount) in [(1, 23, 500.0), (2, 8, 120), (2, 19, 60), (3, 8, 150), (3, 19, 90), (4, 8, 60), (6, 9, 200), (7, 9, 200), (8, 9, 200)] {
            try pump(day, hour, [.both: amount])
        }
        try pump(9, 10, [.left: 50, .right: 70])
        for (day, hour, amount, minutes) in [(2, 7, 90.0, 30.0), (2, 15, 120, 60), (3, 7, 90, 50), (3, 15, 120, 80)] {
            try bottle(day, hour, amount, .breastMilk)
            try book.add(.sleep(Sleep(start: utc(2026, 3, day, hour, 15), end: utc(2026, 3, day, hour, 15).addingTimeInterval(minutes * 60))))
        }
        try bottle(4, 12, 60, .formula)
        try bottle(4, 16, 45, nil)
        try pump(2, 10, [.both: 777], for: wren)
        try bottle(3, 9, 500, .breastMilk, for: wren)
        _ = try book.log.deleteEntry(try #require(try pump(3, 12, [.both: 333])).id)
        _ = try book.log.deleteEntry(try #require(try bottle(3, 10, 400, .breastMilk)).id)

        let context = AskSessionContext(store: book.log, babyID: book.baby.id, babyName: "Robin", unitSystem: .metric, calendar: .utc, seedHighlight: nil)
        let session = AskAnalyticsSession(context: context)
        func statistics(
            _ metric: String, _ start: String = "2026-03-02", _ end: String = "2026-03-04", group: String = "none", contents: String? = nil, least: Int? = nil,
            side: String? = nil, hours: (Int, Int)? = nil, minimum: Double? = nil, maximum: Double? = nil
        ) throws -> String {
            let limits = Limits(side: side, startHour: hours?.0, endHour: hours?.1, minimum: minimum, maximum: maximum)
            return try session.statistics(StatisticsArguments(
                metric: metric, startDate: start, endDate: end, minimumSessionsPerDay: least, groupBy: group, bottleContents: contents,
                limits: side == nil && hours == nil && minimum == nil && maximum == nil ? nil : limits
            ))
        }

        #expect(try statistics("pumpingVolume").contains("Total 480 mL (measured only); 160 mL per day; per measured session average 96 mL, median 90 mL, smallest 60 mL, largest 150 mL."))
        #expect(try statistics("pumpingVolume", least: 2).contains("Total 420 mL (measured only); 210 mL per day;"))
        let dayparts = try statistics("pumpingVolume", group: "daypart")
        #expect(dayparts.contains("- Morning 6 AM–12 PM: 3 logged, 3 measured, 330 mL total"))
        #expect(dayparts.contains("- Evening 6 PM–12 AM: 2 logged, 2 measured, 150 mL total"))
        let night = try statistics("pumpingVolume", hours: (19, 7))
        #expect(night.contains("2 Pumping sessions on 2 of 3 days"))
        #expect(night.contains("Total 150 mL (measured only); 50 mL per day; per measured session average 75 mL"))
        let small = try statistics("pumpingVolume", maximum: 60)
        #expect(small.contains("2 Pumping sessions on 2 of 3 days"))
        #expect(small.contains("Total 120 mL (measured only)"))
        #expect(try statistics("pumpingVolume", "2026-03-09", "2026-03-09", side: "left").contains("Total 50 mL (measured only)"))
        #expect(try statistics("pumpingVolume", "2026-03-09", "2026-03-09", side: "right").contains("Total 70 mL (measured only)"))

        #expect(try statistics("bottleVolume", contents: "breastMilk").contains("Total 420 mL (measured only); 140 mL per day;"))
        let large = try statistics("bottleVolume", minimum: 100)
        #expect(large.contains("2 Bottle feeds on 2 of 3 days"))
        #expect(large.contains("Total 240 mL (measured only)"))
        let sleeps = try statistics("sleepAfterBottle")
        #expect(sleeps.contains("- After a 90 mL bottle, average sleep was 40 minutes (2 sleeps)."))
        #expect(sleeps.contains("- After a 120 mL bottle, average sleep was 70 minutes (2 sleeps)."))
        #expect(try statistics("sleepAfterBottle", minimum: 100).contains("per measured session average 1h 10m"))
        #expect(try statistics("sleepAfterBottle", contents: "formula").hasSuffix("No matching Bottle feeds followed by Sleep logged."))

        let share = try session.milk(MilkArguments(startDate: "2026-03-02", endDate: "2026-03-04", projectingDays: nil))
        #expect(share.contains("Bottle volume total: 420 mL for Mar 2 – Mar 4, 2026 (3 days) vs. baseline 480 mL for Mar 2 – Mar 4, 2026 (3 days) (Pumping volume total)."))
        #expect(share.contains("Lower than the baseline by 60 mL (-60 mL).\nRatio 0.88× the baseline (87.5% of it); change -12.5%."))
        let surplus = try session.milk(MilkArguments(startDate: "2026-03-02", endDate: "2026-03-04", projectingDays: 14))
        #expect(surplus.contains("Pumping volume per day: 160 mL for Mar 2 – Mar 4, 2026 (3 days) vs. baseline 140 mL for Mar 2 – Mar 4, 2026 (3 days) (Bottle volume per day)."))
        #expect(surplus.contains("Over 14 days that difference comes to +280 mL"))

        func periods(_ earlier: (String, String), _ later: (String, String), _ statistic: String) throws -> String {
            try session.periods(PeriodComparisonArguments(
                metric: "pumpingVolume", earlierStartDate: earlier.0, earlierEndDate: earlier.1, laterStartDate: later.0, laterEndDate: later.1, statistic: statistic
            ))
        }
        let first = ("2026-03-02", "2026-03-04")
        let second = ("2026-03-06", "2026-03-08")
        let growth = try periods(first, second, "total")
        #expect(growth.contains("Pumping volume total: 600 mL for Mar 6 – Mar 8, 2026 (3 days) vs. baseline 480 mL for Mar 2 – Mar 4, 2026 (3 days)."))
        #expect(growth.contains("Higher than the baseline by 120 mL (+120 mL).\nRatio 1.25× the baseline (125% of it); change +25%."))
        #expect(try periods(second, first, "total").contains("Lower than the baseline by 120 mL (-120 mL).\nRatio 0.80× the baseline (80% of it); change -20%."))
        #expect(try periods(first, second, "average").contains("Pumping volume average per measured session: 200 mL for Mar 6 – Mar 8, 2026 (3 days) vs. baseline 96 mL"))
        #expect(try periods(first, ("2026-03-08", "2026-03-06"), "total") == "startDate 2026-03-08 is after endDate 2026-03-06. Put the earlier date first.")
        #expect(try periods(first, first, "average").contains("Both periods are the same"))

        session.question = "how much did i pump from the left side on march 9?"
        #expect(try statistics("pumpingVolume", "2026-03-09", "2026-03-09", contents: "breastMilk", minimum: 100).contains("Total 50 mL"))
        session.question = "how much did i pump between 7 pm and 7 am?"
        #expect(try statistics("pumpingVolume").contains("Total 150 mL"))
        session.question = "what percent of my pumping was between 7 pm and 7 am?"
        #expect(try statistics("pumpingVolume").contains("Total 480 mL"))
        #expect(try statistics("pumpingVolume", hours: (19, 7)).contains("Total 150 mL"))
        session.question = "how many bottles were at least 4 oz?"
        #expect(try statistics("bottleCount").contains("2 matching sessions"))
        #expect(try statistics("bottleCount", group: "day").contains("By day:"))
        session.question = "how many pumping sessions were 60 ml or less?"
        #expect(try statistics("pumpingVolume", minimum: 60).contains("2 matching sessions"))
        session.question = "how many pumping sessions were over 90 ml?"
        #expect(try statistics("pumpingVolume").contains("2 matching sessions"))
        session.question = "how many pumping sessions were at least 90 ml?"
        #expect(try statistics("pumpingVolume").contains("3 matching sessions"))
        session.question = "compare pumping per day march 2 through march 4 with march 6 through march 8"
        #expect(try periods(second, second, "total").contains("baseline 160 mL"))
        session.question = "if my march 2–4 pace continues, how much more would i pump over 14 days?"
        let projection = try session.milk(MilkArguments(startDate: "2026-03-02", endDate: "2026-03-14", projectingDays: 14))
        #expect(projection.contains("Over 14 days that difference comes to +280 mL"))
    }

    @MainActor
    @Test("Named date ranges resolve years across New Year and keep chronological order either way")
    func namedDateRangesAcrossNewYear() throws {
        let newYearBook = try InsightLog(now: utc(2026, 1, 8, 21))
        for (date, amount) in [
            (utc(2025, 12, 23, 9), 100.0),
            (utc(2025, 12, 30, 9), 150.0),
            (utc(2026, 1, 2, 9), 200.0),
            (utc(2026, 1, 6, 9), 300.0),
        ] {
            try newYearBook.add(.pumping(PumpingSession(.moment(at: date, sides: [.both]), amounts: [.both: Volume(milliliters: amount)])))
        }
        let newYearSession = AskAnalyticsSession(context: AskSessionContext(
            store: newYearBook.log, babyID: newYearBook.baby.id, babyName: "Robin", unitSystem: .metric, calendar: .utc, seedHighlight: nil
        ))
        let decToJanArgs = PeriodComparisonArguments(
            metric: "pumpingVolume",
            earlierStartDate: "2025-12-22", earlierEndDate: "2025-12-28",
            laterStartDate: "2026-01-01", laterEndDate: "2026-01-07",
            statistic: "total"
        )

        newYearSession.question = "compare pumping dec 22 to dec 28 with jan 1 to jan 7"
        let decFirst = try newYearSession.periods(decToJanArgs)
        #expect(decFirst.contains("500 mL for Jan 1 – Jan 7, 2026 (7 days) vs. baseline 100 mL for Dec 22 – Dec 28, 2025 (7 days)"), "\(decFirst)")

        newYearSession.question = "compare pumping jan 1 to jan 7 with dec 22 to dec 28"
        let janFirst = try newYearSession.periods(decToJanArgs)
        #expect(janFirst.contains("500 mL for Jan 1 – Jan 7, 2026 (7 days) vs. baseline 100 mL for Dec 22 – Dec 28, 2025 (7 days)"), "\(janFirst)")

        newYearSession.question = "how much did i pump dec 28 to jan 3?"
        let spanCorrect = try newYearSession.statistics(StatisticsArguments(
            metric: "pumpingVolume", startDate: "2025-12-28", endDate: "2026-01-03",
            minimumSessionsPerDay: nil, groupBy: "none", bottleContents: nil, limits: nil
        ))
        #expect(spanCorrect.contains("Dec 28, 2025 – Jan 3, 2026") && spanCorrect.contains("Total 350 mL"), "\(spanCorrect)")
        let spanSameYear = try newYearSession.statistics(StatisticsArguments(
            metric: "pumpingVolume", startDate: "2026-12-28", endDate: "2026-01-03",
            minimumSessionsPerDay: nil, groupBy: "none", bottleContents: nil, limits: nil
        ))
        #expect(spanSameYear.contains("Dec 28, 2025 – Jan 3, 2026") && spanSameYear.contains("Total 350 mL"), "\(spanSameYear)")

        newYearSession.question = "compare pumping jan 4 to jan 7 with dec 28 to jan 3"
        let spanComparison = try newYearSession.periods(PeriodComparisonArguments(
            metric: "pumpingVolume",
            earlierStartDate: "2025-12-28", earlierEndDate: "2026-01-03",
            laterStartDate: "2026-01-04", laterEndDate: "2026-01-07",
            statistic: "total"
        ))
        #expect(spanComparison.contains("300 mL for Jan 4 – Jan 7, 2026 (4 days) vs. baseline 350 mL for Dec 28, 2025 – Jan 3, 2026 (7 days)"), "\(spanComparison)")

        let sameYearBook = try InsightLog(now: utc(2026, 3, 10, 21))
        for (date, amount) in [(utc(2026, 3, 3, 9), 100.0), (utc(2026, 3, 7, 9), 200.0)] {
            try sameYearBook.add(.pumping(PumpingSession(.moment(at: date, sides: [.both]), amounts: [.both: Volume(milliliters: amount)])))
        }
        let sameYearSession = AskAnalyticsSession(context: AskSessionContext(
            store: sameYearBook.log, babyID: sameYearBook.baby.id, babyName: "Robin", unitSystem: .metric, calendar: .utc, seedHighlight: nil
        ))
        let marchArgs = PeriodComparisonArguments(
            metric: "pumpingVolume",
            earlierStartDate: "2026-03-02", earlierEndDate: "2026-03-04",
            laterStartDate: "2026-03-06", laterEndDate: "2026-03-08",
            statistic: "total"
        )

        sameYearSession.question = "compare pumping march 2 through march 4 with march 6 through march 8"
        let earlierFirst = try sameYearSession.periods(marchArgs)
        #expect(earlierFirst.contains("200 mL for Mar 6 – Mar 8, 2026 (3 days) vs. baseline 100 mL for Mar 2 – Mar 4, 2026 (3 days)"), "\(earlierFirst)")

        sameYearSession.question = "compare pumping march 6 through march 8 with march 2 through march 4"
        let laterFirst = try sameYearSession.periods(marchArgs)
        #expect(laterFirst.contains("200 mL for Mar 6 – Mar 8, 2026 (3 days) vs. baseline 100 mL for Mar 2 – Mar 4, 2026 (3 days)"), "\(laterFirst)")

        try sameYearBook.add(.pumping(PumpingSession(.moment(at: utc(2025, 3, 3, 9), sides: [.both]), amounts: [.both: Volume(milliliters: 50)])))
        sameYearSession.question = "compare pumping march 2 to march 4 last year with march 2 to march 4 this year"
        let lastYear = try sameYearSession.periods(PeriodComparisonArguments(
            metric: "pumpingVolume",
            earlierStartDate: "2025-03-02", earlierEndDate: "2025-03-04",
            laterStartDate: "2026-03-02", laterEndDate: "2026-03-04",
            statistic: "total"
        ))
        #expect(lastYear.contains("100 mL for Mar 2 – Mar 4, 2026 (3 days) vs. baseline 50 mL for Mar 2 – Mar 4, 2025 (3 days)"), "\(lastYear)")
    }

    @MainActor
    @Test("After midnight, Ask can still use the dates of the open Highlight")
    func feedingFollowUp() async throws {
        let book = try AskBottleGapTests.breastfeedsBetweenBottles()
        let seed = try #require(try book.highlight())
        let context = AskSessionContext(store: book.log, babyID: book.baby.id, babyName: "Robin", unitSystem: .metric, calendar: .utc, seedHighlight: seed)
        let evidence = try context.bottleGapEvidence()
        let instructions = AskPrompt.instructions(babyName: "Robin", unitSystem: .metric, today: book.now, calendar: .utc, seedHighlight: seed)
        #expect(instructions.contains(seed.summary))
        #expect(!instructions.contains(evidence))

        book.phone.clock.advance(by: .seconds(24 * 3600))
        #expect(try context.bottleGapEvidence() == evidence)
        #expect(evidence != (try book.log.askBottleGapComparison(for: book.baby.id, calendar: .utc).formattedForTool))

        let session = StubIntelligenceBackend(mode: .available).makeAskSession(context, route: .onDevice)
        let answer = try await session.respond(to: "Is this because we’re doing some feeding windows with just breast feeding?")
        #expect(answer.reply != evidence)
        let health = try await session.respond(to: "Are breast-only windows healthy?")
        #expect(health.reply.contains("pediatrician"))
        let sleep = try await session.respond(to: "What was the longest Sleep?")
        #expect(sleep.reply.contains("longest night"))
    }
}
