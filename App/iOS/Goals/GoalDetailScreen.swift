import BabylogCore
import SwiftUI

/// A Goal's current window, its history, and the ways to change or put it away.
/// A Newborn diaper chart shows its Wet and Dirty Goals together, as the hospital chart does.
struct GoalDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    @Environment(\.dismiss) private var dismiss
    let destination: GoalDetailDestination
    let baby: Baby

    @State private var confirmingDelete = false

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let goals = goals
            List {
                OutfitRows {
                    if goals.isEmpty {
                        ContentUnavailableView("Goal Deleted", systemImage: "target", description: Text("This Goal is no longer in the Family."))
                    } else {
                        let currentBaby = baby.current(in: model)
                        let now = model.store.now
                        let entries = model.read([]) { try model.store.entries(for: currentBaby.id) }
                        if let settings = model.read(nil, { try model.store.family(currentBaby.familyID)?.settings }) {
                            let series = GoalSeries.forDetail(goals, baby: currentBaby, settings: settings, entries: entries, now: now, calendar: .current)
                            if series.count == 2 {
                                NewbornDiaperDetail(wet: series[0], dirty: series[1], baby: currentBaby, entries: entries, now: now)
                            } else if let single = series.first {
                                SingleGoalDetail(series: single, entries: entries, now: now)
                            }
                        }
                        actions(goals)
                    }
                }
            }
            .outfitList(.data)
            .navigationTitle(title(goals))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if goals.count == 1, let goal = goals.first {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Edit") { window.goalEditor = .edit(goal: goal, baby: baby.current(in: model)) }
                            .accessibilityIdentifier("goal.detail.edit")
                    }
                }
            }
            .confirmationDialog(deleteTitle, isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    let deleted = model.attempt {
                        for goal in goals { try model.store.deleteGoal(goal.id) }
                    }
                    if deleted { dismiss() }
                }
            } message: {
                Text("Its history goes too. Entries stay in the log.")
            }
        }
    }

    private var goals: [Goal] {
        let ids: [GoalID] =
            switch destination {
            case .single(let id): [id]
            case .newbornDiaperPair(let wetID, let dirtyID): [wetID, dirtyID]
            }
        return ids.compactMap { id in model.read(nil) { try model.store.goal(id) } }
    }

    private var deleteTitle: Text {
        switch destination {
        case .single: Text("Delete this Goal?")
        case .newbornDiaperPair: Text("Delete the Newborn diaper chart?")
        }
    }

    private func title(_ goals: [Goal]) -> Text {
        switch destination {
        case .newbornDiaperPair: Text("Newborn diaper chart")
        case .single:
            if let goal = goals.first {
                Text(verbatim: goal.displayName(customCategories: model.read([]) { try model.store.customCategories(in: baby.familyID) }))
            } else {
                Text("Goal")
            }
        }
    }

    @ViewBuilder private func actions(_ goals: [Goal]) -> some View {
        let archived = goals.allSatisfy(\.isArchived)
        Section {
            if case .newbornDiaperPair = destination, goals.count == 2 {
                Button("Edit Wet diapers") { window.goalEditor = .edit(goal: goals[0], baby: baby.current(in: model)) }
                    .accessibilityIdentifier("goal.detail.editWet")
                Button("Edit Dirty diapers") { window.goalEditor = .edit(goal: goals[1], baby: baby.current(in: model)) }
                    .accessibilityIdentifier("goal.detail.editDirty")
            }
            Button(archived ? "Unarchive" : "Archive") {
                model.attempt {
                    for goal in goals {
                        if archived { try model.store.unarchiveGoal(goal.id) } else { try model.store.archiveGoal(goal.id) }
                    }
                }
            }
            .accessibilityIdentifier(archived ? "goal.detail.unarchive" : "goal.detail.archive")
            Button("Delete", role: .destructive) { confirmingDelete = true }
                .accessibilityIdentifier("goal.detail.delete")
        } footer: {
            if !archived {
                Text("Archiving keeps the Goal's history and takes it off Data.")
            }
        }
    }
}

private struct SingleGoalDetail: View {
    @Environment(AppModel.self) private var model
    let series: GoalSeries
    let entries: [Entry]
    let now: Date
    @State private var selection: GoalSeries.WindowID?

