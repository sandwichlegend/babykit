import Foundation

/// How a new Entry of a kind with a timer gets logged from its editor.
public enum NewEntryTiming: Hashable, Sendable, CaseIterable {
    case startTimer
    case logNow
    case logEarlier
}

extension EntryPayload {
    /// What a new Entry of this kind offers: every timing for a Breastfeed, a Pumping session, or an Entry of a timed
    /// Custom `category`; Start timer and Log earlier for Sleep, which can't be a Moment; none for other kinds.
    public func timings(category: CustomCategory?) -> [NewEntryTiming] {
        switch self {
        case .breastfeed, .pumping: NewEntryTiming.allCases
        case .sleep: [.startTimer, .logEarlier]
        case .custom: category?.mode == .timed ? NewEntryTiming.allCases : []
        case .diaper, .bottle, .measurement, .dose, .note: []
        }
    }

    public var newEntryTiming: NewEntryTiming {
        if isRunning { return .startTimer }
        let isMoment = switch self {
        case .breastfeed(let breastfeed): breastfeed.timing.timer == nil
        case .pumping(let pumping): pumping.timing.timer == nil
        case .custom(let custom): custom.timing.isMoment
        case .diaper, .bottle, .sleep, .measurement, .dose, .note: false
        }
        return isMoment ? .logNow : .logEarlier
    }

    /// This new Entry with `timing` from `now`, keeping what the Member chose: its Sides, Sleep location, amounts, or number.
    /// Logging earlier makes up times that end now.
    public func with(_ timing: NewEntryTiming, now: Date) -> EntryPayload {
        switch self {
        case .breastfeed(var breastfeed):
            breastfeed.timing = breastfeed.timing.with(timing, now: now)
            return .breastfeed(breastfeed)
        case .pumping(var pumping):
            pumping.timing = pumping.timing.with(timing, now: now)
            return .pumping(pumping)
        case .sleep(var sleep):
            switch timing {
            case .startTimer:
                sleep.start = now
                sleep.end = nil
            case .logNow, .logEarlier:
                sleep.start = now - 60 * 60
                sleep.end = now
            }
            return .sleep(sleep)
        case .custom(var custom):
            custom.timing = switch timing {
            case .startTimer: .timed(start: now, end: nil)
            case .logNow: .moment(at: now)
            case .logEarlier: .timed(start: now - 30 * 60, end: now)
            }
            return .custom(custom)
        case .diaper, .bottle, .measurement, .dose, .note:
            return self
        }
    }
}

extension SideTiming {
    func with(_ timing: NewEntryTiming, now: Date) -> SideTiming {
        let breasts = breasts.isEmpty ? [Choice.start] : breasts
        switch timing {
        case .startTimer: return .timed(SideTimer(sides: breasts.prefix(1).map { Side(breast: $0, start: now) }))
        case .logNow: return .moment(at: now, sides: breasts)
        case .logEarlier: return SideTiming.moment(at: now, sides: breasts).timed(sideLength: 15 * 60, now: now)
        }
    }
}
