import AppIntents
import BabylogCore
import SwiftUI
import WidgetKit

struct GlanceItemEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Activity"
    static let defaultQuery = GlanceItemQuery()
    static let defaults = GlanceItem.defaultItems.map { GlanceItemEntity($0, choices: .builtIn) }

    let item: GlanceItem
    let title: LocalizedStringResource
    let symbol: String

    var id: String { item.storageKey }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: title, image: .init(systemName: symbol))
    }

    init(_ item: GlanceItem, choices: QuickActionChoices) {
        self.item = item
        switch item {
        case .lastFeed:
            title = "Last feed"
            symbol = EntryKind.breastfeed.style.symbol
        case .nextSide:
            title = "Next side"
            symbol = "arrow.left.arrow.right"
        case .action(let action):
            let entity = QuickActionEntity(action, choices: choices)
            title = entity.title
            symbol = entity.symbol
        }
    }
}

struct GlanceItemQuery: EntityQuery {
    @IntentParameterDependency<ChooseBabyIntent>(\.$baby)
    var widget
    @IntentParameterDependency<LargeGlanceIntent>(\.$baby)
    var largeWidget
    @IntentParameterDependency<TimelineIntent>(\.$baby)
    var timelineWidget

    @MainActor
    func entities(for identifiers: [String]) async throws -> [GlanceItemEntity] {
        let choices = try QuickActionChoices.load()
        return identifiers.compactMap(GlanceItem.init(storageKey:)).map { GlanceItemEntity($0, choices: choices) }
    }

    @MainActor
    func suggestedEntities() async throws -> [GlanceItemEntity] {
        let choices = try QuickActionChoices.forWidget(widget?.baby ?? largeWidget?.baby ?? timelineWidget?.baby)
        let items = GlanceItem.builtIn + choices.customAndDoses.map(GlanceItem.action)
        return items.map { GlanceItemEntity($0, choices: choices) }
    }
}

struct GlanceFact: Identifiable {
    enum Value {
        case ago(Date)
        case awake(Date)
        case running(TimerReading)
        case text(Text)
        case none
    }

    let item: GlanceItem
    let style: KindStyle
    let title: Text
    let detail: Text?
    let caption: Text
    let value: Value
    let exact: Text?
    let entry: Entry?
    let add: QuickAction
    let history: [Entry]

    var id: String { item.storageKey }

