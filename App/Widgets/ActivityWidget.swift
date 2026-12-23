import AppIntents
import BabylogCore
import SwiftUI
import WidgetKit

enum WidgetActivity: String, AppEnum {
    case breastfeed
    case pumping
    case sleep
    case diaper
    case bottle
    case custom
    case medication

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"
    static let caseDisplayRepresentations: [WidgetActivity: DisplayRepresentation] = [
        .breastfeed: "Breastfeed",
        .pumping: "Pumping",
        .sleep: "Sleep",
        .diaper: "Diaper change",
        .bottle: "Bottle feed",
        .custom: "Custom activity",
        .medication: "Medication",
    ]
}

/// What a round Lock Screen Diaper widget logs. The Home Screen widget keeps its own `DiaperOption`, so widgets placed
/// before keep the type they were set to.
enum DiaperTypeOption: String, AppEnum {
    case mostRecent
    case wet
    case dirty
    case mixed

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Diaper"
    static let caseDisplayRepresentations: [DiaperTypeOption: DisplayRepresentation] = [
        .mostRecent: "Most recent",
        .wet: "Wet",
        .dirty: "Dirty",
        .mixed: "Mixed",
    ]

    var setting: DiaperSetting {
        switch self {
        case .mostRecent: .mostRecent
        case .wet: .fixed(.wet)
        case .dirty: .fixed(.dirty)
        case .mixed: .fixed(.both)
        }
    }
}

struct ActivityWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose an activity"
    static let description = IntentDescription("The activity this widget starts, stops, or logs, and for which Baby.")

    @Parameter(title: "Activity", default: .breastfeed)
    var activity: WidgetActivity

    @Parameter(title: "Diaper", default: .wet)
    var diaper: DiaperOption

    @Parameter(title: "Diaper", description: "Follows the most recent change unless you choose a fixed type.")
    var diaperType: DiaperTypeOption?

    @Parameter(title: "Amount", description: "Leave empty to log the last Bottle feed's amount.")
    var bottle: BottleAmountEntity?

    /// Saved by widgets placed while Amount offered every volume unit. Read, never shown.
    @Parameter(title: "Amount")
    var bottleAmount: Measurement<UnitVolume>?

    @Parameter(title: "Custom activity")
    var category: CustomCategoryEntity?

    @Parameter(title: "Amount", description: "What one tap logs for an activity that counts something. Leave empty to open the editor.")
    var quantity: Double?

    @Parameter(title: "Medication")
    var medication: MedicationEntity?

    @Parameter(title: "Baby")
    var baby: BabyEntity?

    init() {}

    static var parameterSummary: some ParameterSummary {
        When(\.$activity, .equalTo, .diaper) {
            When(widgetFamily: .equalTo, .accessoryCircular) {
                Summary("\(\.$activity) for \(\.$baby)") { \.$diaperType }
            } otherwise: {
                Summary("\(\.$activity) for \(\.$baby)")
            }
        } otherwise: {
            When(\.$activity, .equalTo, .bottle) {
                Summary("\(\.$activity) for \(\.$baby)") { \.$bottle }
            } otherwise: {
                When(\.$activity, .equalTo, .custom) {
                    Summary("\(\.$activity) \(\.$category) for \(\.$baby)") { \.$quantity }
                } otherwise: {
                    When(\.$activity, .equalTo, .medication) {
                        Summary("\(\.$activity) \(\.$medication) for \(\.$baby)")
                    } otherwise: {
                        Summary("\(\.$activity) for \(\.$baby)")
                    }
                }
            }
        }
    }

    func setting(for family: WidgetFamily) -> ActivityWidgetSetting? {
        switch activity {
        case .breastfeed: .breastfeed
        case .pumping: .pumping
        case .sleep: .sleep
        case .diaper:
            switch family {
            case .accessoryCircular:
                // Existing widgets saved an explicit Dirty or Mixed in the original parameter. Wet was its default.
                .diaper(diaperType?.setting ?? (diaper == .wet ? .mostRecent : .fixed(diaper.contents)))
            default: .diaper(.mostRecent)
            }
        case .bottle: .bottle(amount: BottleAmountEntity.amount(chosen: bottle, saved: bottleAmount))
        case .custom: category.map { .custom(CustomCategoryID(rawValue: $0.id), quantity: quantity) }
        case .medication: medication.map { .dose(MedicationID(rawValue: $0.id)) }
        }
    }
}

