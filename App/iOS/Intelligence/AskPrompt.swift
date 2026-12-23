import BabylogCore
import Foundation

/// Everything the models read. Each line costs tokens in the 4,096-token on-device window, so every line changes behavior.
enum AskPrompt {
    enum Tool: String, CaseIterable, Sendable {
        case statistics = "get_statistics"
        case periods = "compare_periods"
        case milk = "compare_bottles_to_pumping"
        case comparison = "compare_results"
        case dateSummary = "get_date_summary"
        case summary = "get_recent_summary"
        case intervals = "get_intervals"
        case bottleGaps = "get_feeding_comparison"
        case trends = "get_trends"
        case recentEntries = "get_recent_entries"
        case searchNotes = "search_notes"
        case growth = "get_growth"
        case medications = "get_medications"
        case customCategories = "get_custom_categories"

        var description: String {
            switch self {
            case .statistics:
                "How much did I pump? Totals, daily and session averages, median, min, max, coverage and filters for one date range. Group by day, weekday, hour, daypart or session. For sleep after a bottle use sleepAfterBottle."
            case .periods:
                "Compare two date ranges (YYYY-MM-DD inclusive), with percent change from earlier to later."
            case .milk:
                "Ratio of breast milk bottle volume to pumped volume, or projected difference. Only for questions asking about both. Dates YYYY-MM-DD."
            case .comparison:
                "Compare two get_statistics result numbers. Value minus baseline, ratio, percent change or projection."
            case .summary:
                "Totals and averages over the last N days ending now: pumping volume per day and per session, feeds, bottles, sleep, diapers, doses and notes."
            case .dateSummary:
                "Totals and averages for a specific date or date range: pumping volume per day and per session, feeds, bottles, sleep, diapers, doses and notes. For a range include both dates."
            case .intervals:
                "Time between Feeds of any kind, between Breastfeeds only, and between Bottle feeds only; time since the last Feed; daytime wake windows; Sleep stretch lengths."
            case .bottleGaps:
                "Feeding patterns over the last 4 complete days compared with the prior 7. Includes daily feed counts, time between bottles and breastfeeds between bottles."
            case .trends:
                "The last 7 days against the 7 before, per metric, with the change and whether it is notable."
            case .recentEntries:
                "Single Entries, newest first, with time, details, and notes. For when something last happened or what happened on a day."
            case .searchNotes:
                "Notes, and notes written on any Entry, newest first, matching the words given."
            case .growth:
                "Weight, height, and head circumference Measurements with percentiles, and the Baby's age."
            case .medications:
                "Per Medication: Doses given, days with a Dose, total amount, and when it was last given."
            case .customCategories:
                "Per Custom category the Family defined: Entries, days logged, and totals."
            }
        }
    }

    static func instructions(babyName: String, unitSystem: UnitSystem, today: Date, calendar: Calendar, seedHighlight: Highlight?) -> String {
        let units = unitSystem == .imperial ? "imperial (oz, lb, in)" : "metric (mL, kg, cm)"
        var text = """
            Answer questions about \(babyName)'s baby log. Always call a tool first. Only report facts from the tool or the Highlight. \
            Use get_statistics for any single date range, including pumping totals and averages. Omit unused filters. Use compare_periods only for two separate periods. Use compare_bottles_to_pumping for pumped vs bottle volumes, with historical dates and projectingDays for future estimates. Group mornings and evenings by daypart. Sleep after bottles automatically includes averages by bottle size. For breast milk bottles set bottleContents=breastMilk. Never do arithmetic. \
            Use get_recent_summary(days) for the last N days, get_date_summary for a general overview by date. Never convert dates to a day count. \
            Use get_intervals for time gaps, wake windows and sleep stretches only. Use get_feeding_comparison for feeding patterns. \
            If data is missing, say so. Never guess. Copy requested numbers and units exactly (\(units)). Keep bottle-only, breastfeed-only and combined figures separate. \
            For "how much" give the total. For average pumping volume, report both "X per day and Y per measured session" unless the question specifies just one. Copy each average with its unit. Omit counts and explanations.

            Answer first in one or two short sentences. Use everyday words. Skip jargon and leave out statistics unless asked. \
            If asked to clarify, restate the last answer in fewer, simpler words. \
            For a suggested reason, say whether the log supports it, contradicts it or is too limited to tell. \
            A pattern never proves a cause.

            For health or care questions, including illness, symptoms, dosing, growth worries or normality, share the relevant \
            logged numbers, then say \(babyName)'s pediatrician can judge them, or emergency services if it feels urgent. \
            Never diagnose, reassure, or advise care.

            Today is \(day(today, calendar, "EEEE, MMM d, yyyy")) (\(day(today, calendar, "yyyy-MM-dd"))).
            """
        if let seedHighlight { text += "\n\n" + seedContext(seedHighlight) }
        return text
    }

    static func seedContext(_ highlight: Highlight) -> String {
        """
        The parent is asking about this Highlight:
        \(highlight.headline)
        \(highlight.summary)
        Compared: \(highlight.windowLabel)
        """
    }

    private static func day(_ date: Date, _ calendar: Calendar, _ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

extension AskSessionContext {
    private var feedingDay: Date? {
        seedHighlight?.observations.first { $0.measure.routine == .feeding && $0.measure.period == .day }?.samples.last?.day
    }

    @MainActor
    func dateSummary(startDate: String, endDate: String?) throws -> String {
        let range: AskSummaryPeriod
        do {
            range = try AskSummaryPeriod(startDate: startDate, endDate: endDate ?? startDate, now: store.now, calendar: calendar)
        } catch {
            return error.description
        }
        return try store.askSummary(for: babyID, period: range, unitSystem: unitSystem, calendar: calendar).formattedForTool
    }

    @MainActor
    func bottleGapEvidence() throws -> String {
        try store.askBottleGapComparison(for: babyID, endingOn: feedingDay, calendar: calendar).formattedForTool
    }
}
