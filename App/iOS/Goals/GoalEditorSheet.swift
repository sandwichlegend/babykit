import BabylogCore
import SwiftUI

enum GoalEditorMode: Identifiable {
    case create(baby: Baby)
    case edit(goal: Goal, baby: Baby)

    var id: String {
        switch self {
        case .create(let baby): "create.\(baby.id.rawValue)"
        case .edit(let goal, _): "edit.\(goal.id.rawValue)"
        }
    }

    var baby: Baby {
        switch self {
        case .create(let baby), .edit(_, let baby): baby
        }
    }

    var goal: Goal? {
        guard case .edit(let goal, _) = self else { return nil }
        return goal
    }
}

/// Adds a starter preset in one tap, or builds a custom Goal. Editing changes a Goal's name, window, and targets;
/// what it measures stays, since its history would no longer line up.
struct GoalEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    let mode: GoalEditorMode

    @State private var name = ""
    @State private var subject = SubjectChoice.diaper
    @State private var diaperFilter = DiaperGoalFilter.any
    @State private var bottleFilter = BottleGoalFilter.any
    @State private var scheduleKind = ScheduleKind.steady
    @State private var metric = GoalMetric.totalCount
    @State private var window = GoalWindow.calendarDay
    @State private var comparisonKind = ComparisonKind.atLeast
    @State private var target = TargetDraft(low: 6, high: 8)
    @State private var steps = [StepDraft(dayNumber: 1, target: TargetDraft(low: 6, high: 8))]
    @State private var endsAfterLastStep = false
    @State private var customDays: CustomScheduleDraft<TargetDraft>
    @State private var updatePastDays = false
    @State private var promptsBirthTime = false
    @State private var birthTime: Date
    @State private var editingOvernight = false

    init(mode: GoalEditorMode, now: Date) {
        self.mode = mode
        let baby = mode.baby
        // A Birth date's own timestamp is just when it was entered, so an unset Birth time starts at noon.
        _birthTime = State(initialValue: (baby.birthTime ?? ClockTime(hour: 12)).date(on: baby.birthDate, in: .current))
        let today = CalendarDay(now, in: .current)
        _customDays = State(initialValue: CustomScheduleDraft(start: today, dayCount: 7, target: TargetDraft(low: 6, high: 8)))
        guard let goal = mode.goal else { return }
        _name = State(initialValue: goal.name ?? "")
        _subject = State(initialValue: SubjectChoice(goal.subject))
        if case .diaper(let filter) = goal.subject { _diaperFilter = State(initialValue: filter) }
        if case .bottle(let filter) = goal.subject { _bottleFilter = State(initialValue: filter) }
        _metric = State(initialValue: goal.metric)
        switch goal.schedule {
        case .steady(let window, _):
            let current = goal.schedule.target(for: today) ?? .atLeast(0)
            _window = State(initialValue: window)
            _comparisonKind = State(initialValue: ComparisonKind(current))
            _target = State(initialValue: TargetDraft(current))
        case .ageStepped(let ageSteps, let ends):
            let sorted = ageSteps.sorted { $0.dayNumber < $1.dayNumber }
            _scheduleKind = State(initialValue: .ageStepped)
            _comparisonKind = State(initialValue: sorted.first.map { ComparisonKind($0.comparison) } ?? .atLeast)
            _steps = State(initialValue: sorted.map { StepDraft(dayNumber: $0.dayNumber, target: TargetDraft($0.comparison)) })
            _endsAfterLastStep = State(initialValue: ends)
        case .custom(let start, let targets):
            guard let first = targets.first else { return }
            _scheduleKind = State(initialValue: .custom)
            _comparisonKind = State(initialValue: ComparisonKind(first))
            _customDays = State(initialValue: CustomScheduleDraft(start: start, targets: targets.map { TargetDraft($0) }))
        }
    }

    var body: some View {
        let categories = model.read([]) { try model.store.customCategories(in: mode.baby.familyID) }
        NavigationStack {
            Form {
                OutfitRows {
                    if case .create = mode {
                        presetsSection
                    }
                    customSections(categories: categories)
                }
            }
            .outfitList(.data)
            .navigationTitle(mode.goal == nil ? Text("New Goal") : Text("Edit Goal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode.goal == nil ? "Add" : "Save", action: save)
                        .disabled(!isValid)
                        .accessibilityIdentifier("goal.editor.save")
                }
            }
            .onChange(of: subject) { snapMetric(categories: categories) }
            .onChange(of: scheduleKind) { _, new in
                if new == .custom { customDays.reseed(target) }
                snapMetric(categories: categories)
            }
            .onChange(of: metric) { old, new in
                if !GoalWindow.validWindows(for: new).contains(window) { window = GoalWindow.validWindows(for: new)[0] }
                if old.unitKind != new.unitKind { resetTargets(for: new.unitKind) }
            }
            .onChange(of: comparisonKind) {
                target = target.withOrderedBounds()
                steps = steps.map { StepDraft(dayNumber: $0.dayNumber, target: $0.target.withOrderedBounds()) }
                customDays.mapTargets { $0.withOrderedBounds() }
            }
            .sheet(isPresented: $editingOvernight) {
                OvernightEditorSheet()
            }
        }
    }

    // MARK: Presets

    @ViewBuilder private var presetsSection: some View {
        let baby = mode.baby.current(in: model)
        let milk = milkPresetMilliliters
        Section {
            PresetButton(
                title: "Newborn diaper chart",
                detail: String(localized: "Wet and dirty diapers, Day 1 to Day 7"),
                subject: .diaper(.any)
            ) {
                if baby.birthTime == nil, model.permissions.canEditFamilySetup {
                    withAnimation { promptsBirthTime.toggle() }
                } else {
                    addNewbornDiaperChart(settingBirthTime: false)
                }
            }
            .accessibilityIdentifier("goal.preset.newbornDiaperChart")
            if promptsBirthTime {
                Text("Set birth time for exact 24-hour blocks, or use calendar days.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                DateField("Birth time", selection: $birthTime, displayedComponents: .hourAndMinute)
                    .accessibilityIdentifier("goal.preset.birthTimePicker")
                Button("Save birth time & Add") { addNewbornDiaperChart(settingBirthTime: true) }
                    .accessibilityIdentifier("goal.preset.saveBirthTimeAndAdd")
                Button("Use calendar days") { addNewbornDiaperChart(settingBirthTime: false) }
                    .accessibilityIdentifier("goal.preset.useCalendarDays")
            }
            PresetButton(
                title: "Overnight sleep stretch",
                detail: String(localized: "Longest Sleep each Overnight, at least \(GoalValueFormat.duration(GoalPresets.defaultOvernightStretch))"),
                subject: .sleep
            ) {
                add([GoalPresets.overnightSleepStretch(familyID: baby.familyID, babyID: baby.id, now: model.store.now, calendar: calendar)])
            }
            .accessibilityIdentifier("goal.preset.overnightSleepStretch")
            PresetButton(
                title: "Daily milk average",
                detail: String(localized: "Bottle feeds averaging at least \(model.unitSystem.formatted(Volume(milliliters: milk))) a day"),
                subject: .bottle(.any)
            ) {
                add([
                    GoalPresets.dailyMilkAverage(familyID: baby.familyID, babyID: baby.id, now: model.store.now, calendar: calendar, targetMilliliters: milk)
                ])
            }
            .accessibilityIdentifier("goal.preset.dailyMilkAverage")
        } header: {
            Text("Starter presets")
        }
    }

    // A round number in the Member's own units: 24 fl oz, or 720 ml rather than 710.
    private var milkPresetMilliliters: Double {
        switch model.unitSystem {
        case .imperial: GoalPresets.defaultDailyMilkMilliliters
        case .metric: 720
        }
    }

    private func addNewbornDiaperChart(settingBirthTime: Bool) {
        let baby = mode.baby
        let added = model.attempt {
            if settingBirthTime {
                let time = ClockTime(from: birthTime, in: calendar)
                try model.store.updateBaby(baby.id) { $0.birthTime = time }
            }
            try model.store.addGoals(GoalPresets.newbornDiaperChart(familyID: baby.familyID, babyID: baby.id, now: model.store.now))
        }
        if added { dismiss() }
    }

    private func add(_ goals: [Goal]) {
        if model.attempt({ try model.store.addGoals(goals) }) { dismiss() }
    }

    // MARK: Custom Goal

    @ViewBuilder private func customSections(categories: [CustomCategory]) -> some View {
        let category = subjectCategory(categories)
        let format = GoalValueFormat(unitKind: metric.unitKind, unitSystem: model.unitSystem, category: category)
        let isEditing = mode.goal != nil
        Section {
            TextField(text: $name, prompt: Text("Ex: \(draft().displayName(customCategories: categories))")) {
                Text("Name")
            }
            .accessibilityIdentifier("goal.editor.name")
            if let goal = mode.goal {
                LabeledContent("Measures", value: subjectName(of: goal, categories: categories + [category].compactMap(\.self)))
                LabeledContent("By", value: metric.title)
            } else {
                Picker("Type", selection: $subject) {
                    ForEach(SubjectChoice.builtIn, id: \.self) { Text($0.title).tag($0) }
                    ForEach(categories) { Text(verbatim: $0.name).tag(SubjectChoice.custom($0.id)) }
                }
                .accessibilityIdentifier("goal.editor.subject")
                if subject == .diaper {
                    Picker("Diapers", selection: $diaperFilter) {
                        Text("Any").tag(DiaperGoalFilter.any)
                        Text("Wet").tag(DiaperGoalFilter.wet)
                        Text("Dirty").tag(DiaperGoalFilter.dirty)
                    }
                    .accessibilityIdentifier("goal.editor.diaperFilter")
                }
                if subject == .bottle {
                    Picker("Contents", selection: $bottleFilter) {
                        Text("Any contents").tag(BottleGoalFilter.any)
                        Text("Breast milk").tag(BottleGoalFilter.breastMilk)
                        Text("Formula").tag(BottleGoalFilter.formula)
                    }
                    .accessibilityIdentifier("goal.editor.bottleFilter")
                }
                Picker("Schedule", selection: $scheduleKind) {
                    Text("Steady").tag(ScheduleKind.steady)
                    Text("Age-stepped").tag(ScheduleKind.ageStepped)
                    Text("Custom").tag(ScheduleKind.custom)
                }
                .accessibilityIdentifier("goal.editor.scheduleType")
                Picker("Measure by", selection: $metric) {
                    ForEach(validMetrics(category: category), id: \.self) { Text(verbatim: $0.title).tag($0) }
                }
                .accessibilityIdentifier("goal.editor.metric")
            }
        } header: {
            if !isEditing { Text("Custom Goal") }
        }

        Section {
            if scheduleKind == .steady {
                Picker("Window", selection: $window) {
                    ForEach(GoalWindow.validWindows(for: metric), id: \.self) { Text(verbatim: $0.title).tag($0) }
                }
                .accessibilityIdentifier("goal.editor.window")
                if window == .overnight || window == .daytime {
                    LabeledContent("Overnight") {
                        HStack(spacing: 12) {
                            Text(verbatim: model.familyOvernight.formatted(on: model.store.now, in: calendar))
                            if model.permissions.canEditFamilySetup {
                                Button("Edit") { editingOvernight = true }
                                    .buttonStyle(.borderless)
                                    .accessibilityIdentifier("goal.editor.editOvernight")
                            }
                        }
                    }
                }
            }
            Picker("Target", selection: $comparisonKind) {
                ForEach(ComparisonKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("goal.editor.comparison")
            if scheduleKind == .steady {
                TargetFields(label: Text("Target"), kind: comparisonKind, target: $target, format: format)
            }
        } footer: {
            if !isTargetOrdered { Text("The minimum can't be more than the maximum.") }
        }

        if scheduleKind == .ageStepped {
            Section {
                ForEach($steps) { $step in
                    TargetFields(label: Text("Day \(step.dayNumber)"), kind: comparisonKind, target: $step.target, format: format)
                }
                Button {
                    let last = steps.last ?? StepDraft(dayNumber: 0, target: target)
                    steps.append(StepDraft(dayNumber: last.dayNumber + 1, target: last.target))
                } label: {
                    Label("Add day", systemImage: "plus")
                }
                .accessibilityIdentifier("goal.editor.addDay")
                if steps.count > 1, let last = steps.last {
                    Button("Remove Day \(last.dayNumber)", role: .destructive) { steps.removeLast() }
                        .accessibilityIdentifier("goal.editor.removeDay")
                }
                Toggle("End after final day", isOn: $endsAfterLastStep)
                    .accessibilityIdentifier("goal.editor.endsAfterLastStep")
            } header: {
                Text("Days of life")
            } footer: {
                Text(endsAfterLastStep ? "The Goal finishes after its final day." : "The final day's target holds afterwards.")
            }
        }

        if scheduleKind == .custom {
            customScheduleSections(format: format)
        }

        if isEditing, scheduleKind == .steady, targetChanged, hasEarlierTarget {
            Section {
                Toggle("Update past days too", isOn: $updatePastDays)
                    .accessibilityIdentifier("goal.editor.updatePastDays")
            } footer: {
                Text("Off keeps earlier days evaluated against the old target.")
            }
        }
    }

    @ViewBuilder private func customScheduleSections(format: GoalValueFormat) -> some View {
        let maximum = customDays.maximumDayCount
        let start = customDays.start.startOfDay(in: calendar)
        let latestEnd = customDays.day(at: maximum, in: calendar).startOfDay(in: calendar).addingTimeInterval(-1)
        Section {
            DateField("Starts", selection: Binding { start } set: { customDays.start = CalendarDay($0, in: calendar) }, displayedComponents: .date)
                .accessibilityIdentifier("goal.editor.customStart")
            DateField(
                "Ends",
                selection: Binding { customDays.end(in: calendar).startOfDay(in: calendar) } set: { customDays.setEnd(CalendarDay($0, in: calendar), in: calendar) },
                in: start...latestEnd,
                displayedComponents: .date
            )
            .accessibilityIdentifier("goal.editor.customEnd")
            Stepper(value: $customDays.dayCount, in: 1...maximum) {
                LabeledContent("Days") { Text(customDays.dayCount, format: .number) }
            }
            .accessibilityIdentifier("goal.editor.customDayCount")
        } header: {
            Text("Dates")
        } footer: {
            Text("Moving the start moves every day's target with it. The end date is the last day that counts.")
        }

        Section {
            ForEach(0..<customDays.dayCount, id: \.self) { index in
                TargetFields(
                    label: Text(verbatim: customDays.day(at: index, in: calendar).shortTitle(in: calendar, relativeTo: model.store.now)),
                    kind: comparisonKind,
                    target: $customDays[index],
                    format: format
                )
                .accessibilityIdentifier("goal.editor.day.\(index + 1)")
            }
        } header: {
            Text("Daily targets")
        }
    }

    private func subjectCategory(_ categories: [CustomCategory]) -> CustomCategory? {
        guard case .custom(let id) = subject else { return nil }
        return categories.first { $0.id == id } ?? model.read(nil) { try model.store.customCategory(id) }
    }

    private func subjectName(of goal: Goal, categories: [CustomCategory]) -> String {
        var unnamed = goal
        unnamed.name = nil
        unnamed.preset = nil
        return unnamed.displayName(customCategories: categories)
    }

    private var goalSubject: GoalSubject {
        subject.goalSubject(diaper: diaperFilter, bottle: bottleFilter)
    }

    private func validMetrics(category: CustomCategory?) -> [GoalMetric] {
        GoalMetric.validMetrics(for: goalSubject, customCategory: category).filter { scheduleKind == .steady || !$0.isDailyAverage }
    }

    private func snapMetric(categories: [CustomCategory]) {
        let valid = validMetrics(category: subjectCategory(categories))
        if valid.contains(metric) { return }
        if let closest = valid.first(where: { $0.unitKind == metric.unitKind }) ?? valid.first { metric = closest }
    }

    private func resetTargets(for unit: GoalUnitKind) {
        let fresh = TargetDraft.starting(unit, unitSystem: model.unitSystem)
        target = fresh
        steps = steps.map { StepDraft(dayNumber: $0.dayNumber, target: fresh) }
        customDays.mapTargets { _ in fresh }
    }

    private var comparison: GoalComparison? { target.comparison(comparisonKind) }

    private var schedule: GoalSchedule {
        switch scheduleKind {
        case .steady:
            .steady(window: window, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(model.store.now, in: calendar), comparison: comparison ?? .atLeast(0))])
        case .ageStepped:
            .ageStepped(steps: steps.map { GoalAgeStep(dayNumber: $0.dayNumber, comparison: $0.target.comparison(comparisonKind) ?? .atLeast(0)) }, endsAfterLastStep: endsAfterLastStep)
        case .custom:
            .custom(start: customDays.start, targets: customDays.targets.map { $0.comparison(comparisonKind) ?? .atLeast(0) })
        }
    }

    private var scheduledTargets: [TargetDraft] {
        switch scheduleKind {
        case .steady: [target]
        case .ageStepped: steps.map(\.target)
        case .custom: customDays.targets
        }
    }

    private var isTargetOrdered: Bool {
        guard comparisonKind == .range else { return true }
        return scheduledTargets.allSatisfy { draft in
            guard let low = draft.low, let high = draft.high else { return true }
            return low <= high
        }
    }

    private var isValid: Bool {
        !scheduledTargets.isEmpty && scheduledTargets.allSatisfy { $0.comparison(comparisonKind) != nil } && isTargetOrdered
    }

    /// The steady target the Goal has today, which an edit replaces.
    private var targetChanged: Bool {
        guard let goal = mode.goal,
            let comparison,
            let current = goal.schedule.target(for: CalendarDay(model.store.now, in: calendar))
        else { return false }
        return current != comparison
    }

    // A target set today is replaced outright, so there are only past days to spare when an earlier one exists.
    private var hasEarlierTarget: Bool {
        guard case .steady(_, let revisions) = mode.goal?.schedule else { return false }
        let today = CalendarDay(model.store.now, in: calendar)
        return revisions.contains { $0.effectiveDay < today }
    }

    private var trimmedName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The Goal as it stands, unnamed, so the name field can show the one it would get.
    private func draft() -> Goal {
        let baby = mode.baby
        return Goal(
            familyID: baby.familyID,
            babyID: baby.id,
            subject: mode.goal?.subject ?? goalSubject,
            metric: metric,
            schedule: schedule,
            preset: mode.goal?.preset,
            createdAt: model.store.now
        )
    }

    private func save() {
        guard isValid else { return }
        let saved: Bool
        if let goal = mode.goal {
            let today = CalendarDay(model.store.now, in: calendar)
            let name = trimmedName
            let changed = targetChanged
            let comparison = comparison
            let window = window
            let editedSchedule = schedule
            let updatePastDays = updatePastDays
            saved = model.attempt {
                try model.store.updateGoal(goal.id) { edited in
                    edited.name = name
                    switch edited.schedule {
                    case .steady(_, let revisions):
                        edited.schedule = .steady(window: window, revisions: revisions)
                        if changed, let comparison {
                            edited.schedule.applySteadyTarget(comparison, on: today, updatePastDays: updatePastDays)
                        }
                    case .ageStepped, .custom:
                        edited.schedule = editedSchedule
                    }
                }
            }
        } else {
            var goal = draft()
            goal.name = trimmedName
            saved = model.attempt { try model.store.addGoal(goal) }
        }
        if saved { dismiss() }
    }
}

