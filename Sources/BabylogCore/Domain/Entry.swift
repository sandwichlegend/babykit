import Foundation

public struct Entry: Hashable, Sendable, Identifiable {
    public let id: EntryID
    public var babyID: BabyID
    public var payload: EntryPayload
    public var notes: String
    public var loggedBy: MemberID
    public var lastEditedBy: MemberID
    public var isImported: Bool
    public var deletedAt: Date?
    public var deletedBy: MemberID?
    public var createdAt: Date
    /// The start of the stretch whose check-in a Member answered "still going", so that check-in stays quiet.
    public var checkInDismissedFor: Date?

    public init(
        id: EntryID = EntryID(),
        babyID: BabyID,
        payload: EntryPayload,
        notes: String = "",
        loggedBy: MemberID,
        lastEditedBy: MemberID,
        isImported: Bool = false,
        deletedAt: Date? = nil,
        deletedBy: MemberID? = nil,
        createdAt: Date,
        checkInDismissedFor: Date? = nil
    ) {
        self.id = id
        self.babyID = babyID
        self.payload = payload
        self.notes = notes
        self.loggedBy = loggedBy
        self.lastEditedBy = lastEditedBy
        self.isImported = isImported
        self.deletedAt = deletedAt
        self.deletedBy = deletedBy
        self.createdAt = createdAt
        self.checkInDismissedFor = checkInDismissedFor
    }

    public var kind: EntryKind { payload.kind }

    public var startedAt: Date { payload.startedAt ?? createdAt }
}

public enum EntryKind: String, Hashable, Sendable, CaseIterable {
    case diaper
    case breastfeed
    case bottle
    case pumping
    case sleep
    case measurement
    case custom
    case dose
    case note
}

public enum EntryPayload: Hashable, Sendable {
    case diaper(DiaperChange)
    case breastfeed(Breastfeed)
    case bottle(BottleFeed)
    case pumping(PumpingSession)
    case sleep(Sleep)
    case measurement(BabyMeasurement)
    case custom(CustomEntry)
    case dose(Dose)
    case note(Note)

    public var kind: EntryKind {
        switch self {
        case .diaper: .diaper
        case .breastfeed: .breastfeed
        case .bottle: .bottle
        case .pumping: .pumping
        case .sleep: .sleep
        case .measurement: .measurement
        case .custom: .custom
        case .dose: .dose
        case .note: .note
        }
    }

    /// `nil` only for a timed Breastfeed or Pumping session that has no Side yet.
    public var startedAt: Date? {
        switch self {
        case .diaper(let diaper): diaper.at
        case .breastfeed(let breastfeed): breastfeed.timing.startedAt
        case .bottle(let bottle): bottle.start ?? bottle.at
        case .pumping(let pumping): pumping.timing.startedAt
        case .sleep(let sleep): sleep.start
        case .measurement(let measurement): measurement.at
        case .custom(let custom): custom.timing.start
        case .dose(let dose): dose.at
        case .note(let note): note.at
        }
    }

    /// When the Entry ended: its time for a Moment, `nil` while it runs.
    public var endedAt: Date? {
        switch self {
        case .diaper(let diaper): diaper.at
        case .breastfeed(let breastfeed): breastfeed.timing.endedAt
        case .bottle(let bottle): bottle.end ?? bottle.at
        case .pumping(let pumping): pumping.timing.endedAt
        case .sleep(let sleep): sleep.end
        case .measurement(let measurement): measurement.at
        case .custom(let custom): custom.timing.end
        case .dose(let dose): dose.at
        case .note(let note): note.at
        }
    }

    public var isRunning: Bool {
        switch self {
        case .diaper, .bottle, .measurement, .dose, .note: false
        case .breastfeed(let breastfeed): breastfeed.timing.isRunning
        case .pumping(let pumping): pumping.timing.isRunning
        case .sleep(let sleep): sleep.end == nil
        case .custom(let custom): custom.timing.isRunning
        }
    }

    /// A running Breastfeed or Pumping session that was paused at least once and continued.
    /// Ordinary Side switches have no break and no `continued` flag, so they return `false`.
    public var isContinuedSideTimer: Bool {
        switch self {
        case .breastfeed(let breastfeed):
            breastfeed.timing.isRunning && (breastfeed.timing.timer?.hasContinued ?? false)
        case .pumping(let pumping):
            pumping.timing.isRunning && (pumping.timing.timer?.hasContinued ?? false)
        case .diaper, .bottle, .sleep, .measurement, .custom, .dose, .note:
            false
        }
    }
}

