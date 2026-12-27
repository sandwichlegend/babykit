import Foundation

struct SpreadsheetExport {
    let archive: FamilyArchive
    let timeZone: TimeZone

    private struct Sheet {
        var name: String
        var columns: [String]
        var rows: [(start: Date, values: [String])] = []
    }

    func files() -> [ExportFile] {
        let live = archive.entries.filter { $0.deletedAt == nil }
        var sheets: [EntryKind: Sheet] = [
            .diaper: Sheet(name: "Diaper changes", columns: moment + ["Contents"]),
            .breastfeed: Sheet(name: "Breastfeeds", columns: span + ["Left (min)", "Right (min)", "First side"]),
            .bottle: Sheet(name: "Bottle feeds", columns: moment + ["Amount (ml)", "Contents"]),
            .pumping: Sheet(name: "Pumping sessions", columns: span + ["Left (min)", "Right (min)", "Both (min)", "Left (ml)", "Right (ml)", "Both (ml)", "Total (ml)"]),
            .sleep: Sheet(name: "Sleep", columns: span + ["Location"]),
            .measurement: Sheet(name: "Measurements", columns: moment + ["Weight (kg)", "Height (cm)", "Head circumference (cm)"]),
            .dose: Sheet(name: "Doses", columns: moment + ["Medication", "Amount", "Unit"]),
            .note: Sheet(name: "Notes", columns: moment),
        ]
        let categories = archive.customCategories.filter { category in
            category.deletedAt == nil || live.contains { $0.payload.customCategoryID == category.id }
        }
        var customSheets = Dictionary(uniqueKeysWithValues: categories.map { category in
            let value = category.tracksNumber ? [category.unit.map { "Value (\($0))" } ?? "Value"] : []
            return (category.id, Sheet(name: category.name, columns: (category.mode == .timed ? span : moment) + value))
        })

        for entry in live {
            let start = entry.payload.startedAt ?? entry.createdAt
            switch entry.payload {
            case .custom(let custom):
                let category = categories.first { $0.id == custom.categoryID.rawValue }
                customSheets[custom.categoryID.rawValue]?.rows.append((start, cells(entry, timedCustom: category?.mode == .timed)))
            default:
                sheets[entry.payload.kind]?.rows.append((start, cells(entry)))
            }
        }

        let ordered = EntryKind.allCases.compactMap { sheets[$0] } + categories.compactMap { customSheets[$0.id] }
        var usedNames: Set<String> = []
        return ordered.map { sheet in
            let name = uniqueName(sheet.name, among: &usedNames)
            let rows = sheet.rows.sorted { $0.start < $1.start }.map(\.values)
            return ExportFile(name: name + ".csv", data: Data(CSV.encode([sheet.columns + trailing] + rows).utf8))
        }
    }

    private var moment: [String] { ["Baby", "Time", "Time (ISO 8601)"] }
    private var span: [String] { ["Baby", "Start", "Start (ISO 8601)", "End", "End (ISO 8601)", "Duration (min)"] }
    private var trailing: [String] { ["Notes", "Logged by", "Imported"] }

