import AppIntents
import BabylogCore
import SwiftUI
import WidgetKit

struct BabyStatus {
    var baby: BabyEntity
    var babyCount: Int
    var surface: WidgetSurface
    /// Running Timed entries, Custom ones included, oldest first.
    var running: [Entry]
    var latest: [QuickAction: Entry]
    var nextSide: Breast?
    /// Finished Entries grouped by day, newest first. Running timers show apart from the log.
    var days: [DayEntries]
    var units: UnitSystem
    var quickActions: [QuickAction] = QuickAction.defaultSet
    var categories: [CustomCategoryID: CustomCategory]
    var medications: [MedicationID: Medication]
    var overnight: OvernightWindow
    var activities: [QuickAction: ActivityWidgetState] = [:]
    var logged: WidgetLogReceipt?

    var babyID: BabyID { BabyID(rawValue: baby.id) }

    var showsName: Bool { babyCount > 1 }

    var liveMedications: [Medication] {
        medications.values.filter { !$0.isArchived }
    }

    var liveCategories: [CustomCategory] {
        categories.values.filter { $0.deletedAt == nil }
    }

    func running(_ action: QuickAction) -> Entry? {
        running.first { $0.payload.quickAction == action }
    }

    func flash(_ state: ActivityWidgetState, command: WidgetCommand) -> EntryID? {
        guard let logged, logged.command == command.storageKey, logged.entry == state.latestEntryID else { return nil }
        return logged.entry
    }

    func entries(where matches: (Entry) -> Bool) -> [Entry] {
        (running + days.flatMap(\.entries)).filter(matches).sorted { $0.startedAt > $1.startedAt }
    }

    func style(of action: QuickAction) -> KindStyle {
        switch action {
        case .custom(let id):
            guard let category = categories[id] else { return action.kind.style }
            return KindStyle(title: "\(category.name)", symbol: category.symbol, iconAsset: category.iconAsset, tint: EntryKind.custom.style.tint)
        case .dose(let id):
            guard let medication = medications[id] else { return action.kind.style }
            return medication.style
        case .breastfeed, .bottle, .diaper, .pumping, .sleep, .measurement, .note:
            return action.kind.style
        }
    }

    @MainActor
    static func load(_ baby: Baby, from store: BabyLog) throws -> BabyStatus {
        let latest = try EntryKind.allCases.flatMap { kind -> [Entry] in
            if kind == .custom || kind == .dose { return try store.entries(for: baby.id, kind: kind) }
            return try store.latestEntry(for: baby.id, kind: kind).map { [$0] } ?? []
        }
        let days = try store.recentDays(for: baby.id)
        let medications = try store.medications(in: baby.familyID, includeArchived: true)
        return BabyStatus(
            baby: BabyEntity(baby),
            babyCount: try store.babies(in: baby.familyID).count,
            surface: WidgetSurface(OutfitCloset.shared(), baby: baby.id),
            running: try store.runningEntries(for: baby.id).sorted { $0.startedAt < $1.startedAt },
            latest: Dictionary(latest.map { ($0.payload.quickAction, $0) }) { first, _ in first },
            nextSide: try store.nextSide(for: baby.id),
            days: days,
            units: UnitPreferences(defaults: AppGroup.defaults).unitSystem(for: store.currentMemberID),
            quickActions: QuickActionPreferences(defaults: AppGroup.defaults).arrangement(for: store.currentMemberID).actions,
            categories: Dictionary(try store.customCategories(in: baby.familyID).map { ($0.id, $0) }) { first, _ in first },
            medications: Dictionary(medications.map { ($0.id, $0) }) { first, _ in first },
            overnight: try store.family(baby.familyID)?.settings.overnight ?? .default,
            logged: WidgetLogReceipt.current(at: .now)
        )
    }

    @MainActor
    static func load(_ chosen: BabyEntity?) -> BabyStatus? {
        do {
            let store = try BabyLog.forReading()
            guard let baby = try store.widgetBaby(chosen) else { return nil }
            return try load(baby, from: store)
        } catch {
            return nil
        }
    }