public struct Volume: Hashable, Sendable {
    public var milliliters: Double

    public init(milliliters: Double) {
        self.milliliters = milliliters
    }
}

public enum DiaperContents: String, Hashable, Sendable, CaseIterable {
    case wet
    case dirty
    case both
}

public struct DiaperChange: Hashable, Sendable {
    public var at: Date
    public var contents: DiaperContents

    public init(at: Date, contents: DiaperContents) {
        self.at = at
        self.contents = contents
    }
}

/// What a Side can be on. A Breastfeed's Side is on one `Breast`; a Pumping session's may also be on both.
public protocol SideChoice: Hashable, Sendable, Codable, CaseIterable where AllCases == [Self] {
    /// Where switching Sides goes when no Side is named. `nil` for Both, which has no single other Side.
    var opposite: Self? { get }
    /// The Side a new timer or Moment starts on when none is picked.
    static var start: Self { get }
}

public enum Breast: String, SideChoice {
    case left
    case right

    public var opposite: Breast? { other }
    public static let start: Breast = .left
}

/// A Pumping session's Side: one breast, or both at once with a double pump.
public enum PumpingBreast: String, SideChoice {
    case left
    case right
    case both

    public init(_ breast: Breast) {
        switch breast {
        case .left: self = .left
        case .right: self = .right
        }
    }

    public var opposite: PumpingBreast? {
        switch self {
        case .left: .right
        case .right: .left
        case .both: nil
        }
    }

    public static let start: PumpingBreast = .both
}

public struct Side<Choice: SideChoice>: Hashable, Sendable, Codable {
    public var breast: Choice
    public var start: Date
    public var end: Date?
    public var continued: Bool

    public init(breast: Choice, start: Date, end: Date? = nil, continued: Bool = false) {
        self.breast = breast
        self.start = start
        self.end = end
        self.continued = continued
    }

    private enum CodingKeys: String, CodingKey {
        case breast, start, end, continued
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        breast = try container.decode(Choice.self, forKey: .breast)
        start = try container.decode(Date.self, forKey: .start)
        end = try container.decodeIfPresent(Date.self, forKey: .end)
        continued = try container.decodeIfPresent(Bool.self, forKey: .continued) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(breast, forKey: .breast)
        try container.encode(start, forKey: .start)
        try container.encodeIfPresent(end, forKey: .end)
        if continued { try container.encode(true, forKey: .continued) }
    }
}

public enum SideTimerState<Choice: SideChoice>: Hashable, Sendable {
    case running(Side<Choice>)
    case ended
}

/// Ordered Sides timed one by one, while they run and after they end.
public struct SideTimer<Choice: SideChoice>: Hashable, Sendable {
    public var sides: [Side<Choice>]
    public var endedAt: Date?

    public init(sides: [Side<Choice>], endedAt: Date? = nil) {
        self.sides = sides
        self.endedAt = endedAt
    }

    public var state: SideTimerState<Choice> {
        if endedAt == nil, let last = sides.last, last.end == nil { return .running(last) }
        return .ended
    }

    public var hasContinued: Bool {
        zip(sides, sides.dropFirst()).contains { prev, next in
            next.continued || (prev.end.map { $0 < next.start } ?? false)
        }
    }
}

/// How a Breastfeed or Pumping session was logged: timed Side by Side, or as a Moment whose ordered Sides carry no times.
public enum SideTiming<Choice: SideChoice>: Hashable, Sendable {
    case timed(SideTimer<Choice>)
    case moment(at: Date, sides: [Choice])

    /// `nil` for a Moment, which has no timer.
    public var timer: SideTimer<Choice>? {
        if case .timed(let timer) = self { timer } else { nil }
    }

    /// The breast of each Side, in order.
    public var breasts: [Choice] {
        switch self {
        case .timed(let timer): timer.sides.map(\.breast)
        case .moment(_, let sides): sides
        }
    }

    /// `nil` only for a timed one with no Side yet.
    public var startedAt: Date? {
        switch self {
        case .timed(let timer): timer.sides.first?.start
        case .moment(let at, _): at
        }
    }

