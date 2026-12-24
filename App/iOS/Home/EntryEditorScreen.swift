import BabylogCore
import SwiftUI

struct EntryEditorScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(EntryEditorPresentation.self) private var editorPresentation: EntryEditorPresentation?
    @Environment(\.dismiss) private var dismissSheet

    private func dismiss() {
        if let editorPresentation, editorPresentation.timerSheet != nil {
            editorPresentation.closeTimerSheet()
        } else {
            dismissSheet()
        }
    }

    private let babyID: BabyID
    /// The stored Entry as the editor last saw it. Changes made elsewhere merge in against it.
    @State private var existing: Entry?
    @State private var isGone = false
    @State private var showsDeletedNotice = false
    private let initialPayload: EntryPayload
    @State private var payload: EntryPayload
    @State private var notes: String
    @State private var conflict: TimerConflict?
    @State private var stampedStart: Date?
    @State private var lastStarted: Breast?
    @State private var liveStart: Date?
    /// A timer this editor started, which Discard deletes.
    @State private var startedHere: Entry?
    @State private var asksToDiscard = false
    @State private var baseline: EntryPayload?
    private let initialNotes: String

    init(logging payload: EntryPayload, for babyID: BabyID) {
        var payload = payload
        if case .bottle(var bottle) = payload, bottle.contents == nil {
            bottle.contents = .breastMilk
            payload = .bottle(bottle)
        }
        self.babyID = babyID
        _existing = State(initialValue: nil)
        initialPayload = payload
        _payload = State(initialValue: payload)
        _stampedStart = State(initialValue: payload.startedAt)
        _notes = State(initialValue: "")
        initialNotes = ""
    }

    init(editing entry: Entry) {
        babyID = entry.babyID
        _existing = State(initialValue: entry)
        initialPayload = entry.payload
        _payload = State(initialValue: entry.payload)
        _notes = State(initialValue: entry.notes)
        initialNotes = entry.notes
    }

    var body: some View {
        let context = self.context
        NavigationStack {
            EntryEditorContent(ctx: context)
                .environment(\.editorTint, context.kindTint)
                .navigationTitle(model.title(of: payload))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Discard") {
                            if hasChanges { asksToDiscard = true } else { dismiss() }
                        }
                        .tint(.primary)
                        .confirmationDialog(startedHere == nil ? "Discard your changes?" : "Discard this \(model.title(of: payload))?", isPresented: $asksToDiscard, titleVisibility: .visible) {
                            Button("Discard", role: .destructive, action: discard)
                            Button("Keep Editing", role: .cancel) {}
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: done)
                            .buttonStyle(.glassProminent)
                            .tint(context.kindTint)
                            .disabled(doneDisabled)
                    }
                    ToolbarItem(placement: .principal) {
                        EntryEditorTitle(ctx: context)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
                .onAppear {
                    // What a new Entry shows once its fields settle is what Discard compares against.
                    baseline = payload
                }
                .timerConflictPrompt($conflict, for: babyID) { entry in
                    if entry.payload.hasSides {
                        keepEditing(entry)
                    } else {
                        editorPresentation?.updateRunningTimer(entry.id)
                        dismiss()
                    }
                }
                .alert("This Entry was deleted", isPresented: $showsDeletedNotice) {
                    Button("OK") { dismiss() }
                }
                // A running timer's edits save as they're made, like its Side taps, so its Live Activity shows them
                // at once and a switch from the Live Activity merges onto them instead of being undone on Done. An edit
                // that isn't valid yet, such as one Side moved past another before the other moves, waits for Done.
                .onChange(of: payload) {
                    guard let existing, existing.payload.isRunning, payload.isRunning, payload != existing.payload, !isGone,
                          (try? payload.validateTimes(now: model.store.now)) != nil
                    else { return }
                    model.attempt { self.existing = try storeEdits(to: existing) }
                }
                .task(id: existing?.id) {
                    if case .breastfeed = payload {
                        lastStarted = try? model.store.lastStartedSide(for: babyID, excluding: existing?.id)
                    }
                    guard let id = existing?.id else { return }
                    refresh(id)
                    for await _ in model.store.changes() { refresh(id) }
                }
        }
    }

    private var context: EntryEditorContext {
        EntryEditorContext(
            payload: $payload,
            notes: $notes,
            existing: existing,
            title: model.title(of: payload),
            liveSides: liveSides,
            continueSides: continueSides,
            timing: timing,
            lastStarted: lastStarted,
            startAt: { side, date in startNew(on: side, at: date) },
            liveStart: $liveStart,
            unpickedStart: $stampedStart,
            delete: existing.flatMap { entry in
                model.permissions.canDelete(entry) ? {
                    isGone = true
                    editorPresentation?.updateRunningTimer(nil)
                    model.delete(entry)
                    dismiss()
                } : nil
            },
            startTimer: startKeepingOpen,
            endTimer: end,
            category: category,
            babyID: babyID
        )
    }

    /// Keeps every edit and closes. A running timer keeps running; a new session with Sides waits for a Side tap.
    private func done() {
        if existing == nil, payload.isRunning { start() } else { save() }
    }

    private var doneDisabled: Bool {
        if isGone { return true }
        if existing == nil, payload.isRunning { return payload.hasSides }
        return !payload.isRunning && !payload.canSave(notes: notes)
    }

    /// Starts a timer with no Sides and keeps the editor open on it.
    private func startKeepingOpen() {
        if payload.startedAt == stampedStart {
            payload = payload.with(.startTimer, now: model.store.now)
        }
        model.attempt {
            switch try model.startTimer(payload, for: babyID, notes: notes) {
            case .started(let entry): keepEditing(entry)
            case .conflict(let conflict): self.conflict = conflict
            }
        }
    }

    /// Compares a saved Entry with the store's latest, so a change made elsewhere, such as an Undo, isn't the Member's.
    private var hasChanges: Bool {
        if startedHere != nil { return true }
        if let existing { return payload != existing.payload || notes != existing.notes }
        return payload != (baseline ?? initialPayload) || notes != initialNotes
    }

    /// Drops the edits, and deletes a timer this editor started.
    private func discard() {
        if let startedHere {
            isGone = true
            editorPresentation?.updateRunningTimer(nil)
            model.delete(startedHere)
        }
        dismiss()
    }

    private var category: CustomCategory? {
        guard case .custom(let custom) = payload else { return nil }
        return model.customCategory(custom.categoryID)
    }

    private var timing: Binding<NewEntryTiming> {
        Binding { payload.newEntryTiming } set: {
            payload = payload.with($0, now: model.store.now)
            stampedStart = payload.startedAt
        }
    }

    /// Starts the timer from now, unless the Member set its start time themselves.
    private func start() {
        if payload.startedAt == stampedStart {
            payload = payload.with(.startTimer, now: model.store.now)
        }
        model.attempt {
            switch try model.startTimer(payload, for: babyID, notes: notes) {
            case .started(let entry):
                editorPresentation?.updateRunningTimer(entry.id)
                dismiss()
            case .conflict(let conflict): self.conflict = conflict
            }
        }
    }

    /// Big per-Side timers for a Breastfeed or Pumping session that runs, or is about to start from Start timer.
    private var liveSides: LiveSides? {
        guard payload.isRunning, !isGone else { return nil }
        let choices: [PumpingBreast]
        switch payload {
        case .breastfeed:
            choices = [.left, .right]
        case .pumping:
            choices = PumpingBreast.allCases
        default:
            return nil
        }
        return LiveSides(
            reading: existing == nil ? nil : TimerReading(payload),
            choices: choices,
            tint: payload.kind.descriptor.tint,
            lastStarted: lastStarted,
            tap: tapSide
        )
    }

    /// Big Side buttons that continue an ended timed Breastfeed or Pumping session after a break.
    private var continueSides: ContinueSides? {
        guard existing != nil, !isGone, !payload.isRunning else { return nil }
        let now = model.store.now
        let times: [PumpingBreast: TimeInterval]
        let choices: [PumpingBreast]
        switch payload {
        case .breastfeed(let breastfeed):
            guard let timer = breastfeed.timing.timer else { return nil }
            choices = [.left, .right]
            times = [.left: timer.elapsed(on: .left, at: now), .right: timer.elapsed(on: .right, at: now)]
        case .pumping(let pumping):
            guard let timer = pumping.timing.timer else { return nil }
            choices = PumpingBreast.allCases
            times = Dictionary(uniqueKeysWithValues: choices.map { ($0, timer.elapsed(on: $0, at: now)) })
        default:
            return nil
        }
        return ContinueSides(choices: choices, times: times, tint: payload.kind.descriptor.tint, tap: continueOn)
    }

    /// Keeps the Member's edits, then continues the ended session on `side` and keeps the editor open on it, now running.
    private func continueOn(_ side: PumpingBreast) {
        guard let existing else { return }
        let quickSide: QuickSide
        switch payload {
        case .breastfeed:
            guard let breast = Breast(rawValue: side.rawValue) else { return }
            quickSide = .breastfeed(breast)
        case .pumping:
            quickSide = .pumping(side)
        default:
            return
        }
        model.attempt {
            let saved = try storeEdits(to: existing)
            keepEditing(saved)
            switch try model.continueTimer(saved.id, on: quickSide) {
            case .started(let entry): keepEditing(entry)
            case .conflict(let conflict): self.conflict = conflict
            }
        }
    }

    private func tapSide(_ side: PumpingBreast) {
        guard let existing else {
            startNew(on: side)
            return
        }
        model.attempt {
            var haptic: Haptic?
            let updated: Entry = try model.store.transaction {
                let saved = try storeEdits(to: existing)
                guard let reading = TimerReading(saved.payload) else { return saved }
                if reading.sideTime(for: side).isRunning {
                    haptic = Haptic(.end)
                    return try model.store.perform(.end, on: saved.id)
                } else {
                    haptic = .sideSwitched
                    try model.store.play(saved.id, on: side)
                    return try model.store.entry(saved.id) ?? saved
                }
            }
            if let haptic { model.play(haptic) }
            keepEditing(updated)
        }
    }

    private func startNew(on side: PumpingBreast, at start: Date? = nil) {
        let now = start ?? model.store.now
        let started: EntryPayload
        switch payload {
        case .breastfeed(var breastfeed):
            guard let breast = Breast(rawValue: side.rawValue) else { return }
            breastfeed.timing = .timed(SideTimer(sides: [Side(breast: breast, start: now)]))
            started = .breastfeed(breastfeed)
        case .pumping(var pumping):
            pumping.timing = .timed(SideTimer(sides: [Side(breast: side, start: now)]))
            started = .pumping(pumping)
        default:
            return
        }
        model.attempt {
            switch try model.startTimer(started, for: babyID, notes: notes) {
            case .started(let entry): keepEditing(entry)
            case .conflict(let conflict): self.conflict = conflict
            }
        }
    }

    private func end() {
        guard let existing else { return }
        model.attempt {
            let ended = try model.store.transaction {
                let saved = try storeEdits(to: existing)
                return try model.store.perform(.end, on: saved.id)
            }
            model.play(Haptic(.end))
            keepEditing(ended)
        }
    }

    /// Turns this new-Entry editor into one editing `entry`, which now runs.
    private func keepEditing(_ entry: Entry) {
        // Every timer change moves the cards to their new places rather than jumping: starting slides the Now/Earlier
        // tabs away, ending folds the timer controls into the Side cards.
        withAnimation(.smooth(duration: 0.45)) {
            if existing == nil { startedHere = entry }
            existing = entry
            stampedStart = nil
            payload = entry.payload
            notes = entry.notes
        }
        let showsOnBar = entry.payload.isRunning || model.store.showsStoppedTimer(entry.id)
        editorPresentation?.updateRunningTimer(showsOnBar ? entry.id : nil)
    }

    /// Merges the stored Entry's latest changes into the editor, keeping the fields the Member edited.
    private func refresh(_ id: EntryID) {
        guard let base = existing, !isGone else { return }
        guard let latest = try? model.store.entry(id), latest.deletedAt == nil else {
            isGone = true
            editorPresentation?.updateRunningTimer(nil)
            showsDeletedNotice = true
            return
        }
        guard latest != base else { return }
        let merged = EntryEdit(payload: payload, notes: notes).merged(from: base, onto: latest)
        payload = merged.payload
        notes = merged.notes
        existing = latest
        let showsOnBar = merged.payload.isRunning || model.store.showsStoppedTimer(latest.id)
        editorPresentation?.updateRunningTimer(showsOnBar ? latest.id : nil)
    }

    private func save() {
        if let existing {
            refresh(existing.id)
            if isGone { return }
        }
        let saved = model.attempt {
            if let existing {
                try storeEdits(to: existing)
            } else {
                try model.store.log(payload, for: babyID, notes: notes)
            }
        }
        if saved {
            model.play(.logged)
            dismiss()
        }
    }
}

extension EntryEditorScreen {
    /// Saves the Member's edits onto the stored Entry, keeping changes made elsewhere since `existing`.
    @discardableResult
    fileprivate func storeEdits(to existing: Entry) throws -> Entry {
        let edit = EntryEdit(payload: payload, notes: notes)
        return try model.store.updateEntry(existing.id) {
            let merged = edit.merged(from: existing, onto: $0)
            $0.payload = merged.payload
            $0.notes = merged.notes
        }
    }
}

extension EntryPayload {
    /// A Breastfeed or Pumping session, which starts from a Side button instead of Start.
    fileprivate var hasSides: Bool {
        switch self {
        case .breastfeed, .pumping: true
        case .diaper, .bottle, .sleep, .measurement, .custom, .dose, .note: false
        }
    }

    fileprivate func canSave(notes: String) -> Bool {
        switch self {
        case .measurement(let measurement): measurement.value > 0
        case .note: !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .diaper, .breastfeed, .bottle, .pumping, .sleep, .custom, .dose: true
        }
    }
}
