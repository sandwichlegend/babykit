import BabylogCore
import BabylogWatchCore
import SwiftUI
import WatchKit

/// The editor for one kind of Entry. It saves only what the Member set or saw, never an amount it made up.
struct WatchEntryEditorView: View {
    let model: WatchAppModel
    let action: QuickAction
    var initialBreast: Breast? = nil
    @State private var savedActionID: UUID?
    @State private var didUndoLocally = false

    var body: some View {
        if let family = model.family, let baby = model.selectedBaby {
            let style = family.style(for: action)
            let saver = WatchEditorSaver(
                model: model,
                savedActionID: $savedActionID,
                didUndoLocally: $didUndoLocally
            )
            editor(family: family, baby: baby, tint: style.tint, saver: saver)
                .tint(style.tint)
                .navigationTitle(Text(style.watchTitle))
                .onChange(of: model.state.undo?.actionID) { _, currentUndoID in
                    guard let savedActionID, currentUndoID != savedActionID else { return }
                    self.savedActionID = nil
                    if didUndoLocally {
                        didUndoLocally = false
                    } else if model.path.last == .editor(action, initialBreast) {
                        model.path.removeLast()
                    }
                }
        } else {
            VStack(spacing: 8) {
                Text("Choose a Baby first.").font(.footnote)
                Button("Choose") { model.sheet = .babyPicker }
            }
        }
    }

    @ViewBuilder
    private func editor(family: WatchFamilyState, baby: WatchBaby, tint: Color, saver: WatchEditorSaver) -> some View {
        switch action {
        case .diaper:
            DiaperEditor(saver: saver, tint: tint, contents: baby.suggestedDiaperContents)
        case .bottle:
            BottleEditor(saver: saver, tint: tint, unit: family.unitSystem.volume, baby: baby)
        case .breastfeed:
            BreastfeedEditor(saver: saver, tint: tint, side: initialBreast ?? baby.suggestedBreastSide, timed: family.loggingStyle[.breastfeed] == .timer)
        case .pumping:
            PumpingEditor(saver: saver, tint: tint, unit: family.unitSystem.volume, timed: family.loggingStyle[.pumping] == .timer)
        case .sleep:
            SleepEditor(saver: saver, tint: tint)
        case .measurement:
            MeasurementEditor(saver: saver, tint: tint, units: family.unitSystem)
        case .note:
            NoteEditor(saver: saver, tint: tint)
        case .dose(let id):
            if let medication = family.medication(id) {
                DoseEditor(saver: saver, tint: tint, baby: baby, medication: medication)
            } else {
                Text("This Medication was Archived on iPhone.").font(.footnote)
            }
        case .custom(let id):
            if let category = family.category(id) {
                CustomEditor(
                    saver: saver,
                    tint: tint,
                    category: category,
                    timed: category.mode == .timed && family.loggingStyle[.custom(id)] == .timer
                )
            } else {
                Text("This Custom category was deleted on iPhone.").font(.footnote)
            }
        }
    }
}

/// Saves Moments in place (morphing Save into Saved · Undo) and navigates immediately for started timers.
@MainActor
private struct WatchEditorSaver {
    let model: WatchAppModel
    @Binding var savedActionID: UUID?
    @Binding var didUndoLocally: Bool

    var isSaved: Bool {
        guard let savedActionID else { return false }
        return model.state.undo?.actionID == savedActionID
    }

    func log(_ work: (WatchLocalEngine, Date) throws -> WatchPendingAction) {
        guard let saved = model.change(work) else { return }
        WKInterfaceDevice.current().play(.success)
        if model.state.undo?.actionID == saved.actionID {
            didUndoLocally = false
            savedActionID = saved.actionID
        } else {
            model.path = []
        }
    }

    func startTimer(_ work: (WatchLocalEngine, Date) throws -> WatchStartResult) {
        switch model.change(work) {
        case .started?:
            savedActionID = nil
            model.path = []
        case .alreadyRunning(let timer)?:
            savedActionID = nil
            model.showTimer(timer.entryID)
        case nil:
            break
        }
    }

    func undo() {
        guard let id = savedActionID else { return }
        didUndoLocally = true
        if model.undoIfMatching(id) {
            WKInterfaceDevice.current().play(.click)
            savedActionID = nil
        } else {
            didUndoLocally = false
            savedActionID = nil
        }
    }
}

private struct WatchTimeField: View {
    var title: LocalizedStringResource = "Time"
    @Binding var minutesAgo: Int
    @State private var isPicking = false

    private static let presets = [0, 5, 10, 20, 30, 60]