    /// A made-up Baby for the widget gallery.
    static var preview: BabyStatus {
        let now = Date.now
        let baby = BabyID()
        func entry(_ payload: EntryPayload) -> Entry {
            Entry(babyID: baby, payload: payload, loggedBy: MemberID(), lastEditedBy: MemberID(), createdAt: now)
        }
        let minutes = { (count: Double) in now.addingTimeInterval(-count * 60) }
        let finished = [
            entry(.diaper(DiaperChange(at: minutes(35), contents: .wet))),
            entry(.bottle(BottleFeed(at: minutes(95), amount: Volume(milliliters: 120), contents: .formula))),
            entry(.sleep(Sleep(start: minutes(150), end: minutes(105)))),
            entry(.breastfeed(Breastfeed(
                sides: [Side(breast: .left, start: minutes(260), end: minutes(248)), Side(breast: .right, start: minutes(248), end: minutes(240))],
                endedAt: minutes(240)
            ))),
            entry(.diaper(DiaperChange(at: minutes(300), contents: .both))),
        ]
        let latest = Dictionary(finished.map { ($0.payload.quickAction, $0) }) { first, _ in first }
        return BabyStatus(
            baby: BabyEntity(id: baby.rawValue, name: String(localized: "Robin")),
            babyCount: 1,
            surface: WidgetSurface(OutfitCloset.shared(), baby: baby),
            running: [],
            latest: latest,
            nextSide: .left,
            days: [DayEntries(day: Calendar.current.startOfDay(for: now), entries: finished)],
            units: .metric,
            categories: [:],
            medications: [:],
            overnight: .default,
            activities: [
                .breastfeed: ActivityWidgetState(
                    babyID: baby, babyName: "Robin", subject: .breastfeed(side: .left), clock: WidgetClock(latest[.breastfeed]),
                    command: .startSide(.left), latestEntryID: nil
                ),
                .bottle: ActivityWidgetState(
                    babyID: baby, babyName: "Robin", subject: .bottle(Volume(milliliters: 120)), clock: WidgetClock(latest[.bottle]),
                    command: .log(.bottle(Volume(milliliters: 120))), latestEntryID: nil
                ),
                .diaper: ActivityWidgetState(
                    babyID: baby, babyName: "Robin", subject: .diaper(.wet), clock: WidgetClock(latest[.diaper]),
                    command: .log(.diaper(.wet)), latestEntryID: nil
                ),
                .sleep: ActivityWidgetState(
                    babyID: baby, babyName: "Robin", subject: .sleep, clock: WidgetClock(latest[.sleep]), command: .start(.sleep), latestEntryID: nil
                ),
                .pumping: ActivityWidgetState(
                    babyID: baby, babyName: "Robin", subject: .pumping, clock: .none, command: .start(.pumping), latestEntryID: nil
                ),
            ]
        )
    }
}

struct BabyStatusEntry: TimelineEntry {
    let date: Date
    let status: BabyStatus?
    var times = LogTimes.clock
    var hasSelection = false

    var timeline: Timeline<BabyStatusEntry> {
        Timeline(entries: [self], policy: .after(Self.midnight(after: date)))
    }

    static func midnight(after date: Date) -> Date {
        Calendar.current.dateInterval(of: .day, for: date)!.end
    }
}

struct BabyStatusProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BabyStatusEntry {
        BabyStatusEntry(date: .now, status: .preview)
    }

    func snapshot(for configuration: ChooseBabyIntent, in context: Context) async -> BabyStatusEntry {
        context.isPreview ? placeholder(in: context) : await load(configuration)
    }

    func timeline(for configuration: ChooseBabyIntent, in context: Context) async -> Timeline<BabyStatusEntry> {
        await load(configuration).timeline
    }

    @MainActor
    private func load(_ configuration: ChooseBabyIntent) -> BabyStatusEntry {
        BabyStatusEntry(date: .now, status: BabyStatus.load(configuration.baby), times: configuration.times, hasSelection: configuration.baby != nil)
    }
}

