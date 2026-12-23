import Foundation

/// What a One activity widget tracks, as a parent set it in Edit Widget.
public enum ActivityWidgetSetting: Hashable, Sendable {
    case breastfeed
    case pumping
    case sleep
    case diaper(DiaperSetting)
    /// `nil` logs the amount of the Baby's last Bottle feed that recorded one.
    case bottle(amount: Volume?)
    /// `quantity` is what a Moment logs for a category that tracks a number. Without one, the widget opens the editor.
    case custom(CustomCategoryID, quantity: Double?)
    case dose(MedicationID)
}

/// The two units a widget's Bottle amount is set in.
public enum BottleUnit: String, Hashable, Sendable, CaseIterable {
    case milliliters = "ml"
    case fluidOunces = "floz"

    public init(_ system: UnitSystem) {
        self = system.volume == .fluidOunces ? .fluidOunces : .milliliters
    }

    public var displayUnit: DisplayUnit {
        switch self {
        case .milliliters: .milliliters
        case .fluidOunces: .fluidOunces
        }
    }
}

/// A Bottle amount kept in the unit it was set in, so a change to the Member's units never turns 120 ml into 120 fl oz.
public struct BottleAmount: Hashable, Sendable {
    public let value: Double
    public let unit: BottleUnit

    public init?(_ value: Double, _ unit: BottleUnit) {
        guard value == value.rounded(toFractionDigits: unit.displayUnit.fractionDigits),
              Volume(value, unit.displayUnit).isUsableForOneTapBottle else { return nil }
        self.value = value
        self.unit = unit
    }

    public var volume: Volume { Volume(value, unit.displayUnit) }
}

/// A widget's Bottle amount setting. Left empty, the widget logs the Baby's last Bottle feed amount.
public enum BottleAmountChoice: Hashable, Sendable {
    case mostRecent
    case fixed(BottleAmount)

    /// Common bottle sizes in the Member's unit, after Most recent.
    public static func suggested(for units: UnitSystem) -> [BottleAmountChoice] {
        let unit = BottleUnit(units)
        let values: [Double] = switch unit {
        case .milliliters: [30, 45, 60, 75, 90, 105, 120, 135, 150, 165, 180, 210, 240, 270, 300]
        case .fluidOunces: Array(stride(from: 1, through: 10, by: 0.5))
        }
        return [.mostRecent] + values.compactMap { BottleAmount($0, unit).map(Self.fixed) }
    }

    /// What a parent typed, such as "4", "4.5 oz", or "120ml". A bare number reads in the Member's unit first.
    public static func matching(_ text: String, units system: UnitSystem) -> [BottleAmountChoice] {
        let input = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let number = input.prefix { $0.isNumber || $0 == "." || $0 == "," }
        guard let value = Double(number.replacingOccurrences(of: ",", with: ".")) else { return [] }
        let suffix = input.dropFirst(number.count).trimmingCharacters(in: .whitespaces)
        let units: [BottleUnit]
        switch suffix {
        case "ml": units = [.milliliters]
        case "oz", "fl oz", "floz": units = [.fluidOunces]
        case "": units = BottleUnit(system) == .milliliters ? [.milliliters, .fluidOunces] : [.fluidOunces, .milliliters]
        default: return []
        }
        return units.compactMap { BottleAmount(value, $0).map(Self.fixed) }
    }

    // Older App Intents can return the picker’s mL as ML (megaliters).
    public static func legacyVolume(_ saved: Measurement<UnitVolume>) -> Volume {
        let ml = saved.unit == .megaliters ? saved.value : saved.converted(to: .milliliters).value
        return Volume(milliliters: ml)
    }

    /// Choosing Most recent overrides any fixed amount saved by an older widget.
    public static func amount(chosen: BottleAmountChoice?, saved: Volume?) -> Volume? {
        switch chosen {
        case .fixed(let amount)?: amount.volume
        case .mostRecent?: nil
        case nil: saved.flatMap { $0.milliliters.isFinite && $0.milliliters > 0 ? $0 : nil }
        }
    }

    public var storageKey: String {
        switch self {
        case .mostRecent: "recent"
        case .fixed(let amount):
            "\(amount.unit.rawValue):" + (amount.value == amount.value.rounded() ? String(Int(amount.value)) : String(amount.value))
        }
    }