    var body: some View {
        let goal = series.goal
        let format = GoalValueFormat(goal: goal, unitSystem: model.unitSystem, categories: model.customCategories)
        let results = series.results
        let index = series.index(for: selection)
        let result = results[index]
        let upcoming = result.interval.start > now
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(verbatim: result.label.title)
                        .font(.headline)
                    Spacer()
                    if series.ended {
                        CompletedLabel()
                    } else if upcoming {
                        Text("Scheduled")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("goal.detail.window")
                Text(verbatim: upcoming ? goal.metric.title : "\(goal.metric.title) · \(format.target(result.target))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if upcoming {
                    Text(verbatim: format.target(result.target))
                        .font(.title.weight(.semibold).monospacedDigit())
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { reading(result, format: format) }
                        VStack(alignment: .leading, spacing: 4) { reading(result, format: format) }
                    }
                    if goal.metric.isDailyAverage && (!result.isComplete || result.sampleCount > 0) {
                        Text(result.isComplete ? LocalizedStringResource("Averaged over ^[\(result.sampleCount) day](inflect: true)") : "Today so far")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                GoalTrendChart(
                    results: results, now: now, tint: goal.subject.style(in: model.customCategories).tint, format: format,
                    selection: Binding(get: { index }, set: { selection = series.windowID(at: $0) })
                )
                .padding(.top, 6)
                if let note = insight(format: format) {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("goal.detail.summary")
        }
        if !upcoming {
            GoalEntries(entries: GoalEvaluator.contributingEntries(for: goal, window: result, entries: entries, now: now))
        }
    }

    @ViewBuilder private func reading(_ result: GoalWindowResult, format: GoalValueFormat) -> some View {
        Text(verbatim: format(result.actual))
            .font(.title.weight(.semibold).monospacedDigit())
        Label {
            Text(verbatim: result.state.title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } icon: {
            GoalStatusBadge(state: result.state).accessibilityHidden(true)
        }
    }

    private func insight(format: GoalValueFormat) -> String? {
        let current = series.results[series.current]
        if let next = series.results.dropFirst(series.current + 1).first(where: { $0.target != current.target }) {
            return String(localized: "Next change · \(next.label.title) · \(format.target(next.target))")
        }
        guard case .steady(.calendarDay, _) = series.goal.schedule else { return nil }
        let logged = series.results.filter { $0.isComplete && $0.sampleCount > 0 }
        guard logged.count > 1 else { return nil }
        let met = logged.count { $0.state == .met }
        return String(localized: "Goal met on \(met) of \(logged.count) completed days with entries.")
    }
}

private struct GoalEntries: View {
    let entries: [Entry]

    var body: some View {
        if entries.isEmpty {
            Section {
                Text("No entries in this period")
                    .foregroundStyle(.secondary)
            }
        } else {
            let days = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.startedAt) }
            ForEach(days.keys.sorted(by: >), id: \.self) { day in
                Section {
                    ForEach(days[day] ?? []) { entry in
                        EntryRow(entry: entry)
                    }
                } header: {
                    Text(day, format: .dateTime.weekday().month().day())
                }
            }
        }
    }
}

private struct NewbornDiaperDetail: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let wet: GoalSeries
    let dirty: GoalSeries
    let baby: Baby
    let entries: [Entry]
    let now: Date
    @State private var expandedDay: Int?
    @State private var showsEarlierDays = false
    private let recentDayCount = 5

    var body: some View {
        let lastStep = max(wet.goal.schedule.lastStepDay ?? 1, dirty.goal.schedule.lastStepDay ?? 1)
        let wetDays = byDay(wet)
        let dirtyDays = byDay(dirty)
        let recent = Set(wetDays.keys).union(dirtyDays.keys).filter { $0 > lastStep }.sorted()
        Section {
            summary(wet: wet.results[wet.current], dirty: dirty.results[dirty.current])
                .padding(.vertical, 5)
                .accessibilityIdentifier("goal.detail.summary")
        }
        .listSectionSpacing(14)
        if !recent.isEmpty {
            Section {
                tableHeader(Text("Recent days"))
                ForEach(showsEarlierDays ? recent : Array(recent.suffix(recentDayCount)), id: \.self) { day in
                    row(day: day, wetDay: wetDays[day], dirtyDay: dirtyDays[day])
                }
                if recent.count > recentDayCount && !showsEarlierDays {
                    Button("Show earlier days") { showsEarlierDays = true }
                        .font(.subheadline)
                }
            }
            .listSectionSpacing(14)
        }
        Section {
            tableHeader(Text("Day 1–\(lastStep)"), showsKey: recent.isEmpty)
            ForEach(1...lastStep, id: \.self) { day in
                row(day: day, wetDay: wetDays[day], dirtyDay: dirtyDays[day])
            }
        } footer: {
            if let birthTime = baby.birthTime {
                Text("Day 1–\(lastStep) run in exact 24-hour blocks from the \(birthTime.formatted(on: baby.birthDate, in: .current)) Birth time. Later days follow the calendar.")
            } else {
                Text("Days follow the calendar from the Birth date. Set a Birth time on the Baby for exact 24-hour blocks.")
            }
        }
    }