/// A Bottle amount in ml or fl oz, shared by every widget that logs one.
struct BottleAmountEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bottle amount"
    static let defaultQuery = BottleAmountQuery()

    let choice: BottleAmountChoice

    var id: String { choice.storageKey }

    var displayRepresentation: DisplayRepresentation {
        switch choice {
        case .mostRecent: DisplayRepresentation(title: "Most recent")
        case .fixed(let amount): DisplayRepresentation(title: "\(amount.unit.displayUnit.number(amount.value)) \(amount.unit.displayUnit.symbol)")
        }
    }

    static func amount(chosen: BottleAmountEntity?, saved: Measurement<UnitVolume>?) -> Volume? {
        BottleAmountChoice.amount(chosen: chosen?.choice, saved: saved.map(BottleAmountChoice.legacyVolume))
    }
}

struct BottleAmountQuery: EntityStringQuery {
    @IntentParameterDependency<SelectBabyIntent>(\.$bottleAmount)
    var logWidget
    @IntentParameterDependency<ActivityWidgetIntent>(\.$bottleAmount)
    var activityWidget

    func entities(for identifiers: [String]) async throws -> [BottleAmountEntity] {
        identifiers.compactMap(BottleAmountChoice.init(storageKey:)).map(BottleAmountEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> IntentItemCollection<BottleAmountEntity> {
        let units = Self.memberUnits()
        var sections = [IntentItemSection(items: [IntentItem(BottleAmountEntity(choice: .mostRecent))])]
        for system in [units, units == .metric ? .imperial : .metric] {
            let choices = BottleAmountChoice.suggested(for: system).filter { $0 != .mostRecent }
            let title: LocalizedStringResource = system == .metric ? "Milliliters" : "Fluid ounces"
            sections.append(IntentItemSection(title, items: choices.map { IntentItem(BottleAmountEntity(choice: $0)) }))
        }
        return IntentItemCollection(sections: sections)
    }

    @MainActor
    func entities(matching string: String) async throws -> IntentItemCollection<BottleAmountEntity> {
        IntentItemCollection(items: BottleAmountChoice.matching(string, units: Self.memberUnits()).map(BottleAmountEntity.init))
    }

    @MainActor
    func defaultResult() async -> BottleAmountEntity? {
        guard let saved = logWidget?.bottleAmount ?? activityWidget?.bottleAmount else { return BottleAmountEntity(choice: .mostRecent) }
        let unit: BottleUnit = saved.unit == .fluidOunces ? .fluidOunces : .milliliters
        guard saved.unit == .fluidOunces || saved.unit == .milliliters || saved.unit == .megaliters,
              let amount = BottleAmount(saved.value, unit) else { return nil }
        return BottleAmountEntity(choice: .fixed(amount))
    }

    @MainActor
    private static func memberUnits() -> UnitSystem {
        let preferences = UnitPreferences(defaults: AppGroup.defaults)
        guard let store = try? BabyLog.forReading() else { return UnitSystem(locale: .current) }
        return preferences.unitSystem(for: store.currentMemberID)
    }
}

struct CustomCategoryEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Custom activity"
    static let defaultQuery = CustomCategoryQuery()

    let id: String
    let name: String
    let symbol: String

    init(_ category: CustomCategory) {
        id = category.id.rawValue
        name = category.name
        symbol = category.symbol
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: symbol))
    }
}

/// Offers the chosen Baby's Family's Custom categories, so the widget never logs one into another Family.
struct CustomCategoryQuery: EntityQuery {
    @IntentParameterDependency<ActivityWidgetIntent>(\.$baby)
    var widget

    @MainActor
    func entities(for identifiers: [String]) async throws -> [CustomCategoryEntity] {
        let store = try BabyLog.forReading()
        return try identifiers.compactMap { try store.customCategory(CustomCategoryID(rawValue: $0)) }.map(CustomCategoryEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [CustomCategoryEntity] {
        let store = try BabyLog.forReading()
        return try store.widgetFamilies(for: widget?.baby).flatMap { try store.customCategories(in: $0) }.map(CustomCategoryEntity.init)
    }
}

struct MedicationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Medication"
    static let defaultQuery = MedicationQuery()

    let id: String
    let name: String
    let symbol: String

    init(_ medication: Medication) {
        id = medication.id.rawValue
        name = medication.name
        symbol = medication.style.symbol
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: symbol))
    }
}