    public init?(storageKey: String) {
        if storageKey == "recent" {
            self = .mostRecent
            return
        }
        let parts = storageKey.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let unit = BottleUnit(rawValue: parts[0]), let value = Double(parts[1]),
              let amount = BottleAmount(value, unit) else { return nil }
        self = .fixed(amount)
    }
}

public enum DiaperSetting: Hashable, Sendable {
    /// The contents of the Baby's last Diaper change, or Wet before the first.
    case mostRecent
    case fixed(DiaperContents)
}

/// How long ago something happened, for a widget's clock.
public enum WidgetClock: Hashable, Sendable {
    case none
    case since(Date)
    case running(TimerReading)

    /// When the widget switches from hours and minutes to days and hours.
    public static func dayBoundary(since date: Date) -> Date {
        date.addingTimeInterval(24 * 60 * 60)
    }

    public static func nextDayBoundary(after now: Date, for dates: [Date]) -> Date? {
        dates.map(dayBoundary(since:)).filter { $0 > now }.min()
    }

    /// Time since `latest` started, or the elapsed time while it runs. A Sleep counts from its end, so the clock reads how long the Baby has been awake.
    public init(_ latest: Entry?) {
        guard let latest else {
            self = .none
            return
        }
        if latest.payload.isRunning, let reading = TimerReading(latest.payload) {
            self = .running(reading)
        } else if case .sleep = latest.payload, let end = latest.payload.endedAt {
            self = .since(end)
        } else {
            self = .since(latest.startedAt)
        }
    }

    public var isRunning: Bool {
        if case .running = self { true } else { false }
    }
}

/// One Entry a widget button logs straight away.
public enum WidgetLog: Hashable, Sendable {
    case diaper(DiaperContents)
    case bottle(Volume)
    /// `value` is `nil` for a category that tracks no number.
    case custom(CustomCategoryID, value: Double?)
    case dose(MedicationID, amount: Double)

    public var action: QuickAction {
        switch self {
        case .diaper: .diaper
        case .bottle: .bottle
        case .custom(let id, _): .custom(id)
        case .dose(let id, _): .dose(id)
        }
    }

    /// Whether `entry` is what this button logs, so a second tap on a widget that hasn't redrawn yet logs nothing.
    func matches(_ entry: Entry) -> Bool {
        switch (self, entry.payload) {
        case (.diaper(let contents), .diaper(let diaper)): diaper.contents == contents
        case (.bottle(let amount), .bottle(let bottle)): bottle.amount == amount
        case (.custom(let id, let value), .custom(let custom)): custom.categoryID == id && custom.value == value
        case (.dose(let id, let amount), .dose(let dose)): dose.medicationID == id && dose.amount == amount
        default: false
        }
    }
}

/// What a widget button does. The widget decides it when it draws, from what it shows, so a second tap before
/// it redraws repeats the same command and changes nothing more.
public enum WidgetCommand: Hashable, Sendable {
    /// Starts a timer, or leaves the running one as it is. `.side` starts a Breastfeed on the suggested next Side.
    case start(TimerKind)
    case startSide(Breast)
    case switchSide(Breast)
    case end(TimerKind)
    case log(WidgetLog)
    /// Opens the editor for a new Entry, when the widget has no amount it may log by itself.
    case openEditor(QuickAction)
}

/// What a One activity widget shows for one Baby, and what tapping it does.
public struct ActivityWidgetState: Hashable, Sendable {
    public enum Subject: Hashable, Sendable {
        /// `side` is the running Side, or the suggested next one while idle. `nil` before the first Breastfeed.
        case breastfeed(side: Breast?)
        case pumping
        case sleep
        /// What a tap on the round widget logs.
        case diaper(DiaperContents)
        case bottle(Volume?)
        case custom(CustomCategory, quantity: Double?)
        case dose(Medication, amount: Double?)
    }

    public var babyID: BabyID
    public var babyName: String
    public var subject: Subject
    public var clock: WidgetClock
    /// What tapping the round widget, or the one button on the rectangular one, does.
    public var command: WidgetCommand
    /// The newest Entry of what the widget tracks when it drew. A log command passes it back, so a repeated tap is caught.
    public var latestEntryID: EntryID?