private struct PresetButton: View {
    let title: LocalizedStringKey
    let detail: String
    let subject: GoalSubject
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                subject.icon(size: 32, categories: [])
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                    Text(verbatim: detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A target's value, or its minimum and maximum for a Range, in the Member's units.
private struct TargetFields: View {
    let label: Text
    let kind: ComparisonKind
    @Binding var target: TargetDraft
    let format: GoalValueFormat

    var body: some View {
        switch kind {
        case .atLeast, .atMost:
            GoalValueField(title: label, value: $target.low, format: format)
        case .range:
            GoalValueField(title: Text("\(label) min"), value: $target.low, format: format)
            GoalValueField(title: Text("\(label) max"), value: $target.high, format: format)
        }
    }
}

/// One canonical value, entered as a count, hours and minutes, an amount in fl oz or ml, or a Custom category's number.
private struct GoalValueField: View {
    let title: Text
    @Binding var value: Double?
    let format: GoalValueFormat

    var body: some View {
        switch format.unitKind {
        case .count:
            Stepper(value: Binding { Int((value ?? 0).rounded()) } set: { value = Double($0) }, in: 0...99) {
                LabeledContent {
                    Text(verbatim: format(value ?? 0))
                } label: {
                    title
                }
            }
        case .duration:
            let seconds = Int(value ?? 0)
            LabeledContent {
                HStack(spacing: 4) {
                    Picker("Hours", selection: Binding { seconds / 3600 } set: { value = Double($0 * 3600 + seconds % 3600) }) {
                        ForEach(0...24, id: \.self) { Text("\($0) h").tag($0) }
                    }
                    Picker("Minutes", selection: Binding { seconds % 3600 / 60 / 5 * 5 } set: { value = Double(seconds / 3600 * 3600 + $0 * 60) }) {
                        ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text("\($0) m").tag($0) }
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            } label: {
                title
            }
        case .volume:
            let unit = format.unitSystem.volume
            NumberField(
                title: title,
                value: Binding { value.map { unit.value(fromMetric: $0) } } set: { value = $0.map { unit.metric(from: $0) } },
                unit: unit.symbol
            )
        case .customNumber:
            NumberField(title: title, value: $value, unit: format.category?.unit)
        }
    }
}

/// Typed text, initialized from the binding so opening an editor in another unit system never rounds and rewrites an untouched value.
private struct NumberField: View {
    let title: Text
    @Binding var value: Double?
    let unit: String?
    @State private var text: String

    init(title: Text, value: Binding<Double?>, unit: String?) {
        self.title = title
        _value = value
        self.unit = unit
        _text = State(initialValue: Self.format(value.wrappedValue))
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                TextField(text: input, prompt: Text(verbatim: "0")) { title }
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                if let unit {
                    Text(verbatim: unit)
                        .foregroundStyle(.secondary)
                }
            }
        } label: {
            title
        }
        .onChange(of: value) { _, newValue in
            guard let newValue, newValue != Self.parse(text) else { return }
            text = Self.format(newValue)
        }
    }

    private var input: Binding<String> {
        Binding { text } set: { newText in
            text = newText
            value = Self.parse(newText)
        }
    }

    private static func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let number = try? Double(trimmed, format: .number), number.isFinite, number >= 0 else { return nil }
        return number
    }

