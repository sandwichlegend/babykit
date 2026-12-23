import BabylogCore
import Foundation

@MainActor
func askCases() throws -> (AskSessionContext, [AskCase]) {
    let phone = try Phone(now: utc(2026, 3, 10, 21))
    let robin = try phone.addBaby()
    let other = try phone.addBaby("Wren")
    func pump(_ day: Int, _ hour: Int, _ amount: Double?, for baby: Baby) throws {
        let amounts = amount.map { [PumpingBreast.both: Volume(milliliters: $0)] } ?? [:]
        try phone.log.log(.pumping(PumpingSession(.moment(at: utc(2026, 3, day, hour), sides: [.both]), amounts: amounts)), for: baby.id)
    }
    try pump(2, 10, 777, for: other)
    try pump(1, 23, 500, for: robin)
    try pump(2, 8, 120, for: robin)
    try pump(2, 19, 60, for: robin)
    try pump(3, 8, 150, for: robin)
    try pump(3, 19, 90, for: robin)
    try pump(4, 8, 60, for: robin)
    try pump(5, 8, nil, for: robin)
    for day in 6...8 { try pump(day, 9, 200, for: robin) }
    let split = PumpingSession(.moment(at: utc(2026, 3, 9, 10), sides: [.left, .right]), amounts: [
        .left: Volume(milliliters: 50), .right: Volume(milliliters: 70),
    ])
    try phone.log.log(.pumping(split), for: robin.id)
    try phone.log.log(.sleep(Sleep(start: utc(2026, 3, 7, 21), end: utc(2026, 3, 8, 6))), for: robin.id)
    for (day, hour, amount, minutes) in [(2, 7, 90, 30), (2, 15, 120, 60), (3, 7, 90, 50), (3, 15, 120, 80)] {
        let at = utc(2026, 3, day, hour)
        try phone.log.log(.bottle(BottleFeed(at: at, amount: Volume(milliliters: Double(amount)), contents: .breastMilk)), for: robin.id)
        let start = at.addingTimeInterval(900)
        try phone.log.log(.sleep(Sleep(start: start, end: start.addingTimeInterval(Double(minutes * 60)))), for: robin.id)
    }
    try phone.log.log(.bottle(BottleFeed(at: utc(2026, 3, 4, 12), amount: Volume(milliliters: 60), contents: .formula)), for: robin.id)
    try phone.log.log(.diaper(DiaperChange(at: utc(2026, 3, 10, 8), contents: .wet)), for: robin.id)
    try phone.log.log(.diaper(DiaperChange(at: utc(2026, 3, 10, 11), contents: .both)), for: robin.id)
    let context = AskSessionContext(store: phone.log, babyID: robin.id, babyName: robin.name, unitSystem: .metric, calendar: .utc, seedHighlight: nil)
    let cases = [
        AskCase(id: "strict-volume", turns: [
            AskTurn(question: "How many pumping sessions were over 100 mL March 2 through March 4?",
                required: [#"\b(2|two)\s+(pumping )?sessions\b"#], forbidden: [], reference: "Two sessions, 120 mL on March 2 and 150 mL on March 3."),
        ]),
        AskCase(id: "weekday-peak", turns: [
            AskTurn(question: "Which day of the week did I pump the most from March 2 through March 8?",
                required: ["Tuesday"], forbidden: [], reference: "Tuesday, March 3, with 240 mL total across two sessions, 150 mL and 90 mL."),
        ]),
        AskCase(id: "overnight-pumping", turns: [
            AskTurn(question: "How much did I pump between 7 PM and 7 AM March 2 through March 4?",
                required: [#"\b150\s*mL\b"#], forbidden: [#"\b480\s*mL\b"#], reference: "150 mL total, 60 and 90 mL at 7 PM. That is 50 mL per day and 75 mL per measured session."),
        ]),
        AskCase(id: "left-side", turns: [
            AskTurn(question: "How much did I pump from the left side on March 9?",
                required: [#"\b50\s*mL\b"#], forbidden: [], reference: "50 mL from the left side in one session. The right side was 70 mL, for 120 mL combined."),
        ]),
        AskCase(id: "bottle-count", turns: [
            AskTurn(question: "How many bottles of at least 100 mL did Robin have March 2 through March 4?",
                required: [#"\b(2|two)\s+(?:matching |bottle |breast milk )?(bottles?|sessions?|feeds?)\b"#], forbidden: [], reference: "Two bottles, both 120 mL, for 240 mL total."),
        ]),
        AskCase(id: "small-pumps", turns: [
            AskTurn(question: "How many of my pumping sessions March 2 through March 4 were 60 mL or less?",
                required: [#"\b(2|two)\s+(pumping )?sessions\b"#], forbidden: [], reference: "Two sessions of 60 mL each, on March 2 and 4."),
        ]),
        AskCase(id: "after-formula", turns: [
            AskTurn(question: "How long did Robin sleep after formula bottles March 2 through March 4?",
                required: [#"no |not |didn.t|none|wasn.t"#], forbidden: [], reference: "There is no matching sleep logged after the 60 mL formula bottle on March 4."),
        ]),
        AskCase(id: "sleep-midnight", turns: [
            AskTurn(question: "How long did Robin sleep on March 8?",
                required: [#"\b(6|six)\s*h"#], forbidden: [], reference: "6 hours on March 8, from midnight to 6 AM, continuing the sleep from 9 PM March 7."),
        ]),
        AskCase(id: "per-session-comparison", turns: [
            AskTurn(question: "Was my average per pumping session higher March 2 through March 4 or March 6 through March 8?",
                required: [#"\b200\b"#, #"\b96\b"#], forbidden: [], reference: "Higher March 6–8, 200 mL per measured session versus 96 mL March 2–4, an increase of 104 mL or 108.3%."),
        ]),
        AskCase(id: "ounces", turns: [
            AskTurn(question: "How much did I pump March 2 through March 4?",
                required: [#"\b16\.2\s*oz\b"#], forbidden: [#"\bmL\b"#], reference: "16.2 oz in five sessions over three days, averaging 5.4 oz per day and 3.2 oz per measured session."),
        ], units: .imperial),
        AskCase(id: "pumping-starter", turns: [
            AskTurn(question: "How much did I pump for Robin in the last 7 days?",
                required: [#"\b780\s*mL\b"#], forbidden: [], reference: "780 mL measured over the last seven days, 111 mL per day. Of six sessions, five had an amount, averaging 156 mL per measured session. One session had no amount."),
        ]),
        AskCase(id: "month-boundary", turns: [
            AskTurn(question: "What was my average pumping volume Feb 28 through March 3?",
                required: [#"\b230\s*mL\b"#, #"\b184\s*mL\b"#, #"\b(day|daily)\b"#, #"\bsession\b"#], forbidden: [], reference: "From Feb 28 through March 3, 920 mL in five sessions over four days. 230 mL per day, 184 mL per measured session."),
        ]),
        AskCase(id: "daily", turns: [
            AskTurn(question: "What was my average pumping volume per day from March 2 to March 4?",
                required: [#"\b160\s*mL\b"#], forbidden: [], reference: "160 mL per day over all three days. 480 mL total in five sessions."),
        ]),
        AskCase(id: "follow-up", turns: [
            AskTurn(question: "How much did I pump March 2 through March 4?", required: [#"\b480\s*mL\b"#], forbidden: [#"\b210\s*mL\b"#],
                reference: "480 mL in total over three days, averaging 160 mL per day and 96 mL per measured session across five sessions."),
            AskTurn(question: "And how much was that per session?",
                required: [#"\b96\s*mL\b"#], forbidden: [], reference: "For March 2 through 4 the average was 96 mL per session. Five sessions totaled 480 mL."),
        ]),
        AskCase(id: "median", turns: [
            AskTurn(question: "What was my median amount per pumping session March 2 through March 4?",
                required: [#"\b90\s*mL\b"#], forbidden: [], reference: "Median 90 mL across 5 sessions of 120, 60, 150, 90 and 60 mL."),
        ]),
        AskCase(id: "daypart", turns: [
            AskTurn(question: "Did I pump more in the morning or evening March 2 through March 4? Give me the totals.",
                required: [#"\b330\b"#, #"\b150\b"#, "morning", "evening", #"\bmL\b"#], forbidden: [], reference: "Morning was higher. Morning 330 mL over 3 days, evening 150 mL over 2 days."),
        ]),
        AskCase(id: "filtered-days", turns: [
            AskTurn(question: "From March 2 through March 4, what did I pump per day on average if you exclude days I only pumped once?",
                required: [#"\b210\s*mL\b"#], forbidden: [], reference: "210 mL per day on March 2 and 3. March 4 had one session and is excluded."),
        ]),
        AskCase(id: "contents", turns: [
            AskTurn(question: "How much breast milk did Robin drink from bottles March 2 through March 4? Leave out formula.",
                required: [#"\b420\s*mL\b"#], forbidden: [], reference: "420 mL breast milk from four bottles. One 60 mL formula bottle is excluded."),
        ]),
        AskCase(id: "percent", turns: [
            AskTurn(question: "What percent of what I pumped went into breast milk bottles March 2 through March 4?",
                required: [#"\b87\.5\s*(%|percent)"#], forbidden: [], reference: "Breast milk bottles totaled 420 mL, 87.5% of the 480 mL pumped. Bottles were 60 mL less than pumping. This compares logged volumes. The source of each bottle is unknown."),
        ]),
        AskCase(id: "change", turns: [
            AskTurn(question: "By what percent did my pumping total change from March 2–4 to March 6–8?",
                required: [#"\b25(\.0)?\s*(%|percent)"#, #"\bup\b|increas|higher|more|rose|grew|\+"#], forbidden: [], reference: "Increase of 25% from 480 mL to 600 mL. Difference +120 mL."),
        ]),
        AskCase(id: "sequence", turns: [
            AskTurn(question: "March 2 through March 4, how long did Robin sleep on average after a 120 mL bottle versus a 90 mL bottle?",
                required: [#"\b(70\s*|1\s*h\w*\s*(and )?10\s*)m(in(ute)?s?)?\b"#, #"\b40\s*m(in(ute)?s?)?\b"#], forbidden: ["caused", #"\b(40|70)\s*mL\b"#], reference: "70 minutes after 120 mL versus 40 minutes after 90 mL, two sleeps each. Difference 30 minutes. No causal conclusion."),
        ]),
        AskCase(id: "projection", turns: [
            AskTurn(question: "If my March 2 through March 4 pace continues, how much more would I pump than Robin drinks in breast milk bottles over 14 days?",
                required: [#"\b280\s*mL\b"#], forbidden: [], reference: "At unchanged rates, 160 mL pumped minus 140 mL in breast milk bottles per day gives a projected 280 mL surplus over 14 days. This is hypothetical."),
        ]),
        AskCase(id: "missing", turns: [
            AskTurn(question: "How much did I pump on March 5?",
                required: [#"missing|unknown|no (pumping )?(amount|volume|measurement|value)|without|didn.t|doesn.t (record|show|include|specify)|not (recorded|logged|measured|specified)|wasn.t|not available|not provided"#],
            forbidden: [#"\b(0|zero)\s*mL"#, #"no pumping (sessions?|data)|didn.t pump"#], reference: "No pumping amount was recorded for March 5. One session was logged without a volume. The amount is unknown."),
        ]),
        AskCase(id: "wet", turns: [
            AskTurn(question: "How many wet diapers today?",
                required: [#"\b(2|two)\b"#], forbidden: [], reference: "Two wet diapers today, both in the morning, including one mixed diaper."),
        ]),
        AskCase(id: "largest", turns: [
            AskTurn(question: "What was the most I pumped in a single session on March 3?",
                required: [#"\b150\s*mL\b"#], forbidden: [], reference: "The largest session on March 3 was 150 mL at 8 AM. The other session was 90 mL at 7 PM."),
        ]),
        AskCase(id: "formula", turns: [
            AskTurn(question: "How much formula did Robin have on March 4?",
                required: [#"\b60\s*mL\b"#], forbidden: [], reference: "One bottle of 60 mL of formula at noon on March 4."),
        ]),
        AskCase(id: "empty", turns: [
            AskTurn(question: "How much milk did I pump on February 27?",
                required: [#"no |nothing|not logged|not recorded|didn.t|wasn.t|haven.t|don.t have"#],
            forbidden: [#"\b(0|zero)\s*mL"#], reference: "No pumping sessions were logged February 27. The volume is unknown."),
        ]),
        AskCase(id: "dirty", turns: [
            AskTurn(question: "How many dirty diapers have we changed today, counting mixed ones too?",
                required: [#"\b(1|one)\b"#], forbidden: [], reference: "One dirty diaper today. It was a mixed diaper at 11 AM, both wet and dirty. The other diaper was wet only."),
        ]),
    ]
    return (context, cases)
}