    public init(babyID: BabyID, babyName: String, subject: Subject, clock: WidgetClock, command: WidgetCommand, latestEntryID: EntryID?) {
        self.babyID = babyID
        self.babyName = babyName
        self.subject = subject
        self.clock = clock
        self.command = command
        self.latestEntryID = latestEntryID
    }

    public var action: QuickAction {
        switch subject {
        case .breastfeed: .breastfeed
        case .pumping: .pumping
        case .sleep: .sleep
        case .diaper: .diaper
        case .bottle: .bottle
        case .custom(let category, _): .custom(category.id)
        case .dose(let medication, _): .dose(medication.id)
        }
    }

    /// The Side button on a Breastfeed widget: stops the feed on the Side it runs on, and otherwise starts or switches to its Side.
    public func sideCommand(_ breast: Breast) -> WidgetCommand {
        guard case .running = clock else { return .startSide(breast) }
        if case .breastfeed(breast) = subject { return .end(.side) }
        return .switchSide(breast)
    }
}

/// What a widget command did.
public enum WidgetOutcome: Hashable, Sendable {
    /// Started, switched, or ended a timer, or found it already so.
    case changed
    case logged(Entry)
    case repeated
    case staleTimer
    case openEditor(QuickAction)
}

public enum WidgetError: Error, Equatable {
    /// The widget's Custom category or Medication was deleted, Archived, or belongs to another Family.
    case unavailable
}

extension BabyLog {
    // Cover the checkmark even after a refresh. Allow longer for an old button still waiting for WidgetKit to redraw.
    private static let confirmationWindow: TimeInterval = 2
    private static let staleButtonWindow: TimeInterval = 15

