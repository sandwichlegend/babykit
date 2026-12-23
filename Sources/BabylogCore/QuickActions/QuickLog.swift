import Foundation

/// A Side button inside a Breastfeed or Pumping session Quick action.
public enum QuickSide: Hashable, Sendable {
    case breastfeed(Breast)
    case pumping(PumpingBreast)

    public var timerKind: TimerKind {
        switch self {
        case .breastfeed: .side
        case .pumping: .pumping
        }
    }

    /// A new Entry on this Side at `now`: a running timer or a Moment, as the Member's Logging style says.
    public func newEntry(style: LoggingStyle, at now: Date) -> EntryPayload {
        switch (self, style[kind]) {
        case (.breastfeed(let breast), .timer): .breastfeed(Breastfeed(sides: [Side(breast: breast, start: now)]))
        case (.breastfeed(let breast), .moment): .breastfeed(Breastfeed(.moment(at: now, sides: [breast])))
        case (.pumping(let breast), .timer): .pumping(PumpingSession(sides: [Side(breast: breast, start: now)]))
        case (.pumping(let breast), .moment): .pumping(PumpingSession(.moment(at: now, sides: [breast])))
        }
    }

    /// What tapping this Side button does: puts the Baby's `running` timer of its kind on this Side,
    /// or else starts or logs this Side straight away.
    public func tap(running: Entry?, style: LoggingStyle, at now: Date) -> QuickLog {
        if let running { return .switchSide(running.id, to: self) }
        return QuickLog(newEntry(style: style, at: now))
    }

    private var kind: LoggingStyle.Kind {
        switch self {
        case .breastfeed: .breastfeed
        case .pumping: .pumping
        }
    }
}

/// What a Quick action does straight away, from a long-press or one of its Side buttons.
public enum QuickLog: Hashable, Sendable {
    /// Starts a Timed entry, unless one of its kind already runs for the Baby.
    case startTimer(EntryPayload)
    /// Logs an Entry that has no timer running: a Moment, a Bottle feed, a Diaper change.
    case log(EntryPayload)
    /// Puts the Baby's running Breastfeed or Pumping session on another Side.
    case switchSide(EntryID, to: QuickSide)
    /// Opens the editor, as a tap does.
    case openEditor

    init(_ payload: EntryPayload) {
        self = payload.isRunning ? .startTimer(payload) : .log(payload)
    }
}

/// What a Log widget button set to Log now did.
public enum LogNow: Equatable, Sendable {
    case logged(Entry)
    /// Logged nothing. The app opens the editor for the action instead.
    case openEditor

    public var entry: Entry? {
        if case .logged(let entry) = self { entry } else { nil }
    }
}

/// What a long-press on a Medication's Quick action does: logs the Baby's Default dose, or opens the editor
/// when the Baby has none, so the app never guesses an amount of medicine.
public enum DoseQuickLog: Hashable, Sendable {
    case log(amount: Double)
    case openEditor

    /// `nil` for an Archived Medication, which has no Quick action.
    public init?(_ medication: Medication, defaultDose: Double?) {
        guard !medication.isArchived else { return nil }
        self = defaultDose.map { .log(amount: $0) } ?? .openEditor
    }
}

/// What a Quick action asks before starting a session soon after the last one of its kind ended:
/// continue that one, or start a new one.
public struct ContinuePrompt: Hashable, Sendable {
    /// The ended Breastfeed or Pumping session to continue.
    public var ended: Entry
    /// The Side continuing starts on. `nil` for a tap, which opens the ended Entry's editor to pick one there.
    public var side: QuickSide?
    /// What starting a new one does: the Quick action's own tap, long-press, or Side button.
    public var new: QuickLog

    public init(ended: Entry, side: QuickSide?, new: QuickLog) {
        self.ended = ended
        self.side = side
        self.new = new
    }
}

extension QuickLog {
    /// Whether this tap, long-press, or Side button asks to continue `ended` first: it does when it would open
    /// the editor or start a timer of the same kind. Logging a Moment or switching a running timer's Side never asks.
    public func continuePrompt(for ended: Entry?) -> ContinuePrompt? {
        guard let ended else { return nil }
        switch self {
        case .openEditor:
            return ContinuePrompt(ended: ended, side: nil, new: self)
        case .startTimer(let payload):
            guard payload.kind == ended.kind, let side = payload.firstQuickSide else { return nil }
            return ContinuePrompt(ended: ended, side: side, new: self)
        case .log, .switchSide:
            return nil
        }
    }
}

extension EntryPayload {
    fileprivate var firstQuickSide: QuickSide? {
        switch self {
        case .breastfeed(let breastfeed): breastfeed.timing.breasts.first.map(QuickSide.breastfeed)
        case .pumping(let pumping): pumping.timing.breasts.first.map(QuickSide.pumping)
        case .diaper, .bottle, .sleep, .measurement, .custom, .dose, .note: nil
        }
    }
}