    private func cells(_ entry: FamilyArchive.Entry, timedCustom: Bool = false) -> [String] {
        let baby = archive.babies.first { $0.id == entry.babyID }?.name ?? ""
        let detail: [String]
        switch entry.payload {
        case .diaper(let diaper):
            detail = time(diaper.at) + [diaper.contents.spreadsheetName]
        case .breastfeed(let breastfeed):
            detail = sides(breastfeed.timing, minutesOn: [.left, .right]) { $0.endedAt ?? $0.sides.last?.end }
                + [breastfeed.timing.breasts.first?.spreadsheetName ?? ""]
        case .bottle(let bottle):
            detail = time(bottle.at) + [bottle.amount.map { number($0.milliliters) } ?? "", bottle.contents?.spreadsheetName ?? ""]
        case .pumping(let pumping):
            let amounts = PumpingBreast.allCases.map { pumping.amounts[$0]?.milliliters }
            let total = pumping.amounts.isEmpty ? "" : number(pumping.amounts.values.reduce(0) { $0 + $1.milliliters })
            detail = sides(pumping.timing, minutesOn: PumpingBreast.allCases) { $0.endedAt }
                + amounts.map { $0.map { number($0) } ?? "" } + [total]
        case .sleep(let sleep):
            detail = span(sleep.start, sleep.end) + [sleep.location?.rawValue.capitalized ?? ""]
        case .measurement(let measurement):
            let columns: [MeasurementKind] = [.weight, .height, .headCircumference]
            detail = time(measurement.at) + columns.map { $0 == measurement.kind ? number(measurement.value, digits: 3) : "" }
        case .custom(let custom):
            let timing: [String] = switch custom.timing {
            case .moment(let at): timedCustom ? span(at, nil) : time(at)
            case .timed(let start, let end): timedCustom ? span(start, end) : time(start)
            }
            let category = archive.customCategories.first { $0.id == custom.categoryID.rawValue }
            detail = timing + (category?.tracksNumber == true ? [custom.value.map { number($0, digits: 3) } ?? ""] : [])
        case .dose(let dose):
            let medication = archive.medications.first { $0.id == dose.medicationID.rawValue }
            detail = time(dose.at) + [medication?.name ?? "", dose.amount.map { number($0, digits: 3) } ?? "", medication?.unit.spreadsheetName ?? ""]
        case .note(let note):
            detail = time(note.at)
        }
        let loggedBy = archive.members.first { $0.id == entry.loggedBy }?.displayName ?? entry.loggedBy
        return [baby] + detail + [entry.notes, loggedBy, entry.isImported ? "Yes" : "No"]
    }

    /// A Moment has a start and nothing else: no end, no duration, no minutes per breast.
    private func sides<Choice>(_ timing: SideTiming<Choice>, minutesOn breasts: [Choice], end: (SideTimer<Choice>) -> Date?) -> [String] {
        switch timing {
        case .moment(let at, _):
            return span(at, nil) + breasts.map { _ in "" }
        case .timed(let timer):
            let endedAt = end(timer)
            let duration = timer.sides.isEmpty ? nil : endedAt.map { timer.elapsed(at: $0) }
            return span(timer.sides.first?.start, endedAt, duration: duration)
                + breasts.map { minutes(timer, on: $0) }
        }
    }

    private func minutes<Choice>(_ timer: SideTimer<Choice>, on breast: Choice) -> String {
        number(timer.sides.filter { $0.breast == breast }.compactMap { side in side.end.map { $0.timeIntervalSince(side.start) } }.reduce(0, +) / 60)
    }

    private func time(_ date: Date) -> [String] {
        [local(date), iso(date)]
    }

    private func span(_ start: Date?, _ end: Date?, duration: TimeInterval? = nil) -> [String] {
        let elapsed = duration ?? start.flatMap { start in end.map { $0.timeIntervalSince(start) } }
        return [start.map(local) ?? "", start.map(iso) ?? "", end.map(local) ?? "", end.map(iso) ?? "", elapsed.map { number($0 / 60) } ?? ""]
    }

    private func local(_ date: Date) -> String {
        date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            timeZone: timeZone,
            calendar: Calendar(identifier: .gregorian)
        ))
    }

    private func iso(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: timeZone))
    }

    private func number(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    private func uniqueName(_ name: String, among used: inout Set<String>) -> String {
        let base = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var candidate = base.isEmpty ? "Custom" : base
        var counter = 2
        while used.contains(candidate.lowercased()) {
            candidate = "\(base) (\(counter))"
            counter += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }
}

extension EntryPayload {
    fileprivate var customCategoryID: String? {
        if case .custom(let custom) = self { return custom.categoryID.rawValue }
        return nil
    }
}

extension DiaperContents {
    fileprivate var spreadsheetName: String {
        switch self {
        case .wet: "Wet"
        case .dirty: "Dirty"
        case .both: "Mixed"
        }
    }
}

extension BottleContents {
    fileprivate var spreadsheetName: String {
        switch self {
        case .breastMilk: "Breast milk"
        case .formula: "Formula"
        case .mixed: "Mixed"
        }
    }
}

extension MedicationUnit {
    var spreadsheetName: String {
        switch self {
        case .milliliters: "ml"
        case .milligrams: "mg"
        case .drops: "drops"
        case .tablets: "tablets"
        case .sachets: "sachets"
        case .puffs: "puffs"
        case .sprays: "sprays"
        case .units: "units"
        case .other(let unit): unit
        }
    }
}

extension Breast {
    fileprivate var spreadsheetName: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        }
    }
}
