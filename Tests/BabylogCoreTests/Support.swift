import BabylogCore
import Foundation

extension Calendar {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
}

func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    Calendar.utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

let mum = MemberID(rawValue: "mum")
let dad = MemberID(rawValue: "dad")

@MainActor
struct Phone {
    let clock: FakeClock
    let log: BabyLog
    let family: Family

    init(now: Date = utc(2026, 3, 10, 9), member: MemberID = mum) throws {
        clock = FakeClock(now: now)
        log = BabyLog(container: try BabyLog.inMemoryContainer(), clock: clock, currentMemberID: member)
        family = try log.ensureFamily(named: "Home", memberDisplayName: "Mum")
    }

    init(clock: FakeClock, log: BabyLog) throws {
        self.clock = clock
        self.log = log
        family = try log.ensureFamily(named: "Home", memberDisplayName: "Dad")
    }

    func addBaby(_ name: String = "Robin", born: Date = utc(2026, 1, 5)) throws -> Baby {
        try log.addBaby(to: family.id, name: name, birthDate: born, sex: .female)
    }
}