    private static func format(_ value: Double?) -> String {
        guard let value else { return "" }
        return value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}

private enum SubjectChoice: Hashable {
    case feed, breastfeed, bottle, pumping, diaper, sleep
    case custom(CustomCategoryID)

    static let builtIn: [SubjectChoice] = [.feed, .breastfeed, .bottle, .pumping, .diaper, .sleep]

    init(_ subject: GoalSubject) {
        self =
            switch subject {
            case .feed: .feed
            case .breastfeed: .breastfeed
            case .bottle: .bottle
            case .pumping: .pumping
            case .diaper: .diaper
            case .sleep: .sleep
            case .custom(let id): .custom(id)
            }
    }

    var title: LocalizedStringKey {
        switch self {
        case .feed: "Feeds"
        case .breastfeed: "Breastfeeds"
        case .bottle: "Bottle feeds"
        case .pumping: "Pumping sessions"
        case .diaper: "Diaper changes"
        case .sleep: "Sleep"
        case .custom: "Custom"
        }
    }

    func goalSubject(diaper: DiaperGoalFilter, bottle: BottleGoalFilter) -> GoalSubject {
        switch self {
        case .feed: .feed
        case .breastfeed: .breastfeed
        case .bottle: .bottle(bottle)
        case .pumping: .pumping
        case .diaper: .diaper(diaper)
        case .sleep: .sleep
        case .custom(let id): .custom(id)
        }
    }
}

private enum ScheduleKind: Hashable {
    case steady, ageStepped, custom
}

private enum ComparisonKind: Hashable, CaseIterable {
    case atLeast, atMost, range