/// Offers the chosen Baby's Family's Medications that aren't Archived.
struct MedicationQuery: EntityQuery {
    @IntentParameterDependency<ActivityWidgetIntent>(\.$baby)
    var widget

    @MainActor
    func entities(for identifiers: [String]) async throws -> [MedicationEntity] {
        let store = try BabyLog.forReading()
        return try identifiers.compactMap { try store.medication(MedicationID(rawValue: $0)) }.map(MedicationEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [MedicationEntity] {
        let store = try BabyLog.forReading()
        return try store.widgetFamilies(for: widget?.baby).flatMap { try store.medications(in: $0) }.map(MedicationEntity.init)
    }
}

private extension BabyLog {
    func widgetFamilies(for chosen: BabyEntity?) throws -> [FamilyID] {
        if let baby = try widgetBaby(chosen) { return [baby.familyID] }
        return []
    }
}

/// A resolved One activity widget, with what it needs to draw.
struct ActivityFace {
    let state: ActivityWidgetState
    let status: BabyStatus

    var baby: BabyEntity { BabyEntity(id: state.babyID.rawValue, name: state.babyName) }
    var units: UnitSystem { status.units }

    var loggedEntryID: EntryID? { status.flash(state, command: state.command) }

    func flash(_ command: WidgetCommand) -> EntryID? { status.flash(state, command: command) }

    func intent(_ command: WidgetCommand) -> WidgetCommandIntent {
        WidgetCommandIntent(command, latestEntryID: state.latestEntryID, baby: baby)
    }

    var latest: Entry? {
        guard let id = state.latestEntryID else { return nil }
        return status.running.first { $0.id == id } ?? status.latest[state.action].flatMap { $0.id == id ? $0 : nil }
    }

    var style: KindStyle {
        switch state.subject {
        case .custom(let category, _):
            KindStyle(title: "\(category.name)", symbol: category.symbol, iconAsset: category.iconAsset, tint: EntryKind.custom.style.tint)
        case .dose(let medication, _): medication.style
        case .breastfeed, .pumping, .sleep, .diaper, .bottle: state.action.kind.style
        }
    }

    var amount: String? {
        switch state.subject {
        case .bottle(let volume?): units.formatted(volume)
        case .custom(let category, let quantity?): category.formatted(quantity)
        case .dose(let medication, let amount?): medication.unit.formatted(amount)
        default: nil
        }
    }

    var title: Text {
        switch (state.subject, state.clock) {
        case (.breastfeed(let side?), .running): Text(side.title)
        case (.breastfeed(let side?), _): Text("Next \(Text(side.initial))")
        case (.sleep, .running): Text("Asleep")
        case (.sleep, .since): Text("Awake")
        case (.bottle, _): Text(amount ?? String(localized: style.shortTitle))
        case (.breastfeed(nil), _): Text("Feed")
        default: Text(style.shortTitle)
        }
    }

    func label(_ command: WidgetCommand) -> Text {
        switch command {
        case .startSide(let breast): Text("Start Breastfeed on the \(Text(breast.title)) Side")
        case .switchSide(let breast): Text("Switch to the \(Text(breast.title)) Side")
        case .start: Text("Start \(Text(style.title))")
        case .end(let kind) where kind.keepsStoppedControls: Text("Pause \(Text(style.title))")
        case .end: Text("End \(Text(style.title))")
        case .log(.diaper(let contents)): Text("Log a \(Text(contents.title)) Diaper change")
        case .log(.bottle): Text("Log a \(amount ?? "") Bottle feed")
        case .log: if let amount { Text("Log \(amount) of \(Text(style.title))") } else { Text("Log \(Text(style.title))") }
        case .openEditor: Text("New \(Text(style.title))")
        }
    }
}

enum ActivityWidgetContent {
    case ready(ActivityFace)
    case noBaby
    /// The chosen Baby, Custom activity, or Medication is gone, or none is chosen yet.
    case unavailable
}

struct ActivityEntry: TimelineEntry {
    let date: Date
    let content: ActivityWidgetContent
}

struct ActivityProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ActivityEntry {
        ActivityEntry(date: .now, content: .ready(.preview(.sleep)))
    }

    func snapshot(for configuration: ActivityWidgetIntent, in context: Context) async -> ActivityEntry {
        let content = context.isPreview ? .ready(.preview(configuration.activity)) : await content(for: configuration, family: context.family)
        return ActivityEntry(date: .now, content: content)
    }

    func timeline(for configuration: ActivityWidgetIntent, in context: Context) async -> Timeline<ActivityEntry> {
        let entry = ActivityEntry(date: .now, content: await content(for: configuration, family: context.family))
        var entries = [entry]
        if case .ready(let face) = entry.content, let logged = face.status.logged, logged.entry == face.state.latestEntryID {
            var status = face.status
            status.logged = nil
            entries.append(ActivityEntry(date: logged.hideCheckmark(after: entry.date), content: .ready(ActivityFace(state: face.state, status: status))))
        }
        var refresh = BabyStatusEntry.midnight(after: entry.date)
        if context.family == .systemSmall, case .ready(let face) = entry.content, case .since(let since) = face.state.clock,
           let boundary = WidgetClock.nextDayBoundary(after: entry.date, for: [since]) {
            refresh = min(refresh, boundary)
        }
        return Timeline(entries: entries, policy: .after(refresh))
    }

    @MainActor
    private func content(for configuration: ActivityWidgetIntent, family: WidgetFamily) -> ActivityWidgetContent {
        do {
            let store = try BabyLog.forReading()
            guard let baby = try store.widgetBaby(configuration.baby) else { return configuration.baby == nil ? .noBaby : .unavailable }
            guard let setting = configuration.setting(for: family) else { return .unavailable }
            let state = try store.activityWidget(setting, for: baby.id)
            return .ready(ActivityFace(state: state, status: try BabyStatus.load(baby, from: store)))
        } catch WidgetError.unavailable {
            return .unavailable
        } catch {
            return .noBaby
        }
    }
}

struct ActivityWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "activity", intent: ActivityWidgetIntent.self, provider: ActivityProvider()) { entry in
            ActivityWidgetView(entry: entry)
                .environment(\.iconStyle, IconStyle.current())
        }
        .configurationDisplayName("One activity")
        .description("Start or stop a timer, or log a Diaper change, Bottle feed, Custom activity, or Medication, in one tap.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

private struct ActivityWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ActivityEntry

    var body: some View {
        switch entry.content {
        case .ready(let face):
            switch family {
            case .accessoryCircular: CircularActivity(face: face).containerBackground(.clear, for: .widget)
            case .accessoryRectangular: RectangularActivity(face: face).containerBackground(.clear, for: .widget)
            default: SmallActivity(face: face).widgetSurface(face.status.surface, art: true)
            }
        case .noBaby:
            NoBabyText()
                .containerBackground(Color(.secondarySystemGroupedBackground), for: .widget)
        case .unavailable:
            Text("Choose in Edit Widget")
                .font(.caption)
                .multilineTextAlignment(.center)
                .containerBackground(Color(.secondarySystemGroupedBackground), for: .widget)
        }
    }
}