extension BabyEntity {
    init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

struct ElapsedText: View {
    let reading: TimerReading

    var body: some View {
        WidgetClock.running(reading).text
    }
}

extension WidgetClock {
    /// Ticks on its own, so the widget needn't redraw for it.
    var text: Text {
        switch self {
        case .running(let reading):
            if let start = reading.totalStart {
                Text(timerInterval: start...Date.distantFuture, countsDown: false)
            } else {
                Text(Duration.seconds(reading.finished).formatted(.time(pattern: .minuteSecond)))
            }
        case .since(let date): Text(.currentDate, format: .offset(to: date, allowedFields: [.day, .hour, .minute], sign: .never))
        case .none: Text("None yet")
        }
    }
}

extension BabyStatus {
    /// The title and detail a log row shows for an Entry, in the app's words.
    func summary(of entry: Entry) -> (title: Text, detail: Text?) {
        switch entry.payload {
        case .diaper(let diaper):
            (Text(entry.kind.style.title), Text(diaper.contents.summary))
        case .breastfeed(let breastfeed):
            (Text(entry.kind.style.title), sidesSummary(breastfeed.timing))
        case .bottle(let bottle):
            (Text(entry.kind.style.title), bottleDetail(bottle))
        case .pumping(let pumping):
            (Text(entry.kind.style.title), pumpingDetail(pumping))
        case .sleep(let sleep):
            (Text(sleep.period(overnight: overnight).title), sleep.end.map { Text($0.timeIntervalSince(sleep.start).minutesText) })
        case .measurement(let measurement):
            (Text(measurement.kind.title), Text(units.formatted(measurement)))
        case .custom(let custom):
            customSummary(custom)
        case .dose(let dose):
            doseSummary(dose)
        case .note:
            (Text(entry.kind.style.title), entry.notes.isEmpty ? nil : Text(entry.notes))
        }
    }

    func bottleDetail(_ bottle: BottleFeed) -> Text? {
        joined([bottle.amount.map(units.formatted), bottle.contents.map { String(localized: $0.title) }])
    }

    func pumpingDetail(_ pumping: PumpingSession) -> Text? {
        let length = pumping.timing.timer.map { $0.elapsed(at: $0.endedAt ?? .now).minutesText }
        let total = pumping.amounts.values.reduce(0) { $0 + $1.milliliters }
        let amount = total > 0 ? units.formatted(Volume(milliliters: total)) : nil
        return joined([length, amount]) ?? sidesSummary(pumping.timing)
    }

    private func customSummary(_ custom: CustomEntry) -> (title: Text, detail: Text?) {
        let category = categories[custom.categoryID]
        let title = category.map { Text($0.name) } ?? Text(EntryKind.custom.style.title)
        var length: String?
        if case .timed(let start, let end?) = custom.timing { length = end.timeIntervalSince(start).minutesText }
        let value = custom.value.map { category?.formatted($0) ?? $0.formatted() }
        return (title, joined([value, length]))
    }

    private func doseSummary(_ dose: Dose) -> (title: Text, detail: Text?) {
        guard let medication = medications[dose.medicationID] else { return (Text(EntryKind.dose.style.title), nil) }
        return (Text(medication.name), dose.amount.map { Text(medication.unit.formatted($0)) })
    }

    private func joined(_ parts: [String?]) -> Text? {
        let parts = parts.compactMap(\.self)
        return parts.isEmpty ? nil : Text(parts.joined(separator: " · "))
    }

    func todayTotal(_ category: CustomCategory) -> String? {
        guard category.tracksNumber, let today = days.first(where: { Calendar.current.isDateInToday($0.day) }) else { return nil }
        let values = today.entries.compactMap { entry -> Double? in
            guard case .custom(let custom) = entry.payload, custom.categoryID == category.id else { return nil }
            return custom.value
        }
        return values.isEmpty ? nil : category.formatted(values.reduce(0, +))
    }
}