    init(_ comparison: GoalComparison) {
        self =
            switch comparison {
            case .atLeast: .atLeast
            case .atMost: .atMost
            case .range: .range
            }
    }

    var title: LocalizedStringKey {
        switch self {
        case .atLeast: "At least"
        case .atMost: "At most"
        case .range: "Range"
        }
    }
}

/// A target in canonical units. `low` is the value of At least and At most, and a Range's minimum.
/// `nil` represents a cleared numeric field so Save stays disabled instead of reusing an old digit.
private struct TargetDraft: Hashable {
    var low: Double?
    var high: Double?

    init(low: Double?, high: Double?) {
        self.low = low
        self.high = high
    }

    init(_ comparison: GoalComparison) {
        switch comparison {
        case .atLeast(let value), .atMost(let value): self.init(low: value, high: value)
        case .range(let minimum, let maximum): self.init(low: minimum, high: maximum)
        }
    }

    func withOrderedBounds() -> TargetDraft {
        guard let low else { return self }
        return TargetDraft(low: low, high: max(high ?? low, low))
    }

    func comparison(_ kind: ComparisonKind) -> GoalComparison? {
        switch kind {
        case .atLeast: low.map { .atLeast($0) }
        case .atMost: low.map { .atMost($0) }
        case .range:
            if let low, let high { .range(min: low, max: high) } else { nil }
        }
    }

    static func starting(_ unit: GoalUnitKind, unitSystem: UnitSystem) -> TargetDraft {
        switch unit {
        case .count: TargetDraft(low: 6, high: 8)
        case .duration: TargetDraft(low: 4 * 3600, high: 6 * 3600)
        case .volume:
            unitSystem == .imperial
                ? TargetDraft(low: DisplayUnit.fluidOunces.metric(from: 24), high: DisplayUnit.fluidOunces.metric(from: 32))
                : TargetDraft(low: 720, high: 960)
        case .customNumber: TargetDraft(low: 1, high: 2)
        }
    }
}

private struct StepDraft: Hashable, Identifiable {
    var dayNumber: Int
    var target: TargetDraft

    var id: Int { dayNumber }
}