extension QuickAction {
    /// The kind of timer this Quick action starts, or `nil` for one that never runs a timer.
    public var timerKind: TimerKind? {
        switch self {
        case .breastfeed: .side
        case .pumping: .pumping
        case .sleep: .sleep
        case .custom(let id): .custom(id)
        case .bottle, .diaper, .measurement, .note, .dose: nil
        }
    }

    /// The Side buttons inside this Quick action: Left and Right for a Breastfeed, Both, Left, and Right
    /// for a Pumping session, and none for any other kind.
    public func sides(style: LoggingStyle) -> [QuickSide] {
        switch self {
        case .breastfeed: Breast.allCases.map(QuickSide.breastfeed)
        case .pumping: [.pumping(.both), .pumping(.left), .pumping(.right)]
        case .bottle, .diaper, .sleep, .measurement, .note, .custom, .dose: []
        }
    }

    /// Whether this Quick action spans a whole row on the Home Screen: one with two Side buttons does.
    public func isWide(style: LoggingStyle) -> Bool {
        sides(style: style).count > 1
    }
}

extension BabyLog {
    /// The Entry a Quick action's editor starts from now, which its long-press logs straight away. A kind that
    /// can be a Moment starts a timer or is a Moment as the Member's Logging style says.
    public func newEntry(_ action: QuickAction, style: LoggingStyle, for babyID: BabyID) throws -> EntryPayload {
        switch action {
        case .breastfeed:
            return QuickSide.breastfeed(try nextSide(for: babyID) ?? .left).newEntry(style: style, at: now)
        case .pumping:
            return QuickSide.pumping(.both).newEntry(style: style, at: now)
        case .sleep:
            return .sleep(Sleep(start: now))
        case .bottle:
            return .bottle(try newBottleFeed(for: babyID))
        case .diaper:
            return .diaper(try newDiaperChange(for: babyID))
        case .measurement:
            return .measurement(BabyMeasurement(at: now, kind: .weight, value: 0))
        case .note:
            return .note(Note(at: now))
        case .custom(let id):
            guard let category = try customCategory(id), category.deletedAt == nil else {
                throw StoreError.notFound(.customCategory, id: id.rawValue)
            }
            var entry = category.newEntry(at: now)
            if style[.custom(id)] == .moment { entry.timing = entry.timing.asMoment }
            return .custom(entry)
        case .dose(let id):
            return .dose(Dose(medicationID: id, at: now, amount: try defaultDose(of: id, for: babyID)))
        }
    }

    /// What a long-press on `action` does: logs its new Entry straight away, except a Measurement or Note, which
    /// needs a value or text and opens the editor as a tap does, and a Dose, which does as ``DoseQuickLog`` says.
    /// While a timer of its kind runs, a Moment style starts a timer instead, so the Member meets that timer
    /// rather than logging a Moment inside it.
    public func longPress(_ action: QuickAction, style: LoggingStyle, for babyID: BabyID) throws -> QuickLog {
        if action == .measurement || action == .note { return .openEditor }
        if case .dose(let id) = action {
            guard let decision = try doseQuickLog(id, for: babyID) else { throw MedicationError.archived }
            return switch decision {
            case .log(let amount): .log(.dose(Dose(medicationID: id, at: now, amount: amount)))
            case .openEditor: .openEditor
            }
        }
        var style = style
        if let kind = LoggingStyle.Kind(stored: action), let timerKind = action.timerKind,
           try runningTimer(timerKind, for: babyID) != nil {
            style[kind] = .timer
        }
        return QuickLog(try newEntry(action, style: style, for: babyID))
    }

    /// What a long-press on the Medication's Quick action does for the Baby. `nil` when the Medication is Archived.
    public func doseQuickLog(_ medicationID: MedicationID, for babyID: BabyID) throws -> DoseQuickLog? {
        guard let medication = try medication(medicationID) else { throw StoreError.notFound(.medication, id: medicationID.rawValue) }
        return DoseQuickLog(medication, defaultDose: try defaultDose(of: medicationID, for: babyID))
    }

    /// What a Log widget button set to Log now does: logs the Entry a long-press would log straight away.
    /// Logs nothing and returns `.openEditor` when the long-press would start a timer or open the editor instead.
    @discardableResult
    public func logNow(_ action: QuickAction, style: LoggingStyle, for babyID: BabyID) throws -> LogNow {
        guard case .log(let payload) = try longPress(action, style: style, for: babyID) else { return .openEditor }
        return .logged(try log(payload, for: babyID))
    }
}
