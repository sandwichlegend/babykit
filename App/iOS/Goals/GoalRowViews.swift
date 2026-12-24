import BabylogCore
import SwiftUI

/// A Goal's row on Data: a Newborn diaper chart's tallies, or any other Goal's value against its target.
struct GoalItemView: View {
    let item: GoalDisplayItem
    let categories: [CustomCategory]
    let unitSystem: UnitSystem

    var body: some View {
        switch item {
        case .newbornDiaperPair(_, let wet, let dirty):
            NewbornDiaperSummary(wet: wet.current, dirty: dirty.current, isScheduleEnded: item.isScheduleEnded)
        case .single(let evaluation):
            SingleGoalRow(evaluation: evaluation, categories: categories, unitSystem: unitSystem)
        }
    }
}

private struct SingleGoalRow: View {
    let evaluation: GoalEvaluation
    let categories: [CustomCategory]
    let unitSystem: UnitSystem

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let goal = evaluation.goal
        let current = evaluation.current
        let format = GoalValueFormat(goal: goal, unitSystem: unitSystem, categories: categories)
        let bodyIndent: CGFloat = dynamicTypeSize >= .xxxLarge ? 0 : 40
        let tint = goal.subject.style(in: categories).tint

        VStack(alignment: .leading, spacing: 8) {
            header(goal: goal)
            VStack(alignment: .leading, spacing: 6) {
                values(current: current, format: format)
                if evaluation.phase != .upcoming {
                    GoalProgressRail(actual: current.actual, target: current.target, state: current.state, tint: tint)
                }
                if let tomorrow = evaluation.tomorrowChangedTarget {
                    Text(verbatim: format.tomorrowChangeNote(from: current.target, to: tomorrow))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, bodyIndent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func header(goal: Goal) -> some View {
        HStack(alignment: .top, spacing: 12) {
            goal.subject.icon(size: 28, categories: categories)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    titleStack(goal: goal)
                    Spacer(minLength: 8)
                    if evaluation.phase == .ended {
                        CompletedLabel()
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    titleStack(goal: goal)
                    if evaluation.phase == .ended {
                        CompletedLabel()
                    }
                }
            }
        }
    }

    private func titleStack(goal: Goal) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: goal.displayName(customCategories: categories))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: evaluation.windowTitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func values(current: GoalWindowResult, format: GoalValueFormat) -> some View {
        if evaluation.phase == .upcoming {
            Text(verbatim: format.target(current.target))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            let actual = Text(verbatim: format(current.actual))
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(current.state == .over ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.primary))
            let target = Text(verbatim: format.target(current.target))
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    actual.fixedSize()
                    Spacer(minLength: 8)
                    target.fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    actual.fixedSize(horizontal: false, vertical: true)
                    target.fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct GoalProgressRail: View {
    let actual: Double
    let target: GoalComparison
    let state: GoalStatusState
    let tint: Color

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.outfitLook) private var look

    var body: some View {
        let clampedActual = max(0, actual)
        let dark = colorScheme == .dark
        let dotColor = state == .over ? Color.orange : tint
        let limitInk = Color.primary.opacity(dark ? 0.80 : 0.65)
        let haloColor = look.cardFill

        Canvas { context, size in
            guard size.width > 1 else { return }
            let midY = size.height / 2
            let trackHeight: CGFloat = 6
            let trackRect = CGRect(x: 0, y: midY - trackHeight / 2, width: size.width, height: trackHeight)
            let trackPath = Capsule().path(in: trackRect)

            let dotHaloRadius: CGFloat = 7.5
            let dotRadius: CGFloat = 5.5
            let usable = max(1, size.width - dotHaloRadius * 2)
            func x(_ fraction: Double) -> CGFloat {
                dotHaloRadius + usable * min(max(fraction, 0), 1)
            }
            func drawDot(at centerX: CGFloat) {
                let halo = CGRect(x: centerX - dotHaloRadius, y: midY - dotHaloRadius, width: dotHaloRadius * 2, height: dotHaloRadius * 2)
                let dot = CGRect(x: centerX - dotRadius, y: midY - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
                context.fill(Circle().path(in: halo), with: .color(haloColor))
                context.fill(Circle().path(in: dot), with: .color(dotColor))
            }
            func drawLimitTick(at centerX: CGFloat) {
                let tick = CGRect(x: centerX - 1.25, y: midY - 7, width: 2.5, height: 14)
                context.fill(RoundedRectangle(cornerRadius: 1.25, style: .continuous).path(in: tick), with: .color(limitInk))
            }

            switch target {
            case .atMost(let rawMax):
                context.fill(trackPath, with: .color(tint.opacity(dark ? 0.28 : 0.20)))
                let cap = max(0, rawMax)
                let limitFraction: Double
                let dotFraction: Double
                if cap == 0 {
                    limitFraction = 0
                    dotFraction = clampedActual > 0 ? 1 : 0
                } else if clampedActual <= cap {
                    limitFraction = 1
                    dotFraction = clampedActual / cap
                } else {
                    limitFraction = min(0.85, max(0.15, cap / clampedActual))
                    dotFraction = 1
                }
                let tickX = limitFraction >= 1 ? size.width - 1.25 : x(limitFraction)
                let dotX = x(dotFraction)
                if state == .over, dotX > tickX {
                    let overRect = CGRect(x: tickX, y: midY - trackHeight / 2, width: dotX - tickX, height: trackHeight)
                    context.fill(Capsule().path(in: overRect), with: .color(Color.orange.opacity(dark ? 0.45 : 0.35)))
                }
                drawLimitTick(at: tickX)
                drawDot(at: dotX)

            case .atLeast(let rawMin):
                context.fill(trackPath, with: .color(tint.opacity(dark ? 0.26 : 0.18)))
                let minimum = max(0, rawMin)
                let fraction = minimum > 0 ? min(1, clampedActual / minimum) : 1
                if fraction > 0 {
                    let width = min(size.width, max(trackHeight, size.width * fraction))
                    let fillRect = CGRect(x: 0, y: midY - trackHeight / 2, width: width, height: trackHeight)
                    context.fill(Capsule().path(in: fillRect), with: .color(tint))
                }

            case .range(let rawMin, let rawMax):
                context.fill(trackPath, with: .color(Color.primary.opacity(dark ? 0.14 : 0.09)))
                let lo = rawMin
                let hi = rawMax
                let scale = max(hi * 1.25, clampedActual, Double.leastNormalMagnitude)
                let bandStart = lo / scale
                let bandEnd = hi / scale
                let dotFraction = clampedActual / scale
                let startX = x(bandStart)
                let endX = x(bandEnd)
                let bandWidth = max(4, endX - startX)
                let bandHeight: CGFloat = 10
                let bandX = min(startX, size.width - bandWidth)
                let bandRect = CGRect(x: bandX, y: midY - bandHeight / 2, width: bandWidth, height: bandHeight)
                context.fill(
                    RoundedRectangle(cornerRadius: bandHeight / 2, style: .continuous).path(in: bandRect),
                    with: .color(tint.opacity(dark ? 0.38 : 0.28))
                )
                drawDot(at: x(dotFraction))
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

struct NewbornDiaperTallies: View {
    let wet: GoalWindowResult
    let dirty: GoalWindowResult

    var sharedDay: String? { wet.label == dirty.label ? wet.label.title : nil }

    var body: some View {
        NewbornDiaperTallyRow(
            label: sharedDay == nil ? Text("Wet · \(wet.label.title)") : Text("Wet"),
            accessibilityName: sharedDay == nil ? Text("Wet diapers, \(wet.label.title)") : Text("Wet diapers"),
            result: wet, tint: .blue)
        NewbornDiaperTallyRow(
            label: sharedDay == nil ? Text("Dirty · \(dirty.label.title)") : Text("Dirty"),
            accessibilityName: sharedDay == nil ? Text("Dirty diapers, \(dirty.label.title)") : Text("Dirty diapers"),
            result: dirty, tint: .brown)
    }
}

/// A Newborn diaper chart's current day: its label, then the Wet and Dirty tallies.
struct NewbornDiaperSummary: View {
    let wet: GoalWindowResult
    let dirty: GoalWindowResult
    var isScheduleEnded = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let bodyIndent: CGFloat = dynamicTypeSize >= .xxxLarge ? 0 : 40
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                GoalSubject.diaper(.any).icon(size: 28, categories: [])
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 8) {
                        titleStack
                        Spacer(minLength: 8)
                        if isScheduleEnded { CompletedLabel() }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        titleStack
                        if isScheduleEnded { CompletedLabel() }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            VStack(spacing: 6) { tallies }
                .padding(.leading, bodyIndent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tallies: NewbornDiaperTallies { NewbornDiaperTallies(wet: wet, dirty: dirty) }

    private var titleStack: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Newborn diaper chart")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            if let day = tallies.sharedDay {
                Text(verbatim: day)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct CompletedLabel: View {
    var body: some View {
        Text("Completed")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.quaternary, in: .capsule)
    }
}
