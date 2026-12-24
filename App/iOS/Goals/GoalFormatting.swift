import BabylogCore
import SwiftUI

/// How a Goal's canonical values read in the Member's units.
struct GoalValueFormat {
    let unitKind: GoalUnitKind
    let unitSystem: UnitSystem
    var category: CustomCategory?

    init(unitKind: GoalUnitKind, unitSystem: UnitSystem, category: CustomCategory? = nil) {
        self.unitKind = unitKind
        self.unitSystem = unitSystem
        self.category = category
    }

    init(goal: Goal, unitSystem: UnitSystem, categories: [CustomCategory]) {
        self.init(unitKind: goal.metric.unitKind, unitSystem: unitSystem, category: goal.subject.category(in: categories))
    }

    func callAsFunction(_ value: Double) -> String {
        switch unitKind {
        case .count: Self.number(value)
        case .duration: Self.duration(value)
        case .volume: unitSystem.formatted(Volume(milliliters: value))
        case .customNumber: category?.formatted(value) ?? Self.number(value)
        }
    }

    /// The bare number, for a value whose unit is shown once beside it, as in `3 / 6`.
    func number(_ value: Double) -> String {
        switch unitKind {
        case .count, .customNumber: Self.number(value)
        case .duration: Self.duration(value)
        case .volume: unitSystem.volume.number(unitSystem.volume.value(fromMetric: value))
        }
    }

    func target(_ comparison: GoalComparison) -> String {
        switch comparison {
        case .atLeast(let minimum): "≥ \(self(minimum))"
        case .atMost(let maximum): "≤ \(self(maximum))"
        case .range(let minimum, let maximum): "\(number(minimum))–\(self(maximum))"
        }
    }