    var body: some View {
        Button {
            isPicking = true
        } label: {
            HStack {
                Text(title)
                Spacer(minLength: 4)
                Text(Self.label(minutesAgo))
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Change when it happened"))
        .sheet(isPresented: $isPicking) {
            List {
                Stepper(value: $minutesAgo, in: 0...720) {
                    Text(Self.label(minutesAgo))
                        .font(.system(.title3, design: .rounded, weight: .semibold).monospacedDigit())
                        .frame(maxWidth: .infinity)
                }
                Section {
                    ForEach(Self.presets, id: \.self) { minutes in
                        Button {
                            minutesAgo = minutes
                            isPicking = false
                        } label: {
                            HStack {
                                Text(Self.label(minutes))
                                Spacer()
                                if minutes == minutesAgo {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                        .accessibilityAddTraits(minutes == minutesAgo ? .isSelected : [])
                    }
                }
            }
            .navigationTitle(Text(title))
        }
    }

    static func label(_ minutes: Int) -> String {
        guard minutes > 0 else { return String(localized: "Now") }
        let duration = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return String(localized: "\(duration) ago")
    }

    static func time(minutesAgo: Int, now: Date) -> Date {
        now.addingTimeInterval(-Double(minutesAgo) * 60)
    }
}

/// Borderless hero numeric adjuster: Digital Crown + native Liquid Glass − / + circles + tap to type.
private struct WatchNumberField: View {
    let title: LocalizedStringResource
    let unit: String?
    let step: Double
    var maxValue: Double = 500
    var autoFocus: Bool = true
    @Binding var value: Double?
    @State private var crownValue: Double = 0
    @State private var lastSyncedCrown: Double = 0
    @State private var isTyping = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button {
                adjust(by: -step)
            } label: {
                Image(systemName: "minus")
                    .font(.body.weight(.bold))
                    .foregroundStyle((value ?? 0) <= 0 ? Color.secondary : Color.white)
                    .frame(width: 38, height: 38)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .disabled((value ?? 0) <= 0)
            .accessibilityLabel(Text("Decrease \(title)"))

            Button {
                isTyping = true
            } label: {
                VStack(spacing: 0) {
                    Text(value.map(Self.format) ?? "—")
                        .font(.system(size: 36, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    if let unit, !unit.isEmpty {
                        Text(unit)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusable(true)
            .focused($isFocused)
            .digitalCrownRotation(
                $crownValue,
                from: 0,
                through: maxValue,
                by: step,
                sensitivity: .medium,
                isContinuous: false,
                isHapticFeedbackEnabled: true
            )
            .accessibilityLabel(Text(title))
            .accessibilityValue(Text(value.map { "\(Self.format($0)) \(unit ?? "")" } ?? "Not set"))
            .accessibilityHint(Text("Rotate Digital Crown or tap to type"))

            Button {
                adjust(by: step)
            } label: {
                Image(systemName: "plus")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Increase \(title)"))
        }
        .padding(.vertical, 6)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
        .onAppear {
            let target = value ?? 0
            lastSyncedCrown = target
            crownValue = target
            if autoFocus {
                isFocused = true
            }
        }
        .onChange(of: crownValue) { _, next in
            guard next != lastSyncedCrown else { return }
            let snapped = (next / step).rounded() * step
            let clamped = max(0, snapped)
            lastSyncedCrown = clamped
            if clamped == 0, value == nil { return }
            value = clamped > 0 ? clamped : nil
        }
        .onChange(of: value) { _, next in
            let target = next ?? 0
            if crownValue != target {
                lastSyncedCrown = target
                crownValue = target
            }
        }
        .sheet(isPresented: $isTyping) {
            WatchNumericInputSheet(title: title, unit: unit, value: $value)
        }
    }

    private func adjust(by delta: Double) {
        let current = value ?? 0
        let raw = max(0, current + delta)
        let snapped = (raw / step).rounded() * step
        lastSyncedCrown = snapped
        crownValue = snapped
        value = snapped > 0 ? snapped : nil
    }

    static func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
    }
}

/// Dedicated numeric input sheet distinguishing blank (omitted) from invalid text.
private struct WatchNumericInputSheet: View {
    let title: LocalizedStringResource
    let unit: String?
    @Binding var value: Double?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private enum Parsed {
        case blank
        case valid(Double)
        case invalid
    }

    private var parsed: Parsed {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .blank }
        guard let number = try? Double(trimmed, format: .number), number.isFinite, number > 0 else {
            return .invalid
        }
        return .valid(number)
    }

    private var canApply: Bool {
        if case .invalid = parsed { return false }
        return true
    }

    var body: some View {
        List {
            TextField(unit ?? String(localized: "Amount"), text: $text)
            if case .invalid = parsed {
                Text("Enter a number above zero.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            Button("Done") {
                switch parsed {
                case .blank:
                    value = nil
                    dismiss()
                case .valid(let number):
                    value = number
                    dismiss()
                case .invalid:
                    break
                }
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .disabled(!canApply)
            .listRowBackground(Color.clear)
        }
        .navigationTitle(Text(title))
        .onAppear { text = value.map(WatchNumberField.format) ?? "" }
    }
}

/// Primary Save/Start capsule that morphs in place into Saved · Undo after saving a Moment.
private struct SaveOrUndoButton: View {
    var title: LocalizedStringResource = "Save"
    var tint: Color
    var isEnabled = true
    let saver: WatchEditorSaver
    let action: () -> Void

    var body: some View {
        Group {
            if saver.isSaved {
                Button {
                    saver.undo()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.footnote.weight(.bold))
                        Text("Saved · Undo")
                            .font(.body.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .glassEffect(.regular.tint(.orange).interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Undo"))
            } else {
                Button(action: action) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .glassEffect(.regular.tint(tint).interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
                .opacity(isEnabled ? 1 : 0.45)
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
    }
}

private struct DiaperEditor: View {
    let saver: WatchEditorSaver
    let tint: Color
    @State var contents: DiaperContents
    @State private var minutesAgo = 0

    private static let choices: [DiaperContents] = [.wet, .both, .dirty]

    var body: some View {
        List {
            HStack(spacing: 6) {
                ForEach(Self.choices, id: \.self) { choice in
                    diaperTile(choice)
                }
            }
            .disabled(saver.isSaved)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            SaveOrUndoButton(tint: tint, saver: saver, action: commit)

            WatchTimeField(minutesAgo: $minutesAgo)
                .disabled(saver.isSaved)
        }
    }

    private func diaperTile(_ choice: DiaperContents) -> some View {
        let isSelected = contents == choice
        return Button {
            contents = choice
        } label: {
            VStack(spacing: 5) {
                DiaperGlyph(state: .init(choice), monochrome: isSelected ? .white : nil)
                    .frame(width: 24, height: 24)
                Text(choice.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .glassEffect(
                isSelected ? .regular.tint(tint) : .regular.interactive(),
                in: .rect(cornerRadius: 16, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func commit() {
        let selected = contents
        let ago = minutesAgo
        saver.log { engine, now in try engine.logDiaper(selected, at: WatchTimeField.time(minutesAgo: ago, now: now), now: now) }
    }
}

private struct BottleEditor: View {
    let saver: WatchEditorSaver
    let tint: Color
    let unit: DisplayUnit
    @State private var amount: Double?
    @State private var contents: BottleContents?
    @State private var minutesAgo = 0

    init(saver: WatchEditorSaver, tint: Color, unit: DisplayUnit, baby: WatchBaby) {
        self.saver = saver
        self.tint = tint
        self.unit = unit
        _amount = State(initialValue: baby.latestBottleAmountML.map { Volume(milliliters: $0).value(in: unit) })
        _contents = State(initialValue: baby.latestBottleContents)
    }

    var body: some View {
        List {
            WatchNumberField(
                title: "Amount",
                unit: unit.symbol,
                step: unit == .milliliters ? 10 : 0.5,
                maxValue: unit == .milliliters ? 400 : 14,
                value: $amount
            )
            .disabled(saver.isSaved)

            SaveOrUndoButton(tint: tint, saver: saver, action: commit)

            Picker("Milk", selection: $contents) {
                Text("Not set").tag(BottleContents?.none)
                ForEach(BottleContents.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            .disabled(saver.isSaved)

            WatchTimeField(minutesAgo: $minutesAgo)
                .disabled(saver.isSaved)
        }
    }

    private func commit() {
        let volume = amount.map { Volume($0, unit) }
        let milk = contents
        let ago = minutesAgo
        saver.log { engine, now in
            try engine.logBottle(
                amount: volume,
                contents: milk,
                at: WatchTimeField.time(minutesAgo: ago, now: now),
                now: now
            )
        }
    }
}

private struct BreastfeedEditor: View {
    let saver: WatchEditorSaver
    let tint: Color
    @State var side: Breast
    @State var timed: Bool
    @State private var minutesAgo = 0

    var body: some View {
        List {
            Picker("Side", selection: $side) {
                ForEach(Breast.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .disabled(saver.isSaved)

            SaveOrUndoButton(title: timed ? "Start" : "Save", tint: tint, saver: saver, action: commit)

            Toggle("Timer", isOn: $timed)
                .disabled(saver.isSaved)

            WatchTimeField(title: timed ? "Started" : "Time", minutesAgo: $minutesAgo)
                .disabled(saver.isSaved)
        }
    }

    private func commit() {
        let side = side
        let timed = timed
        let ago = minutesAgo
        if timed {
            saver.startTimer { engine, now in try engine.startBreastfeed(on: side, at: WatchTimeField.time(minutesAgo: ago, now: now), now: now) }
        } else {
            saver.log { engine, now in try engine.logBreastfeedMoment(sides: [side], at: WatchTimeField.time(minutesAgo: ago, now: now), now: now) }
        }
    }
}

private struct PumpingEditor: View {
    let saver: WatchEditorSaver
    let tint: Color
    let unit: DisplayUnit
    @State var timed: Bool
    @State private var side = PumpingBreast.start
    @State private var amount: Double?
    @State private var minutesAgo = 0

    init(saver: WatchEditorSaver, tint: Color, unit: DisplayUnit, timed: Bool) {
        self.saver = saver
        self.tint = tint
        self.unit = unit
        _timed = State(initialValue: timed)
    }

    var body: some View {
        List {
            Picker("Side", selection: $side) {
                ForEach([PumpingBreast.left, .both, .right], id: \.self) { Text($0.title).tag($0) }
            }
            .disabled(saver.isSaved)

            SaveOrUndoButton(title: timed ? "Start" : "Save", tint: tint, saver: saver, action: commit)

            if !timed {
                WatchNumberField(
                    title: "Amount (optional)",
                    unit: unit.symbol,
                    step: unit == .milliliters ? 10 : 0.5,
                    maxValue: unit == .milliliters ? 400 : 14,
                    autoFocus: false,
                    value: $amount
                )
                .disabled(saver.isSaved)
            }

            Toggle("Timer", isOn: $timed)
                .disabled(saver.isSaved)

            WatchTimeField(title: timed ? "Started" : "Time", minutesAgo: $minutesAgo)
                .disabled(saver.isSaved)
        }
    }

    private func commit() {
        let side = side
        let timed = timed
        let ago = minutesAgo
        if timed {
            saver.startTimer { engine, now in try engine.startPumping(on: side, at: WatchTimeField.time(minutesAgo: ago, now: now), now: now) }
        } else {
            let amounts = amount.map { [side: Volume($0, unit)] } ?? [:]
            saver.log { engine, now in
                try engine.logPumpingMoment(sides: [side], amounts: amounts, at: WatchTimeField.time(minutesAgo: ago, now: now), now: now)
            }
        }
    }
}

private struct SleepEditor: View {
    let saver: WatchEditorSaver
    let tint: Color
    @State private var location: SleepLocation?
    @State private var minutesAgo = 0

    var body: some View {
        List {
            WatchTimeField(title: "Fell asleep", minutesAgo: $minutesAgo)

            SaveOrUndoButton(title: "Start", tint: tint, saver: saver, action: commit)

            Picker("Where", selection: $location) {
                Text("Not set").tag(SleepLocation?.none)
                ForEach(SleepLocation.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
        }
    }

    private func commit() {
        let location = location
        let ago = minutesAgo
        saver.startTimer { engine, now in try engine.startSleep(at: WatchTimeField.time(minutesAgo: ago, now: now), location: location, now: now) }
    }
}

private struct MeasurementEditor: View {
    let saver: WatchEditorSaver
    let tint: Color
    let units: UnitSystem
    @State private var kind = MeasurementKind.weight
    @State private var value: Double?
    @State private var pounds: Double?
    @State private var ounces: Double?
    @State private var minutesAgo = 0

    private var format: MeasurementEntryFormat { units.entryFormat(for: kind) }

    /// The value in kilograms or centimeters, or `nil` until it is a number above zero.
    private var metric: Double? {
        let metric: Double?
        switch format {
        case .single(let unit):
            metric = value.map(unit.metric(from:))
        case .poundsOunces:
            metric = pounds == nil && ounces == nil ? nil : PoundsOunces(pounds: Int(pounds ?? 0), ounces: ounces ?? 0).kilograms
        }
        return metric.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
    }

    var body: some View {
        List {
            Picker("Measure", selection: $kind) {
                ForEach(MeasurementKind.allCases, id: \.self) { Text($0.shortTitle).tag($0) }
            }
            .disabled(saver.isSaved)

            switch format {
            case .single(let unit):
                WatchNumberField(title: "Value", unit: unit.symbol, step: unit == .kilograms ? 0.05 : 0.5, maxValue: 200, value: $value)
                    .disabled(saver.isSaved)
            case .poundsOunces:
                WatchNumberField(title: "Pounds", unit: DisplayUnit.pounds.symbol, step: 1, maxValue: 50, value: $pounds)
                    .disabled(saver.isSaved)
                WatchNumberField(title: "Ounces", unit: "oz", step: 0.5, maxValue: 16, autoFocus: false, value: $ounces)
                    .disabled(saver.isSaved)
            }

            SaveOrUndoButton(tint: tint, isEnabled: metric != nil, saver: saver, action: commit)

            WatchTimeField(minutesAgo: $minutesAgo)
                .disabled(saver.isSaved)
        }
        .onChange(of: kind) {
            value = nil
            pounds = nil
            ounces = nil
        }
    }

    private func commit() {
        guard let metric else { return }
        let kind = kind
        let unit: DisplayUnit = kind == .weight ? .kilograms : .centimeters
        let ago = minutesAgo
        saver.log { engine, now in
            try engine.logMeasurement(kind, value: metric, unit: unit, at: WatchTimeField.time(minutesAgo: ago, now: now), now: now)
        }
    }
}

private struct NoteEditor: View {
    let saver: WatchEditorSaver
    let tint: Color
    @State private var text = ""
    @State private var minutesAgo = 0

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            TextField("Dictate or type", text: $text, axis: .vertical)
                .disabled(saver.isSaved)

            SaveOrUndoButton(tint: tint, isEnabled: !trimmed.isEmpty, saver: saver, action: commit)

            WatchTimeField(minutesAgo: $minutesAgo)
                .disabled(saver.isSaved)
        }
    }

    private func commit() {
        let note = trimmed
        guard !note.isEmpty else { return }
        let ago = minutesAgo
        saver.log { engine, now in try engine.logNote(note, at: WatchTimeField.time(minutesAgo: ago, now: now), now: now) }
    }
}

private struct DoseEditor: View {
    let saver: WatchEditorSaver
    let tint: Color
    let baby: WatchBaby
    let medication: WatchMedication
    @State private var amount: Double?
    @State private var minutesAgo = 0

    init(saver: WatchEditorSaver, tint: Color, baby: WatchBaby, medication: WatchMedication) {
        self.saver = saver
        self.tint = tint
        self.baby = baby
        self.medication = medication
        _amount = State(initialValue: baby.defaultDoses[medication.id])
    }

    var body: some View {
        List {
            Text("\(baby.name) · \(medication.name)")
                .font(.footnote)
                .foregroundStyle(.secondary)

            WatchNumberField(
                title: "Amount",
                unit: medication.unit.label,
                step: medication.unit == .milliliters ? 0.5 : 1,
                maxValue: 100,
                value: $amount
            )
            .disabled(saver.isSaved)

            SaveOrUndoButton(tint: tint, isEnabled: (amount ?? 0) > 0, saver: saver, action: commit)

            WatchTimeField(minutesAgo: $minutesAgo)
                .disabled(saver.isSaved)
        }
    }

    private func commit() {
        guard let amount, amount > 0 else { return }
        let id = medication.id
        let ago = minutesAgo
        saver.log { engine, now in try engine.logDose(id, amount: amount, at: WatchTimeField.time(minutesAgo: ago, now: now), now: now) }
    }
}

private struct CustomEditor: View {
    let saver: WatchEditorSaver
    let tint: Color
    let category: WatchCustomCategory
    @State var timed: Bool
    @State private var value: Double?
    @State private var minutesAgo = 0

    var body: some View {
        List {
            if category.tracksNumber {
                WatchNumberField(title: "Value (optional)", unit: category.unit, step: 1, maxValue: 1000, value: $value)
                    .disabled(saver.isSaved)
            }

            SaveOrUndoButton(title: timed ? "Start" : "Save", tint: tint, saver: saver, action: commit)

            if category.mode == .timed {
                Toggle("Timer", isOn: $timed)
                    .disabled(saver.isSaved)
            }

            WatchTimeField(title: timed ? "Started" : "Time", minutesAgo: $minutesAgo)
                .disabled(saver.isSaved)
        }
    }

    private func commit() {
        let id = category.id
        let value = category.tracksNumber ? value : nil
        let timed = timed
        let ago = minutesAgo
        if timed {
            saver.startTimer { engine, now in try engine.startCustomTimer(id, value: value, at: WatchTimeField.time(minutesAgo: ago, now: now), now: now) }
        } else {
            saver.log { engine, now in try engine.logCustomMoment(id, value: value, at: WatchTimeField.time(minutesAgo: ago, now: now), now: now) }
        }
    }
}