    /// What a One activity widget set to `setting` shows for the Baby. Throws `WidgetError.unavailable` when its Custom
    /// category or Medication can't be logged for this Baby.
    public func activityWidget(_ setting: ActivityWidgetSetting, for babyID: BabyID) throws -> ActivityWidgetState {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        func state(_ subject: ActivityWidgetState.Subject, _ latest: Entry?, _ command: WidgetCommand) -> ActivityWidgetState {
            ActivityWidgetState(babyID: babyID, babyName: baby.name, subject: subject, clock: WidgetClock(latest), command: command, latestEntryID: latest?.id)
        }
        func timer(_ kind: TimerKind, _ subject: ActivityWidgetState.Subject, latest: () throws -> Entry?) throws -> ActivityWidgetState {
            if let running = try runningTimer(kind, for: babyID) { return state(subject, running, .end(kind)) }
            return try state(subject, latest(), .start(kind))
        }

        switch setting {
        case .breastfeed:
            if let running = try runningTimer(.side, for: babyID) {
                return state(.breastfeed(side: running.payload.runningBreast), running, .end(.side))
            }
            let next = try nextSide(for: babyID)
            let latest = try latestEntry(for: babyID, kind: .breastfeed)
            return state(.breastfeed(side: next), latest, next.map(WidgetCommand.startSide) ?? .start(.side))
        case .pumping:
            return try timer(.pumping, .pumping) { try latestEntry(for: babyID, kind: .pumping) }
        case .sleep:
            return try timer(.sleep, .sleep) { try latestEntry(for: babyID, kind: .sleep) }
        case .diaper(let choice):
            let latest = try latestEntry(for: babyID, kind: .diaper)
            let contents: DiaperContents = switch (choice, latest?.payload) {
            case (.fixed(let contents), _): contents
            case (.mostRecent, .diaper(let last)?): last.contents
            case (.mostRecent, _): .wet
            }
            return state(.diaper(contents), latest, .log(.diaper(contents)))
        case .bottle(let fixed):
            let candidate = try fixed ?? newBottleFeed(for: babyID).amount
            let amount = candidate.flatMap { $0.isUsableForOneTapBottle ? $0 : nil }
            let latest = try latestEntry(for: babyID, kind: .bottle)
            return state(.bottle(amount), latest, amount.map { .log(.bottle($0)) } ?? .openEditor(.bottle))
        case .custom(let id, let quantity):
            let category = try widgetCategory(id, in: baby.familyID)
            let quantity = category.mode == .moment && category.tracksNumber ? quantity.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } : nil
            let subject = ActivityWidgetState.Subject.custom(category, quantity: quantity)
            let latest = { try self.entries(for: babyID, kind: .custom).first { $0.payload.quickAction == .custom(id) } }
            switch category.mode {
            case .timed:
                return try timer(.custom(id), subject, latest: latest)
            case .moment:
                let command: WidgetCommand = category.tracksNumber && quantity == nil ? .openEditor(.custom(id)) : .log(.custom(id, value: quantity))
                return state(subject, try latest(), command)
            }
        case .dose(let id):
            let medication = try widgetMedication(id, in: baby.familyID)
            let amount = try defaultDose(of: id, for: babyID)
            let command: WidgetCommand = amount.map { .log(.dose(id, amount: $0)) } ?? .openEditor(.dose(id))
            return state(.dose(medication, amount: amount), try lastDose(of: id, for: babyID), command)
        }
    }

    /// Carries out a widget button's command for the Baby. `latestEntryID` is the newest Entry of the same kind when the
    /// widget drew, so a log that already happened since, from a tap the widget hadn't shown yet, isn't logged twice.
    /// A Dose logs only while it is still the Baby's Default dose, and otherwise opens the editor, so the widget never gives
    /// an amount the parents have since changed.
    @discardableResult
    public func perform(_ command: WidgetCommand, expecting latestEntryID: EntryID?, for babyID: BabyID) throws -> WidgetOutcome {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        return try transaction {
            switch command {
            case .start(let kind):
                switch kind {
                case .side:
                    _ = try startBreastfeed(for: babyID, on: nextSide(for: babyID) ?? .left)
                case .pumping:
                    _ = try startPumping(for: babyID, on: .both)
                case .sleep:
                    _ = try startSleep(for: babyID)
                case .custom(let id):
                    let category = try widgetCategory(id, in: baby.familyID)
                    guard category.mode == .timed else { throw TimerError.notATimer }
                    _ = try startTimer(.custom(category.newEntry(at: now)), for: babyID)
                }
                return .changed
            case .startSide(let breast):
                _ = try startBreastfeed(for: babyID, on: breast)
                return .changed
            case .switchSide(let breast):
                guard let latestEntryID, try runningTimer(.side, for: babyID)?.id == latestEntryID else { return .staleTimer }
                try switchSide(latestEntryID, to: .breastfeed(breast))
                return .changed
            case .end(let kind):
                guard let latestEntryID,
                      try runningEntries(for: babyID).contains(where: { $0.id == latestEntryID && $0.payload.timerKind == kind })
                else { return .staleTimer }
                try perform(.end, on: latestEntryID)
                return .changed
            case .openEditor(let action):
                switch action {
                case .custom(let id): _ = try widgetCategory(id, in: baby.familyID)
                case .dose(let id): _ = try widgetMedication(id, in: baby.familyID)
                case .breastfeed, .bottle, .diaper, .pumping, .sleep, .measurement, .note: break
                }
                return .openEditor(action)
            case .log(.bottle(let amount)) where !amount.isUsableForOneTapBottle:
                return .openEditor(.bottle)
            case .log(let log):
                if let latest = try latestLogged(log, for: babyID), log.matches(latest) {
                    let window = latest.id == latestEntryID ? Self.confirmationWindow : Self.staleButtonWindow
                    if (0..<window).contains(now.timeIntervalSince(latest.createdAt)) { return .repeated }
                }
                switch log {
                case .diaper(let contents):
                    return .logged(try logDiaperChange(for: babyID, contents: contents))
                case .bottle(let amount):
                    return .logged(try logBottleFeed(for: babyID, amount: amount))
                case .custom(let id, let value):
                    let category = try widgetCategory(id, in: baby.familyID)
                    guard category.mode == .moment else { throw WidgetError.unavailable }
                    if category.tracksNumber {
                        guard let value, value.isFinite, value > 0 else { return .openEditor(log.action) }
                    }
                    return .logged(try logCustomMoment(id, for: babyID, value: value))
                case .dose(let id, let amount):
                    _ = try widgetMedication(id, in: baby.familyID)
                    guard try defaultDose(of: id, for: babyID) == amount else { return .openEditor(log.action) }
                    return .logged(try logDose(id, for: babyID, amount: amount))
                }
            }
        }
    }

    private func widgetCategory(_ id: CustomCategoryID, in familyID: FamilyID) throws -> CustomCategory {
        guard let category = try customCategory(id), category.familyID == familyID, category.deletedAt == nil else {
            throw WidgetError.unavailable
        }
        return category
    }

    private func widgetMedication(_ id: MedicationID, in familyID: FamilyID) throws -> Medication {
        guard let medication = try medication(id), medication.familyID == familyID, !medication.isArchived else {
            throw WidgetError.unavailable
        }
        return medication
    }

    private func latestLogged(_ log: WidgetLog, for babyID: BabyID) throws -> Entry? {
        switch log {
        case .diaper: try latestEntry(for: babyID, kind: .diaper)
        case .bottle: try latestEntry(for: babyID, kind: .bottle)
        case .custom(let id, _): try entries(for: babyID, kind: .custom).first { $0.payload.quickAction == .custom(id) }
        case .dose(let id, _): try lastDose(of: id, for: babyID)
        }
    }
}

