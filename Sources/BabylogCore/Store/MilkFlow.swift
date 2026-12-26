import Foundation

/// One day of Milk flow, in milliliters.
public struct MilkFlowDay: Hashable, Sendable {
    /// The start of the day.
    public let day: Date
    /// Pumped by Pumping sessions that started this day.
    public fileprivate(set) var pumped: Double = 0
    /// Fed in Bottle feeds of breast milk.
    public fileprivate(set) var breastMilk: Double = 0
    /// Fed in mixed Bottle feeds, counted in full since their share of breast milk isn't known.
    public fileprivate(set) var mixed: Double = 0

    public var used: Double { breastMilk + mixed }
    public var net: Double { pumped - used }
}

/// Breast milk pumped against breast milk fed by bottle, across every Baby in a Family, one day at a time.
public struct MilkFlow: Hashable, Sendable {
    public static let rollingWindowDays = 7

    public var range: ChartRange
    /// Oldest first, ending today. A day with nothing logged is all zeros.
    public var days: [MilkFlowDay]
    /// Bottle feeds with an amount but no contents. They might be formula, so they aren't counted as used.
    public var unlabeledBottles: Int
    /// Breast milk and mixed milk fed to each Baby, in milliliters.
    public var usedByBaby: [BabyID: Double]
    /// One per day in `days`: the mean net of that day and up to `rollingWindowDays - 1` days before it, reaching back
    /// before the range so the range's first days get a full window. The window starts no earlier than the Family's
    /// first day with any milk in or out, and a day before that one is `nil`.
    public var rollingNet: [Double?]

    /// One per day in `days`: `day.net`, or `nil` on days before the Family's first day with any milk in or out.
    public var dailyNet: [Double?] {
        zip(days, rollingNet).map { day, rolling in rolling == nil ? nil : day.net }
    }

    public var pumped: Double { days.reduce(0) { $0 + $1.pumped } }
    public var used: Double { days.reduce(0) { $0 + $1.used } }
    public var net: Double { pumped - used }
    public var hasMixed: Bool { days.contains { $0.mixed > 0 } }

    /// The days from the Family's first day with any milk in or out, so days before they started logging don't count.
    public var activeDays: ArraySlice<MilkFlowDay> {
        days.dropFirst(rollingNet.firstIndex(where: { $0 != nil }) ?? days.count)
    }

    /// Milliliters per day, averaged over the active days that are over, since today is still filling up.
    /// `nil` when today is the first day with any milk, so no day is over yet.
    public var runRate: (pumped: Double, used: Double, net: Double)? {
        let complete = activeDays.dropLast()
        guard !complete.isEmpty else { return nil }
        let count = Double(complete.count)
        let pumped = complete.reduce(0) { $0 + $1.pumped } / count
        let used = complete.reduce(0) { $0 + $1.used } / count
        return (pumped, used, pumped - used)
    }

    /// `nil` unless a Pumping session in the range recorded an amount, since without pumping there's no flow to show.
    /// `days` starts with `lookback` days before the range, which feed only `rollingNet`.
    init?(range: ChartRange, days: [Date], lookback: Int, hasPriorMilk: Bool, calendar: Calendar, entries: some Sequence<Entry>) {
        var flow = days.map { MilkFlowDay(day: $0) }
        let indices = Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1, $0) })
        var unlabeledBottles = 0
        var usedByBaby: [BabyID: Double] = [:]

        for entry in entries where entry.deletedAt == nil {
            guard let day = indices[calendar.startOfDay(for: entry.startedAt)] else { continue }
            switch entry.payload {
            case .pumping(let session):
                flow[day].pumped += session.amounts.values.reduce(0) { $0 + $1.milliliters }
            case .bottle(let feed):
                guard let amount = feed.amount?.milliliters, amount > 0 else { continue }
                switch feed.contents {
                case .breastMilk: flow[day].breastMilk += amount
                case .mixed: flow[day].mixed += amount
                case .formula: continue
                case nil:
                    if day >= lookback { unlabeledBottles += 1 }
                    continue
                }
                if day >= lookback { usedByBaby[entry.babyID, default: 0] += amount }
            default:
                continue
            }
        }

        let visible = flow.dropFirst(lookback)
        guard visible.contains(where: { $0.pumped > 0 }) else { return nil }
        let firstActive = hasPriorMilk ? 0 : (flow.firstIndex { $0.pumped > 0 || $0.used > 0 } ?? flow.endIndex)
        self.range = range
        self.days = Array(visible)
        self.unlabeledBottles = unlabeledBottles
        self.usedByBaby = usedByBaby
        self.rollingNet = visible.indices.map { index in
            guard index >= firstActive else { return nil }
            let window = flow[max(firstActive, index - (Self.rollingWindowDays - 1))...index]
            return window.reduce(0) { $0 + $1.net } / Double(window.count)
        }
    }
}

extension BabyLog {
    /// Milk flow across every Baby in a Family over `range`, ending today. `nil` when nothing pumped in the range has an amount.
    public func milkFlow(in familyID: FamilyID, range: ChartRange, calendar: Calendar = .current) throws -> MilkFlow? {
        let window = chartWindow(range, calendar: calendar)
        let lookback = MilkFlow.rollingWindowDays - 1
        let days = (-lookback..<range.rawValue).map {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: $0, to: window.lowerBound)!)
        }
        let from = days[0]
        let (family, tomorrow) = (familyID.rawValue, window.upperBound)
        let (bottle, pumping) = (EntryKind.bottle.rawValue, EntryKind.pumping.rawValue)
        let entries = try entries(matching: #Predicate {
            $0.familyID == family && $0.deletedAt == nil && ($0.kind == bottle || $0.kind == pumping)
                && $0.startedAt >= from && $0.startedAt < tomorrow
        })
        let hasVisiblePumping = entries.contains { entry in
            guard entry.startedAt >= window.lowerBound, case .pumping(let session) = entry.payload else { return false }
            return session.amounts.values.contains { $0.milliliters > 0 }
        }
        guard hasVisiblePumping else { return nil }
        let hasPriorMilk = try hasMilkFlow(in: familyID, before: from)
        return MilkFlow(range: range, days: days, lookback: lookback, hasPriorMilk: hasPriorMilk, calendar: calendar, entries: entries)
    }

    private func hasMilkFlow(in familyID: FamilyID, before date: Date) throws -> Bool {
        let family = familyID.rawValue
        let (bottle, pumping) = (EntryKind.bottle.rawValue, EntryKind.pumping.rawValue)
        let prior = try entries(matching: #Predicate {
            $0.familyID == family && $0.deletedAt == nil && ($0.kind == bottle || $0.kind == pumping) && $0.startedAt < date
        })
        return prior.contains { entry in
            switch entry.payload {
            case .pumping(let session):
                session.amounts.values.contains { $0.milliliters > 0 }
            case .bottle(let feed):
                (feed.contents == .breastMilk || feed.contents == .mixed) && (feed.amount?.milliliters ?? 0) > 0
            default:
                false
            }
        }
    }
}