    init(_ item: GlanceItem, status: BabyStatus) {
        self.item = item
        let feeds: Set<EntryKind> = [.breastfeed, .bottle]
        let entry: Entry?
        let action: QuickAction
        switch item {
        case .lastFeed:
            entry = status.running(.breastfeed) ?? [status.latest[.breastfeed], status.latest[.bottle]].compactMap(\.self).max { $0.startedAt < $1.startedAt }
            action = entry?.payload.quickAction ?? .breastfeed
            history = status.entries { feeds.contains($0.kind) }
        case .nextSide:
            entry = status.running(.breastfeed) ?? status.latest[.breastfeed]
            action = .breastfeed
            history = status.entries { $0.kind == .breastfeed }
        case .action(let chosen):
            entry = status.running(chosen) ?? status.latest[chosen]
            action = chosen
            history = status.entries { $0.payload.quickAction == chosen }
        }
        self.entry = entry
        add = action
        style = status.style(of: action)
        let reading = entry.flatMap { $0.payload.isRunning ? TimerReading($0.payload) : nil }
        let time = entry.map { Text($0.startedAt, format: .dateTime.hour().minute()) }
        let summary = entry.flatMap { status.summary(of: $0).detail }
        var title = Text(style.shortTitle)
        var detail = summary
        var short: Text?
        var exact = time
        var value: Value = reading.map(Value.running) ?? entry.map { .ago($0.startedAt) } ?? .none

        switch (item, entry?.payload) {
        case (.nextSide, _) where reading == nil:
            title = Text("Next side")
            value = status.nextSide.map { .text(Text($0.title)) } ?? .none
            short = nil
        case (_, .sleep(let sleep)?):
            let period = sleep.period(overnight: status.overnight)
            if let end = sleep.end {
                title = Text("Awake")
                value = .awake(end)
                let length = end.timeIntervalSince(sleep.start).minutesText
                detail = period == .nap ? Text("Last nap · \(length)") : Text("Night sleep · \(length)")
                exact = Text("Since \(Text(end, format: .dateTime.hour().minute()))")
            } else {
                title = Text("Asleep")
                detail = period == .nap ? Text("Nap in progress") : Text("Night sleep in progress")
                exact = time.map { Text("Since \($0)") }
            }
        case (_, .breastfeed(let feed)?):
            if let reading {
                short = reading.breast.map { Text("\(Text($0.title)) side") }
                detail = short
            } else {
                let length = feed.timing.timer.flatMap { timer in
                    timer.endedAt.map { Text(timer.elapsed(at: $0).minutesText) }
                } ?? summary
                short = status.nextSide.map { Text("Next \(Text($0.initial))") }
                detail = [length, short].compactMap(\.self).joinedText
            }
        case (_, .pumping?):
            if let breast = reading?.breast {
                detail = breast == .both ? Text("Both sides") : Text("\(Text(breast.title)) side")
            }
        case (_, .bottle(let bottle)?):
            short = bottle.amount.map { Text(status.units.formatted($0)) }
        case (_, .diaper(let diaper)?):
            short = Text(diaper.contents.summary)
        case (_, .dose(let dose)?):
            short = dose.amount.flatMap { amount in status.medications[dose.medicationID].map { Text($0.unit.formatted(amount)) } }
        case (.action(.custom(let id)), let payload) where reading == nil:
            if let category = status.categories[id], let total = status.todayTotal(category) {
                value = .text(Text("\(total) today"))
                detail = entry.map { Text("Last \(compactElapsed(since: $0.startedAt)) ago") }
            } else if case .custom(let custom)? = payload, case .timed(let start, let end?) = custom.timing {
                detail = Text(end.timeIntervalSince(start).minutesText)
            }
        default:
            break
        }
        self.title = title
        self.detail = detail
        self.exact = exact
        self.value = value
        if case .breastfeed = entry?.payload, let short {
            caption = short
        } else {
            caption = short.map { Text("\(title) · \($0)") } ?? title
        }
    }
}

private extension Array where Element == Text {
    var joinedText: Text? {
        guard let first else { return nil }
        return dropFirst().reduce(first) { Text("\($0) · \($1)") }
    }
}

private struct GlanceValueText: View {
    let value: GlanceFact.Value
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        Group {
            switch value {
            case .ago(let date):
                TickingText(
                    text: Text("\(compactElapsed(since: date)) ago"),
                    widest: Text("\(Text(verbatim: "00h 00m")) ago"), alignment: alignment
                )
            case .awake(let date):
                TickingText(text: compactElapsed(since: date), widest: Text(verbatim: "00h 00m"), alignment: alignment)
            case .running(let reading):
                TickingText(text: WidgetClock.running(reading).text, widest: Text(verbatim: "00:00:00"), alignment: alignment)
                    .fontWeight(.semibold)
            case .text(let text): text
            case .none: Text("None yet")
            }
        }
        .monospacedDigit()
        .lineLimit(1)
    }
}

struct HomeGlanceView: View {
    @Environment(\.widgetFamily) private var family
    let status: BabyStatus
    let items: [GlanceItem]
    let timeline: Bool
    let date: Date