    private func summary(wet: GoalWindowResult, dirty: GoalWindowResult) -> some View {
        let tallies = NewbornDiaperTallies(wet: wet, dirty: dirty)
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(verbatim: tallies.sharedDay ?? String(localized: "Latest counts"))
                    .font(.title3.bold())
                Spacer()
                if self.wet.ended && self.dirty.ended {
                    CompletedLabel()
                } else if tallies.sharedDay != nil {
                    Text("Today").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            tallies
            if tallies.sharedDay != nil, !wet.isComplete, !dirty.isComplete, case .atLeast(let wetGoal) = wet.target, case .atLeast(let dirtyGoal) = dirty.target {
                let wetMinimum = Int(wetGoal.rounded(.up))
                let dirtyMinimum = Int(dirtyGoal.rounded(.up))
                let wetLeft = wetMinimum - Int(wet.actual)
                let dirtyLeft = dirtyMinimum - Int(dirty.actual)
                let wetNote = wetLeft > 0 ? String(localized: "\(wetLeft) more wet to reach \(wetMinimum)") : String(localized: "Wet minimum met")
                let dirtyNote = dirtyLeft > 0 ? String(localized: "\(dirtyLeft) more dirty to reach \(dirtyMinimum)") : String(localized: "Dirty minimum met")
                Text("\(wetNote) · \(dirtyNote)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func tableHeader(_ title: Text, showsKey: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            title.font(.headline).accessibilityAddTraits(.isHeader)
            if showsKey, case .atLeast = wet.results[wet.current].target, case .atLeast = dirty.results[dirty.current].target {
                Text("Vertical marks show each minimum.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !typeSize.isAccessibilitySize {
                Divider()
                columns(day: Text("Day"), wet: Text("Wet"), dirty: Text("Dirty"))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 5)
        .listRowSeparator(.hidden, edges: .top)
    }

    private func columns(day: Text, wet: some View, dirty: some View) -> some View {
        HStack(spacing: 8) {
            day.frame(width: 54, alignment: .leading)
            wet.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            dirty.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 20)
        }
        .font(.subheadline.monospacedDigit())
    }

    private func byDay(_ series: GoalSeries) -> [Int: GoalWindowResult] {
        Dictionary(uniqueKeysWithValues: series.results.compactMap { result in result.dayNumber.map { ($0, result) } })
    }

    @ViewBuilder private func row(day: Int, wetDay: GoalWindowResult?, dirtyDay: GoalWindowResult?) -> some View {
        if let first = wetDay ?? dirtyDay {
            let upcoming = first.interval.start > now
            let isToday = !upcoming && !first.isComplete
            let wetCell = DiaperHistoryCell(result: wetDay, name: Text("Wet"), tint: .blue, now: now)
            let dirtyCell = DiaperHistoryCell(result: dirtyDay, name: Text("Dirty"), tint: .brown, now: now)
            Button {
                expandedDay = expandedDay == day ? nil : day
            } label: {
                Group {
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: first.label.title).font(.headline)
                            LabeledContent {
                                wetCell
                            } label: {
                                Text("Wet")
                            }
                            LabeledContent {
                                dirtyCell
                            } label: {
                                Text("Dirty")
                            }
                        }
                        .padding(.vertical, 8)
                    } else {
                        columns(day: Text(day, format: .number), wet: wetCell, dirty: dirtyCell)
                    }
                }
                .fontWeight(isToday ? .semibold : nil)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(upcoming)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            .listRowBackground(OutfitRowBackground(tint: isToday ? Color.accentColor.opacity(0.08) : .clear))
            .accessibilityLabel(Text("Day \(day), \(wetCell.descriptionText), \(dirtyCell.descriptionText)"))
            .accessibilityAddTraits(isToday ? .isSelected : [])
            .accessibilityHint(upcoming ? Text("") : expandedDay == day ? Text("Hide entries") : Text("Show entries"))
            .accessibilityIdentifier("goal.detail.day.\(day)")
            if expandedDay == day && !upcoming {
                let matching = matches(wet, wetDay) + matches(dirty, dirtyDay)
                let ids = Set(matching.map(\.id))
                if ids.isEmpty {
                    Text("No entries in this period").foregroundStyle(.secondary)
                }
                ForEach(entries.filter { ids.contains($0.id) }) { entry in
                    EntryRow(entry: entry)
                }
            }
        }
    }

    private func matches(_ series: GoalSeries, _ result: GoalWindowResult?) -> [Entry] {
        guard let result else { return [] }
        return GoalEvaluator.contributingEntries(for: series.goal, window: result, entries: entries, now: now)
    }
}

private struct DiaperHistoryCell: View {
    let result: GoalWindowResult?
    let name: Text
    let tint: Color
    let now: Date

    var body: some View {
        if let result {
            if result.interval.start > now {
                Text(verbatim: result.target.shortCountTarget).foregroundStyle(.secondary)
            } else {
                let count = Int(result.actual)
                ViewThatFits(in: .horizontal) {
                    if case .atLeast(let minimum) = result.target, minimum > 0, minimum <= 12, count <= 12 {
                        HStack(spacing: 5) {
                            GoalPips(count: count, target: Int(minimum.rounded(.up)), tint: tint, showsMinimumMark: true)
                            Text(count, format: .number).font(.footnote.bold().monospacedDigit())
                        }
                        .fixedSize()
                    }
                    Text("\(count) / \(result.target.shortCountTarget)")
                        .foregroundStyle(result.state == .over ? Color.orange : Color.primary)
                }
            }
        } else {
            Text("—").foregroundStyle(.secondary)
        }
    }

    var descriptionText: Text {
        guard let result else { return Text("\(name), no target") }
        let target = result.target.shortCountTarget
        if result.interval.start > now { return Text("\(name), \(target)") }
        return Text("\(name), \(Int(result.actual)), \(target), \(result.state.title)")
    }
}