/// The whole round widget is one button.
private struct CircularActivity: View {
    let face: ActivityFace

    var body: some View {
        Button(intent: face.intent(face.state.command)) {
            content
                .flashesLog(face.loggedEntryID)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(face.label(face.state.command))
        .accessibilityValue(Text("\(face.state.babyName), \(face.state.clock.text)"))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .widgetAccentable()
    }

    private func glyph(_ size: CGFloat) -> KindIcon {
        KindIcon(asset: face.style.iconAsset, symbol: face.style.symbol, size: size)
    }

    @ViewBuilder
    private var content: some View {
        switch (face.state.subject, face.state.clock) {
        case (_, .running(let reading)):
            let stopIcon = if case .end(let kind) = face.state.command, kind.keepsStoppedControls { "ui-pause" } else { "ui-stop" }
            VStack(spacing: 2) {
                HStack(spacing: 3) {
                    glyph(face.state.subject.isNamed ? 17 : 22)
                    AppIcon(stopIcon, size: 11)
                }
                if face.state.subject.isNamed {
                    Text(face.style.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                ElapsedText(reading: reading)
                    .font(.caption2.monospacedDigit())
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 6)
            }
        case (.breastfeed(let side?), _):
            VStack(spacing: 1) {
                glyph(24)
                Text("Next \(Text(side.initial))")
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        case (.diaper(let contents), _):
            glyph(38)
                .overlay(alignment: .bottomTrailing) {
                    ZStack {
                        Circle().blendMode(.destinationOut)
                        DiaperGlyph(state: .init(contents), monochrome: .primary)
                            .frame(width: 17, height: 17)
                    }
                    .frame(width: 20, height: 20)
                    .offset(x: 6, y: 4)
                }
                .compositingGroup()
        case (.bottle, _), (.custom, _), (.dose, _):
            VStack(spacing: 1) {
                glyph(face.amount == nil && !face.state.subject.isNamed ? 32 : 20)
                if face.state.subject.isNamed {
                    Text(face.style.title)
                        .font(.caption2.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(face.amount == nil ? 2 : 1)
                        .minimumScaleFactor(0.6)
                }
                if let amount = face.amount {
                    Text(amount)
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .padding(.horizontal, 6)
        default:
            glyph(32)
        }
    }
}

private struct RectangularActivity: View {
    let face: ActivityFace

    var body: some View {
        if case .diaper = face.state.subject {
            diaper
        } else {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        KindIcon(asset: face.style.iconAsset, symbol: face.style.symbol, size: 14)
                        face.title
                    }
                    .font(.footnote.weight(.semibold))
                    if face.state.subject.isNamed, let amount = face.amount {
                        Text(amount).font(.footnote.weight(.medium))
                        Text("\(face.state.babyName) · \(face.state.clock.text)")
                            .foregroundStyle(.secondary)
                    } else {
                        face.state.clock.text.monospacedDigit()
                        Text(face.state.babyName).foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                controls
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .widgetAccentable()
        }
    }

    @ViewBuilder
    private var controls: some View {
        if case .breastfeed = face.state.subject {
            HStack(spacing: 4) {
                side(.left)
                side(.right)
            }
        } else {
            ControlButton(face: face, command: face.state.command, flashes: true) {
                switch face.state.command {
                case .end(let kind) where kind.keepsStoppedControls: AppIcon("ui-pause", size: 16)
                case .end: AppIcon("ui-stop", size: 18)
                case .start, .startSide, .switchSide: AppIcon("ui-play", size: 18)
                case .log, .openEditor: AppIcon("ui-plus", size: 20)
                }
            }
        }
    }

    private func side(_ breast: Breast) -> some View {
        let command = face.state.sideCommand(breast)
        return ControlButton(face: face, command: command, flashes: false) {
            HStack(spacing: 1) {
                Text(breast.initial).font(.subheadline.weight(.bold))
                AppIcon(command == .end(.side) ? "ui-pause" : "ui-play", size: 13)
            }
        }
    }

    private var diaper: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                KindIcon(asset: face.style.iconAsset, symbol: face.style.symbol, size: 15)
                Text(face.state.babyName).fontWeight(.semibold)
                Spacer(minLength: 4)
                face.state.clock.text.monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            HStack(spacing: 6) {
                ForEach(DiaperContents.widgetOrder, id: \.self) { contents in
                    ControlButton(face: face, command: .log(.diaper(contents)), flashes: face.state.subject == .diaper(contents), shape: .diaper) {
                        DiaperGlyph(state: DiaperGlyph.State(contents), monochrome: .primary)
                            .frame(width: 22, height: 22)
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .widgetAccentable()
    }
}

private struct SmallActivity: View {
    let face: ActivityFace

    private var state: ActivityWidgetState { face.state }
    private var tint: Color { face.style.tint }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            summary
            actions
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 7) {
            WidgetGlyph(style: face.style, size: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(face.style.shortTitle)
                    .font(.system(.callout, weight: .semibold))
                if face.status.showsName {
                    Text(state.babyName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(face.status.surface.nameColor)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.56)
        }
    }

    @ViewBuilder
    private var summary: some View {
        let content = VStack(alignment: .leading, spacing: 1) {
            mainText
                .font(state.clock.isRunning ? .title3.weight(.semibold).monospacedDigit() : .callout.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            detailText
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(.rect)
        if let latest = face.latest {
            Link(destination: AppLink.editEntry(latest.id, state.babyID).url) { content }
        } else {
            content
        }
    }

    private var mainText: Text {
        switch (state.subject, state.clock) {
        case (_, .running(let reading)): return WidgetClock.running(reading).text
        case (.sleep, .since(let end)):
            return Text("\(compactElapsed(since: end)) awake")
        case (_, .since(let date)): return Text("\(compactElapsed(since: date)) ago")
        case (_, .none): return Text("None yet")
        }
    }

    private var detailText: Text {
        let latest = face.latest
        switch (state.subject, state.clock) {
        case (.breastfeed(let side?), .running):
            return Text("\(Text(side.title)) side")
        case (.breastfeed(let side?), _):
            return Text("Next \(Text(side.initial))")
        case (.sleep, .running):
            return latest.map { Text("Asleep since \(Text($0.startedAt, format: .dateTime.hour().minute()))") } ?? Text("Asleep")
        case (.pumping, .running(let reading)):
            guard let breast = reading.breast, breast != .both else { return Text("Both sides") }
            return Text("\(Text(breast.title)) side")
        case (.custom, .running):
            return Text("In progress")
        case (_, .none):
            return Text(face.style.title)
        default:
            break
        }
        guard let latest else { return Text("") }
        switch (state.subject, latest.payload) {
        case (.sleep, .sleep(let sleep)):
            guard let end = sleep.end else { return Text(sleep.period(overnight: face.status.overnight).title) }
            let length = end.timeIntervalSince(sleep.start).minutesText
            return switch sleep.period(overnight: face.status.overnight) {
            case .nap: Text("Last nap · \(length)")
            case .night: Text("Night sleep · \(length)")
            }
        case (.pumping, .pumping(let pumping)):
            return face.status.pumpingDetail(pumping) ?? Text("")
        case (.diaper, .diaper(let diaper)):
            return Text(diaper.contents.summary)
        case (.bottle, .bottle(let bottle)):
            return face.status.bottleDetail(bottle) ?? dayAndTime(latest.startedAt)
        case (.custom(let category, _), .custom(let custom)):
            if let total = face.status.todayTotal(category) { return Text("\(total) today") }
            if case .timed(let start, let end?) = custom.timing { return Text("Last time · \(end.timeIntervalSince(start).minutesText)") }
            return dayAndTime(latest.startedAt)
        default:
            return dayAndTime(latest.startedAt)
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch state.subject {
        case .breastfeed:
            HStack(spacing: 7) {
                side(.left)
                side(.right)
            }
        case .diaper:
            HStack(spacing: 5) {
                ForEach(DiaperContents.widgetOrder, id: \.self) { contents in
                    let command = WidgetCommand.log(.diaper(contents))
                    Button(intent: face.intent(command)) {
                        DiaperGlyph(state: DiaperGlyph.State(contents))
                            .frame(width: 23, height: 23)
                            .flashesLog(face.flash(command))
                            .frame(maxWidth: .infinity, minHeight: 41)
                            .widgetPad(tint, solid: false, cornerRadius: 15)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(face.label(command))
                }
            }
        default:
            button(state.command, solid: true) { commandTitle }
        }
    }

    private func side(_ breast: Breast) -> some View {
        let command = state.sideCommand(breast)
        let suggested: Bool = switch (state.subject, state.clock) {
        case (.breastfeed(let side), .running): side == breast
        case (.breastfeed(let side), _): side == breast || (side == nil && breast == .left)
        default: false
        }
        let icon = switch command {
        case .end: "ui-pause"
        case .switchSide: "ui-arrow-left-right"
        default: "ui-play"
        }
        return button(command, solid: suggested) {
            HStack(spacing: 4) {
                AppIcon(icon, size: 13)
                Text(breast.initial)
            }
        }
    }

    private func button(_ command: WidgetCommand, solid: Bool, @ViewBuilder label: () -> some View) -> some View {
        Button(intent: face.intent(command)) {
            label()
                .font(.system(.subheadline, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6)
                .flashesLog(face.flash(command))
                .foregroundStyle(solid ? Color.white : tint)
                .frame(maxWidth: .infinity, minHeight: 41)
                .widgetPad(tint, solid: solid, cornerRadius: 21)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(face.label(command))
    }

    private var commandTitle: some View {
        HStack(spacing: 5) {
            switch state.command {
            case .end(let kind) where kind.keepsStoppedControls:
                AppIcon("ui-pause", size: 14)
                Text("Pause")
            case .end:
                AppIcon("ui-stop", size: 14)
                Text("Stop")
            case .start, .startSide, .switchSide:
                AppIcon("ui-play", size: 14)
                Text("Start")
            case .log:
                AppIcon("ui-plus", size: 14)
                if let amount = face.amount { Text("Log \(amount)") } else { Text("Log") }
            case .openEditor:
                AppIcon("ui-plus", size: 14)
                Text("Add")
            }
        }
    }
}

/// A Lock Screen control about the size of a fingertip, on the system's accessory background.
private struct ControlButton<Label: View>: View {
    let face: ActivityFace
    let command: WidgetCommand
    /// Whether this button shows the checkmark when the widget's last log came from it.
    let flashes: Bool
    var shape: ControlShape = .circle
    @ViewBuilder var label: Label

    enum ControlShape {
        case circle
        case diaper
    }

    var body: some View {
        Button(intent: face.intent(command)) {
            sized(label.flashesLog(flashes ? face.loggedEntryID : nil))
                .background(.primary.opacity(0.16), in: .capsule)
                .overlay {
                    if command == .end(.side) {
                        Capsule().strokeBorder(.primary, lineWidth: 1.5)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(face.label(command))
        .accessibilityValue(Text(face.state.babyName))
    }

    @ViewBuilder
    private func sized(_ content: some View) -> some View {
        switch shape {
        case .circle: content.frame(width: 44, height: 44)
        case .diaper: content.frame(maxWidth: .infinity).frame(height: 42)
        }
    }
}

private extension ActivityWidgetState.Subject {
    /// Custom activities and Medications show their name, since a glyph alone doesn't say which one.
    var isNamed: Bool {
        switch self {
        case .custom, .dose: true
        case .breastfeed, .pumping, .sleep, .diaper, .bottle: false
        }
    }
}

extension DiaperContents {
    /// The Diaper buttons on the rectangular Lock Screen widget, in the order parents read them.
    static let widgetOrder: [DiaperContents] = [.wet, .dirty, .both]
}

extension ActivityFace {
    /// A made-up Baby for the widget gallery.
    static func preview(_ activity: WidgetActivity) -> ActivityFace {
        let status = BabyStatus.preview
        let family = FamilyID()
        let action: QuickAction
        var state: ActivityWidgetState
        switch activity {
        case .breastfeed: action = .breastfeed
        case .pumping: action = .pumping
        case .sleep: action = .sleep
        case .diaper: action = .diaper
        case .bottle: action = .bottle
        case .custom, .medication: action = .diaper
        }
        state = status.activities[action] ?? ActivityWidgetState(
            babyID: status.babyID, babyName: status.baby.name, subject: .sleep, clock: .none, command: .start(.sleep), latestEntryID: nil
        )
        state.latestEntryID = status.latest[action]?.id
        switch activity {
        case .custom:
            let category = CustomCategory(familyID: family, name: String(localized: "Tummy time"), mode: .timed)
            state.subject = .custom(category, quantity: nil)
            state.command = .start(.custom(category.id))
            state.clock = .none
        case .medication:
            let medication = Medication(familyID: family, name: String(localized: "Vitamin D"), unit: .drops)
            state.subject = .dose(medication, amount: 1)
            state.command = .log(.dose(medication.id, amount: 1))
            state.clock = .none
        case .breastfeed, .pumping, .sleep, .diaper, .bottle:
            break
        }
        return ActivityFace(state: state, status: status)
    }
}

#Preview(as: .systemSmall) {
    ActivityWidget()
} timeline: {
    ActivityEntry(date: .now, content: .ready(.preview(.breastfeed)))
    ActivityEntry(date: .now, content: .ready(.preview(.diaper)))
    ActivityEntry(date: .now, content: .ready(.preview(.sleep)))
}

#Preview(as: .accessoryRectangular) {
    ActivityWidget()
} timeline: {
    ActivityEntry(date: .now, content: .ready(.preview(.breastfeed)))
    ActivityEntry(date: .now, content: .ready(.preview(.diaper)))
}