/// Coded as text, so a widget button's App Intent can carry it.
extension WidgetCommand {
    public var storageKey: String {
        switch self {
        case .start(let kind): "start/\(kind.storageKey)"
        case .startSide(let breast): "side/\(breast.rawValue)"
        case .switchSide(let breast): "switch/\(breast.rawValue)"
        case .end(let kind): "end/\(kind.storageKey)"
        case .openEditor(let action): "edit/\(action.storageKey)"
        case .log(.diaper(let contents)): "log/diaper/\(contents.rawValue)"
        case .log(.bottle(let amount)): "log/bottle/\(amount.milliliters)"
        case .log(.custom(let id, let value)): "log/\(QuickAction.custom(id).storageKey)" + (value.map { "/\($0)" } ?? "")
        case .log(.dose(let id, let amount)): "log/\(QuickAction.dose(id).storageKey)/\(amount)"
        }
    }

    public init?(storageKey: String) {
        let parts = storageKey.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2 else { return nil }
        let value = parts.count == 3 ? parts[2] : nil
        switch (parts[0], parts.count) {
        case ("start", 2):
            guard let kind = TimerKind(storageKey: parts[1]) else { return nil }
            self = .start(kind)
        case ("side", 2):
            guard let breast = Breast(rawValue: parts[1]) else { return nil }
            self = .startSide(breast)
        case ("switch", 2):
            guard let breast = Breast(rawValue: parts[1]) else { return nil }
            self = .switchSide(breast)
        case ("end", 2):
            guard let kind = TimerKind(storageKey: parts[1]) else { return nil }
            self = .end(kind)
        case ("edit", 2):
            guard let action = QuickAction(storageKey: parts[1]) else { return nil }
            self = .openEditor(action)
        case ("log", 2), ("log", 3):
            let number = value.flatMap(Double.init)
            switch QuickAction(storageKey: parts[1]) {
            case .diaper:
                guard let contents = value.flatMap(DiaperContents.init(rawValue:)) else { return nil }
                self = .log(.diaper(contents))
            case .bottle:
                guard let number else { return nil }
                let amount = Volume(milliliters: number)
                self = amount.isUsableForOneTapBottle ? .log(.bottle(amount)) : .openEditor(.bottle)
            case .custom(let id):
                guard value == nil || number != nil else { return nil }
                self = .log(.custom(id, value: number))
            case .dose(let id):
                guard let number else { return nil }
                self = .log(.dose(id, amount: number))
            default:
                return nil
            }
        default:
            return nil
        }
    }
}

extension TimerKind {
    var storageKey: String {
        switch self {
        case .side: "breastfeed"
        case .pumping: "pumping"
        case .sleep: "sleep"
        case .custom(let id): QuickAction.custom(id).storageKey
        }
    }

    init?(storageKey: String) {
        switch QuickAction(storageKey: storageKey) {
        case .breastfeed: self = .side
        case .pumping: self = .pumping
        case .sleep: self = .sleep
        case .custom(let id): self = .custom(id)
        default: return nil
        }
    }
}

private extension Volume {
    // Apply the picker's one-liter ceiling to cached commands and previous feeds too.
    // A corrupt unit on an older widget must never be repeated with one tap.
    var isUsableForOneTapBottle: Bool {
        milliliters > 0 && milliliters <= 1_000
    }
}