    var body: some View {
        let facts = items.map { GlanceFact($0, status: status) }
        VStack(alignment: .leading, spacing: timeline ? 2 : 4) {
            if status.showsName {
                Text(status.baby.name)
                    .font(timeline ? .subheadline.weight(.semibold) : .headline)
                    .foregroundStyle(status.surface.nameColor)
                    .lineLimit(1)
            }
            if family == .systemSmall {
                SmallGlance(facts: facts, status: status)
            } else if timeline {
                GlanceTimeline(facts: facts, status: status, window: GlanceWindow(ending: date), large: family == .systemLarge)
            } else {
                GlanceRows(facts: facts, status: status, large: family == .systemLarge)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct GlanceActionButton: View {
    let fact: GlanceFact
    let status: BabyStatus
    var size: CGFloat = 18

    var body: some View {
        let targetSize = size + 10
        if let stop = WidgetStopButton(entry: fact.entry, status: status, targetSize: targetSize) {
            stop
        } else {
            Link(destination: AppLink.newEntry(fact.add, status.babyID).url) {
                AppIcon("ui-plus", size: size)
                    .foregroundStyle(status.surface == .standard ? fact.style.tint : status.surface.nameColor)
                    .frame(width: targetSize, height: targetSize)
                    .contentShape(.rect)
            }
            .accessibilityLabel(Text("Add \(Text(fact.style.title))"))
        }
    }
}

private struct FactLink<Label: View>: View {
    let fact: GlanceFact
    let status: BabyStatus
    @ViewBuilder var label: Label

    var body: some View {
        let link = fact.entry.map { AppLink.editEntry($0.id, status.babyID) } ?? .newEntry(fact.add, status.babyID)
        Link(destination: link.url) {
            label.contentShape(.rect)
        }
    }
}

private struct SmallGlance: View {
    let facts: [GlanceFact]
    let status: BabyStatus

    var body: some View {
        if facts.count == 1, let fact = facts.first {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    WidgetGlyph(style: fact.style, size: 22)
                    fact.title.font(.headline).lineLimit(1)
                    Spacer(minLength: 0)
                    GlanceActionButton(fact: fact, status: status)
                }
                Spacer(minLength: 0)
                FactLink(fact: fact, status: status) {
                    VStack(alignment: .leading, spacing: 2) {
                        GlanceValueText(value: fact.value).font(.callout)
                        fact.detail.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        fact.exact.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(facts.enumerated()), id: \.element.id) { index, fact in
                    if index > 0 { Divider().opacity(0.5) }
                    HStack(spacing: 5) {
                        WidgetGlyph(style: fact.style, size: 17)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            ViewThatFits(in: .horizontal) {
                                fact.caption.fixedSize()
                                fact.title
                            }
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .accessibilityLabel(fact.caption)
                            GlanceValueText(value: fact.value)
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }
}

private struct GlanceRows: View {
    let facts: [GlanceFact]
    let status: BabyStatus
    let large: Bool

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(facts.enumerated()), id: \.element.id) { index, fact in
                if index > 0 { Divider().opacity(0.5) }
                HStack(spacing: 6) {
                    FactLink(fact: fact, status: status) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                WidgetGlyph(style: fact.style, size: large ? 24 : 21)
                                    .frame(width: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    fact.title.font(large ? .callout.weight(.semibold) : .subheadline.weight(.semibold))
                                    fact.detail.font(.caption).foregroundStyle(.secondary)
                                }
                                .lineLimit(1)
                                Spacer(minLength: 4)
                                VStack(alignment: .trailing, spacing: 1) {
                                    GlanceValueText(value: fact.value, alignment: .trailing)
                                        .font(large ? .subheadline : .footnote)
                                    fact.exact.font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .layoutPriority(1)
                            }
                            if large, facts.count <= 3, let earlier = fact.history.first(where: { $0.id != fact.entry?.id }) {
                                let previous = status.summary(of: earlier)
                                Text("Previous · \(previous.title) · \(dayAndTime(earlier.startedAt))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .padding(.leading, 36)
                            }
                        }
                    }
                    GlanceActionButton(fact: fact, status: status)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
}

private struct GlanceTimeline: View {
    let facts: [GlanceFact]
    let status: BabyStatus
    let window: GlanceWindow
    let large: Bool

    private let labelWidth: CGFloat = 90
    private let glyphWidth: CGFloat = 32
    private let actionWidth: CGFloat = 32
    private let inset: CGFloat = 12

    var body: some View {
        let ticks = window.hours(everyOther: !large)
        let leading = large ? inset : labelWidth + glyphWidth
        let trailing = large ? inset : actionWidth
        VStack(spacing: 2) {
            VStack(spacing: 0) {
                ForEach(facts) { fact in
                    if large {
                        expanded(fact, ticks: ticks)
                    } else {
                        compact(fact)
                    }
                }
            }
            .background {
                if !large {
                    TimelineTicks(window: window, ticks: ticks)
                        .padding(.vertical, 4)
                        .padding(.leading, leading)
                        .padding(.trailing, trailing)
                }
            }
            GeometryReader { proxy in
                ForEach(ticks, id: \.self) { tick in
                    Text(tick, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .position(x: proxy.size.width * window.position(tick), y: proxy.size.height / 2)
                }
            }
            .frame(height: 13)
            .padding(.leading, leading)
            .padding(.trailing, trailing)
            .accessibilityHidden(true)
        }
        .lineLimit(1)
    }

    private func expanded(_ fact: GlanceFact, ticks: [Date]) -> some View {
        let spacious = facts.count <= 3
        return ZStack(alignment: .topTrailing) {
            FactLink(fact: fact, status: status) {
                VStack(alignment: .leading, spacing: spacious ? 7 : 4) {
                    HStack(spacing: 6) {
                        WidgetGlyph(style: fact.style, size: 18)
                        fact.title.font(spacious ? .subheadline.weight(.semibold) : .footnote.weight(.semibold))
                        if !spacious {
                            fact.detail.font(.caption2).foregroundStyle(.secondary).layoutPriority(-1)
                        }
                        Spacer(minLength: 0)
                        GlanceValueText(value: fact.value, alignment: .trailing)
                            .font(spacious ? .subheadline : .footnote)
                            .layoutPriority(1)
                    }
                    .padding(.trailing, actionWidth)
                    .frame(height: 26)
                    if spacious {
                        [fact.exact, fact.detail].compactMap(\.self).joinedText
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 24)
                    }
                    TimelineLane(fact: fact, status: status, window: window)
                        .background {
                            TimelineTicks(window: window, ticks: ticks)
                                .frame(height: 8)
                        }
                        .padding(.horizontal, inset)
                }
            }
            GlanceActionButton(fact: fact, status: status, size: 16)
        }
        .frame(maxHeight: .infinity)
    }

    private func compact(_ fact: GlanceFact) -> some View {
        HStack(spacing: 0) {
            FactLink(fact: fact, status: status) {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        fact.title.font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        GlanceValueText(value: fact.value).font(.footnote)
                    }
                    .frame(width: labelWidth, alignment: .leading)
                    WidgetGlyph(style: fact.style, size: 18)
                        .frame(width: glyphWidth)
                    TimelineLane(fact: fact, status: status, window: window)
                }
            }
            GlanceActionButton(fact: fact, status: status, size: 16)
                .frame(width: actionWidth, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
    }
}

private struct TimelineTicks: View {
    let window: GlanceWindow
    let ticks: [Date]

    var body: some View {
        GeometryReader { proxy in
            ForEach(ticks, id: \.self) { tick in
                Rectangle()
                    .fill(.primary.opacity(0.16))
                    .frame(width: 1)
                    .position(x: proxy.size.width * window.position(tick), y: proxy.size.height / 2)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct TimelineLane: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let fact: GlanceFact
    let status: BabyStatus
    let window: GlanceWindow

    private var marks: [(action: QuickAction, mark: GlanceMark)] {
        if case .awake(let wake) = fact.value {
            return window.awakeMarks(fact.history, lastWake: wake).map { (.sleep, $0) }
        }
        return fact.history.reversed().compactMap { entry in
            window.mark(entry).map { (entry.payload.quickAction, $0) }
        }
    }

    var body: some View {
        let marks = self.marks
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack {
                Rectangle().fill(.primary.opacity(0.19)).frame(height: 2)
                    .frame(maxHeight: .infinity)
                ForEach(Array(marks.enumerated()), id: \.offset) { index, item in
                    let tint = renderingMode == .fullColor ? status.style(of: item.action).tint : Color.primary
                    switch item.mark {
                    case .moment(let date):
                        Circle()
                            .fill(tint.opacity(index == marks.count - 1 ? 1 : 0.6))
                            .frame(width: 10, height: 10)
                            .position(x: width * window.position(date), y: 5)
                    case .span(let start, let end):
                        let from = width * window.position(start)
                        let to = width * window.position(end)
                        Capsule()
                            .fill(tint)
                            .frame(width: max(to - from, 2), height: 9)
                            .position(x: (from + to) / 2, y: 5)
                    }
                }
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}