    func tomorrowChangeNote(from current: GoalComparison, to next: GoalComparison) -> String {
        switch (current, next) {
        case (.atMost(let nowMax), .atMost(let nextMax)):
            if nextMax < nowMax {
                String(localized: "Tomorrow’s max drops to \(self(nextMax))")
            } else {
                String(localized: "Tomorrow’s max rises to \(self(nextMax))")
            }
        case (.atLeast(let nowMin), .atLeast(let nextMin)):
            if nextMin > nowMin {
                String(localized: "Tomorrow’s minimum rises to \(self(nextMin))")
            } else {
                String(localized: "Tomorrow’s minimum drops to \(self(nextMin))")
            }
        default:
            String(localized: "Tomorrow: \(target(next))")
        }
    }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// `4h`, `4h 15m`, or `45m`.
    static func duration(_ seconds: Double) -> String {
        Duration.seconds((max(0, seconds) / 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

extension CalendarDay {
    func shortTitle(in calendar: Calendar, relativeTo reference: Date? = nil) -> String {
        let date = startOfDay(in: calendar)
        if let reference, calendar.component(.year, from: reference) != year {
            return date.formatted(date: .abbreviated, time: .omitted)
        }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

extension GoalEvaluation {
    var windowTitle: String {
        guard case .custom = goal.schedule, case .day = current.label else { return current.label.title }
        let date = current.interval.start.formatted(date: .abbreviated, time: .omitted)
        return phase == .upcoming ? String(localized: "Starts \(date)") : date
    }

    var tomorrowChangedTarget: GoalComparison? {
        guard phase == .active, case .custom = goal.schedule else { return nil }
        let tomorrow = CalendarDay(current.interval.end, in: .current)
        let next = goal.schedule.target(for: tomorrow)
        return next == current.target ? nil : next
    }
}

extension GoalWindowLabel {
    var title: String {
        let calendar = Calendar.current
        return switch self {
        case .firstTwentyFourHours: String(localized: "First 24 Hours")
        case .ageDay(let number): String(localized: "Day \(number)")
        case .today: String(localized: "Today")
        case .day(let day): day.shortTitle(in: calendar)
        case .overnight: String(localized: "Overnight")
        case .lastNight: String(localized: "Last night")
        case .night(let day): String(localized: "Night of \(day.shortTitle(in: calendar))")
        case .last24Hours: String(localized: "Last 24 hours")
        case .twentyFourHoursEnding(let end):
            String(localized: "24 hours to \(end.formatted(.dateTime.month(.abbreviated).day().hour().minute()))")
        case .rollingDays(let count): String(localized: "\(count.rawValue)-day avg")
        case .rollingDaysEnding(let count, let day):
            String(localized: "\(count.rawValue)-day avg to \(day.startOfDay(in: calendar).formatted(.dateTime.month(.abbreviated).day()))")
        }
    }
}

extension GoalStatusState {
    var title: String {
        switch self {
        case .met: String(localized: "Met")
        case .inRange: String(localized: "In range")
        case .onTrack: String(localized: "On track")
        case .inProgress: String(localized: "In progress")
        case .missed: String(localized: "Not met")
        case .over: String(localized: "Over")
        }
    }
}

/// A calm cue for a Goal's state: a soft check once it's met, a quiet ring until then, amber only past a maximum.
struct GoalStatusBadge: View {
    let state: GoalStatusState
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 18

    var body: some View {
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(tint)
            .accessibilityLabel(Text(state.title))
    }

    private var symbol: String {
        switch state {
        case .met, .inRange: "checkmark.circle.fill"
        case .onTrack, .inProgress: "circle.dashed"
        case .missed: "circle"
        case .over: "exclamationmark.circle.fill"
        }
    }

    private var tint: AnyShapeStyle {
        switch state {
        case .met, .inRange: AnyShapeStyle(Color.green)
        case .onTrack, .inProgress, .missed: AnyShapeStyle(.secondary)
        case .over: AnyShapeStyle(Color.orange)
        }
    }
}

extension GoalSubject {
    func category(in categories: [CustomCategory]) -> CustomCategory? {
        guard case .custom(let id) = self else { return nil }
        return categories.first { $0.id == id }
    }

    /// The icon of the kind it measures, as the rest of babylog shows it.
    func style(in categories: [CustomCategory]) -> KindStyle {
        switch self {
        // Matches the Feeds row of Last 24 hours, which counts the same Entries.
        case .feed: KindStyle(title: "Feeds", symbol: "fork.knife", iconAsset: "glyph-feeds", tint: .pink)
        case .breastfeed: EntryKind.breastfeed.style
        case .bottle: EntryKind.bottle.style
        case .pumping: EntryKind.pumping.style
        case .diaper: EntryKind.diaper.style
        case .sleep: EntryKind.sleep.style
        case .custom: category(in: categories)?.style ?? EntryKind.custom.style
        }
    }

    func icon(size: CGFloat, categories: [CustomCategory]) -> KindIcon {
        let style = style(in: categories)
        return KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: size, badge: true)
    }
}

/// How Goals show in a list: a Newborn diaper chart's Wet and Dirty Goals as one item, any other Goal on its own.
enum GoalDisplayItem: Identifiable, Hashable {
    case newbornDiaperPair(groupID: String, wet: GoalEvaluation, dirty: GoalEvaluation)
    case single(GoalEvaluation)

    var id: String {
        switch self {
        case .newbornDiaperPair(let groupID, _, _): "pair.\(groupID)"
        case .single(let evaluation): evaluation.goal.id.rawValue
        }
    }

    var destination: GoalDetailDestination {
        switch self {
        case .newbornDiaperPair(_, let wet, let dirty): .newbornDiaperPair(wetID: wet.goal.id, dirtyID: dirty.goal.id)
        case .single(let evaluation): .single(evaluation.goal.id)
        }
    }

    var isScheduleEnded: Bool {
        switch self {
        case .newbornDiaperPair(_, let wet, let dirty): wet.isScheduleEnded && dirty.isScheduleEnded
        case .single(let evaluation): evaluation.isScheduleEnded
        }
    }

    /// In the order given, a pair taking its Wet Goal's place. Either half alone shows as a single Goal.
    static func grouped(from evaluations: [GoalEvaluation]) -> [GoalDisplayItem] {
        func half(_ filter: DiaperGoalFilter, of groupID: String) -> GoalEvaluation? {
            evaluations.first { $0.goal.preset == GoalPresetTag(groupID: groupID, kind: .newbornDiaperChart) && $0.goal.subject == .diaper(filter) }
        }
        var paired: Set<String> = []
        return evaluations.compactMap { evaluation in
            guard let preset = evaluation.goal.preset, preset.kind == .newbornDiaperChart,
                let wet = half(.wet, of: preset.groupID), let dirty = half(.dirty, of: preset.groupID)
            else { return .single(evaluation) }
            return paired.insert(preset.groupID).inserted ? .newbornDiaperPair(groupID: preset.groupID, wet: wet, dirty: dirty) : nil
        }
    }
}

enum GoalDetailDestination: Hashable, Identifiable {
    case single(GoalID)
    case newbornDiaperPair(wetID: GoalID, dirtyID: GoalID)

    var id: Self { self }
}

extension GoalMetric {
    var title: String {
        switch self {
        case .totalCount: String(localized: "Count")
        case .totalDuration: String(localized: "Total time")
        case .totalVolume: String(localized: "Total amount")
        case .totalCustomNumber: String(localized: "Total")
        case .longestDuration: String(localized: "Longest stretch")
        case .averageDurationPerEntry: String(localized: "Average time each")
        case .averageVolumePerEntry: String(localized: "Average amount each")
        case .averageCustomNumberPerEntry: String(localized: "Average each")
        case .dailyAverageCount: String(localized: "Daily average count")
        case .dailyAverageDuration: String(localized: "Daily average time")
        case .dailyAverageVolume: String(localized: "Daily average amount")
        case .dailyAverageCustomNumber: String(localized: "Daily average")
        }
    }
}

extension GoalWindow {
    var title: String {
        switch self {
        case .calendarDay: String(localized: "Calendar day")
        case .overnight: String(localized: "Overnight")
        case .daytime: String(localized: "Daytime")
        case .rolling24Hours: String(localized: "Rolling 24 hours")
        case .rollingDays(let count): String(localized: "Rolling \(count.rawValue) days")
        }
    }
}

extension OvernightWindow {
    func formatted(on day: Date, in calendar: Calendar) -> String {
        "\(start.formatted(on: day, in: calendar)) – \(end.formatted(on: day, in: calendar))"
    }
}

struct GoalPips: View {
    let count: Int
    let target: Int
    let tint: Color
    var showsMinimumMark = false
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 10
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 14

    // Past this a row of pips stops reading at a glance, and the count beside it already says it.
    static let maximum = 8

    var body: some View {
        let pipWidth = showsMinimumMark ? 8.0 : min(width, 13)
        let pipHeight = showsMinimumMark ? 13.0 : min(height, 18)
        let slots = showsMinimumMark ? max(count, target) : target
        HStack(spacing: showsMinimumMark ? 2 : 3) {
            ForEach(0..<slots, id: \.self) { index in
                let shape = RoundedRectangle(cornerRadius: pipWidth / 3, style: .continuous)
                if index < count {
                    shape.fill(tint)
                        .frame(width: pipWidth, height: pipHeight)
                } else {
                    shape.strokeBorder(tint.opacity(0.5), lineWidth: 1.5)
                        .frame(width: pipWidth, height: pipHeight)
                }
                if showsMinimumMark && index + 1 == target {
                    Rectangle().fill(.primary).frame(width: 1.5, height: pipHeight + 4)
                }
            }
            if !showsMinimumMark && count > target {
                Text(verbatim: "+\(count - target)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tint)
                    .padding(.leading, 2)
                    .fixedSize()
            }
        }
        .accessibilityHidden(true)
    }
}

struct NewbornDiaperTallyRow: View {
    let label: Text
    let accessibilityName: Text
    let result: GoalWindowResult
    let tint: Color
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 40

    var body: some View {
        let actual = Int(result.actual)
        let target = result.target.shortCountTarget
        let tally = Text(verbatim: "\(actual) / \(minimum.map(String.init) ?? target)")
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .foregroundStyle(result.state == .over ? Color.orange : Color.primary)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                label.frame(minWidth: labelWidth, alignment: .leading)
                if let minimum {
                    GoalPips(count: actual, target: minimum, tint: tint)
                }
                Spacer(minLength: 4)
                tally
                if minimum == nil { GoalStatusBadge(state: result.state) }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    label
                    Spacer()
                    tally
                }
                if let minimum {
                    GoalPips(count: actual, target: minimum, tint: tint)
                }
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(Text("\(actual), \(target), \(result.state.title)"))
    }

    private var minimum: Int? {
        guard case .atLeast(let value) = result.target, value > 0, value <= Double(GoalPips.maximum) else { return nil }
        return Int(value.rounded(.up))
    }
}

extension GoalComparison {
    var shortCountTarget: String {
        switch self {
        case .atLeast(let value): "≥ \(Int(value.rounded(.up)))"
        case .atMost(let value): "≤ \(Int(value.rounded(.up)))"
        case .range(let minimum, let maximum): "\(Int(minimum.rounded(.up)))–\(Int(maximum.rounded(.up)))"
        }
    }

    /// The least that meets it, so pips can count up to it. Zero for a maximum.
    var lowerBound: Double {
        switch self {
        case .atLeast(let minimum), .range(let minimum, _): minimum
        case .atMost: 0
        }
    }

    var upperBound: Double {
        switch self {
        case .atLeast(let minimum): minimum
        case .atMost(let maximum), .range(_, let maximum): maximum
        }
    }
}

extension Baby {
    /// Read fresh, since a Birth time set from a Goal sheet changes what the Goal shows.
    @MainActor func current(in model: AppModel) -> Baby {
        model.read(self) { try model.store.baby(id) ?? self }
    }
}