    public var isRunning: Bool {
        if case .running = timer?.state { true } else { false }
    }

    /// `nil` while timed and running.
    public var endedAt: Date? {
        switch self {
        case .timed(let timer): timer.endedAt ?? timer.sides.last?.end
        case .moment(let at, _): at
        }
    }
}

public struct Breastfeed: Hashable, Sendable {
    public var timing: SideTiming<Breast>

    public init(_ timing: SideTiming<Breast>) {
        self.timing = timing
    }

    public init(sides: [Side<Breast>], endedAt: Date? = nil) {
        self.init(.timed(SideTimer(sides: sides, endedAt: endedAt)))
    }
}

public enum BottleContents: String, Hashable, Sendable, CaseIterable {
    case breastMilk
    case formula
    case mixed
}

public struct BottleFeed: Hashable, Sendable {
    public var at: Date
    public var amount: Volume?
    public var contents: BottleContents?
    public var start: Date?
    public var end: Date?

    public init(at: Date, amount: Volume? = nil, contents: BottleContents? = nil, start: Date? = nil, end: Date? = nil) {
        self.at = at
        self.amount = amount
        self.contents = contents
        self.start = start
        self.end = end
    }
}

public struct PumpingSession: Hashable, Sendable {
    public var timing: SideTiming<PumpingBreast>
    /// What was pumped per breast, or from both together into one container.
    public var amounts: [PumpingBreast: Volume]

    public init(_ timing: SideTiming<PumpingBreast>, amounts: [PumpingBreast: Volume] = [:]) {
        self.timing = timing
        self.amounts = amounts
    }

    public init(sides: [Side<PumpingBreast>], amounts: [PumpingBreast: Volume] = [:], endedAt: Date? = nil) {
        self.init(.timed(SideTimer(sides: sides, endedAt: endedAt)), amounts: amounts)
    }
}

public enum SleepLocation: String, Hashable, Sendable, CaseIterable {
    case crib
    case contact
    case stroller
}

public struct Sleep: Hashable, Sendable {
    public var start: Date
    public var end: Date?
    public var location: SleepLocation?

    public init(start: Date, end: Date? = nil, location: SleepLocation? = nil) {
        self.start = start
        self.end = end
        self.location = location
    }
}

public enum MeasurementKind: String, Hashable, Sendable, CaseIterable {
    case weight
    case height
    case headCircumference
}

/// A Measurement. Named `BabyMeasurement` because `Foundation.Measurement` would
/// make the bare name ambiguous in every file that imports SwiftUI.
public struct BabyMeasurement: Hashable, Sendable {
    public var at: Date
    public var kind: MeasurementKind
    /// Kilograms for weight, centimeters for height and head circumference.
    public var value: Double

    public init(at: Date, kind: MeasurementKind, value: Double) {
        self.at = at
        self.kind = kind
        self.value = value
    }
}

public enum CustomTiming: Hashable, Sendable {
    case moment(at: Date)
    case timed(start: Date, end: Date?)

    public var start: Date {
        switch self {
        case .moment(let at): at
        case .timed(let start, _): start
        }
    }

    public var isRunning: Bool {
        if case .timed(_, nil) = self { return true }
        return false
    }

    /// `nil` while running.
    public var end: Date? {
        switch self {
        case .moment(let at): at
        case .timed(_, let end): end
        }
    }
}

public struct CustomEntry: Hashable, Sendable {
    public var categoryID: CustomCategoryID
    public var timing: CustomTiming
    public var value: Double?

    public init(categoryID: CustomCategoryID, timing: CustomTiming, value: Double? = nil) {
        self.categoryID = categoryID
        self.timing = timing
        self.value = value
    }
}

public struct Dose: Hashable, Sendable {
    public var medicationID: MedicationID
    public var at: Date
    /// In the Medication's unit. `nil` when the Member isn't sure how much was given.
    public var amount: Double?

    public init(medicationID: MedicationID, at: Date, amount: Double? = nil) {
        self.medicationID = medicationID
        self.at = at
        self.amount = amount
    }
}

/// A freeform Note. Its text is the Entry's `notes`, so it has no field of its own.
public struct Note: Hashable, Sendable {
    public var at: Date

    public init(at: Date) {
        self.at = at
    }
}
