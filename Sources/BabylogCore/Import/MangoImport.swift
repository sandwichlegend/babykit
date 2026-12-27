import Foundation

/// A CSV file in Mango Baby's per-Baby export zip.
public enum MangoFile: String, CaseIterable, Hashable, Sendable {
    case nursing = "Nursing"
    case bottle = "Bottle"
    case pumping = "Pumping"
    case diaper = "Diaper"
    case sleep = "Sleep"
    case weight = "Weight"
    case length = "Length"
    case headSize = "Head Size"
    case bath = "Bath"
    case tummyTime = "Tummy Time"
    case temperature = "Temperature"
    case medication = "Medication"
    case solid = "Solid"
    case notes = "Notes"

    public var fileName: String { rawValue + ".csv" }
}

public struct MangoImportSummary: Hashable, Sendable {
    public struct FileCount: Hashable, Sendable, Identifiable {
        public var file: MangoFile
        public var imported = 0
        /// Rows matching an Entry an earlier Import brought in.
        public var alreadyImported = 0
        /// Rows that could not be read, in file order.
        public var skipped: [MangoSkippedRow] = []

        public var unreadable: Int { skipped.count }

        public var id: MangoFile { file }
    }

    /// Files that had rows, in Mango's order.
    public var files: [FileCount]
    /// Names of the Custom categories this Import created.
    public var createdCategories: [String]
    /// Names of the Medications this Import created.
    public var createdMedications: [String] = []

    public var imported: Int { files.map(\.imported).reduce(0, +) }
    public var alreadyImported: Int { files.map(\.alreadyImported).reduce(0, +) }
    public var unreadable: Int { files.map(\.unreadable).reduce(0, +) }
}

public struct MangoSkippedRow: Hashable, Sendable, Identifiable {
    public struct Cell: Hashable, Sendable {
        public var column: String
        public var value: String
    }

    /// 1 for the first row after the header.
    public var row: Int
    public var cells: [Cell]
    public var reason: MangoSkipReason

    public var id: Int { row }
}

public enum MangoSkipReason: Error, Hashable, Sendable {
    case missingValue(column: String)
    case unreadableValue(column: String, value: String)
    /// A nursing row whose sides are both 0 seconds.
    case noDuration
    /// A Notes row with no text.
    case emptyNote
    /// A row of a Medication the Family doesn't have, and no row of that name in the file gives a unit.
    case medicationWithoutUnit(name: String)
}

public enum MangoImportError: Error, Equatable {
    case notAMangoExport
}

/// What a Mango Import would add, worked out without writing anything.
public struct MangoImportPlan: Sendable {
    public let babyID: BabyID
    let familyID: FamilyID
    /// The counts the Import reports once it is confirmed.
    public let summary: MangoImportSummary
    let categories: [CustomCategory]
    let medications: [Medication]
    let additions: [(file: MangoFile, entry: Entry)]

    /// The Entries this plan adds from one file, in the file's order.
    public func entries(from file: MangoFile) -> [Entry] {
        additions.filter { $0.file == file }.map(\.entry)
    }

    /// A Custom category the plan creates or reuses, by ID.
    public func categoryName(_ id: CustomCategoryID) -> String? {
        categories.first { $0.id == id }?.name
    }

    /// A Medication the plan creates or reuses, by ID.
    public func medicationName(_ id: MedicationID) -> String? {
        medications.first { $0.id == id }?.name
    }
}

extension BabyLog {
    /// Reads Mango's export zip for one Baby and works out what an Import would add. Nothing is written.
    public func planMangoImport(_ zip: Data, for babyID: BabyID) throws -> MangoImportPlan {
        try planMangoImport(try MangoArchive(zip), for: babyID)
    }

    /// Reads Mango's export zip for a Baby that hasn't been created yet. Nothing is written.
    public func planMangoImport(_ zip: Data, forNewBabyIn familyID: FamilyID) throws -> MangoImportPlan {
        try planMangoImport(try MangoArchive(zip), forNewBabyIn: familyID)
    }

    /// Works out what importing a Mango export into one Baby would add. Nothing is written.
    /// A row is left out only when it matches an Entry an earlier Import brought in, so the same zip twice adds nothing.
    public func planMangoImport(_ archive: MangoArchive, for babyID: BabyID) throws -> MangoImportPlan {
        guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
        try requireParent(in: baby.familyID)
        let key = babyID.rawValue
        let medicationCategories = Set(try customCategories(in: baby.familyID)
            .filter { $0.name.lowercased() == MangoCategory.medicationBeforeDoses }.map(\.id))
        let imported = Set(try entries(matching: #Predicate { $0.babyID == key }).filter(\.isImported).map {
            ImportKey($0, medicationCategoriesBeforeDoses: medicationCategories)
        })
        return try buildMangoImportPlan(archive, babyID: babyID, familyID: baby.familyID, imported: imported)
    }

    /// Works out what importing a Mango export into a Baby that hasn't been created yet would add. Nothing is written.
    public func planMangoImport(_ archive: MangoArchive, forNewBabyIn familyID: FamilyID) throws -> MangoImportPlan {
        guard try family(familyID) != nil else { throw StoreError.notFound(.family, id: familyID.rawValue) }
        try requireParent(in: familyID)
        return try buildMangoImportPlan(archive, babyID: BabyID(), familyID: familyID, imported: [])
    }

    private func buildMangoImportPlan(_ archive: MangoArchive, babyID: BabyID, familyID: FamilyID, imported: Set<ImportKey>) throws -> MangoImportPlan {
        let tables = archive.tables
        let existing = try customCategories(in: familyID)
        var categories = Dictionary(
            existing.map { (CategoryName(name: $0.name, mode: $0.mode), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var created: [CustomCategory] = []
        let existingMedications = try medications(in: familyID, includeArchived: true)
        var medications = Dictionary(existingMedications.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        let fileUnits = Dictionary(tables[.medication]?.rows.compactMap { row -> (String, MedicationUnit)? in
            guard case .dose(let name, _, let amount?)? = try? MangoFile.medication.item(from: row).payload,
                  let unit = amount.unit
            else { return nil }
            return (name.lowercased(), MangoValue.medicationUnit(unit))
        } ?? [], uniquingKeysWith: { first, _ in first })
        var unusedMedications: [MedicationID: Medication] = [:]
        var createdMedications: [Medication] = []
        var additions: [(file: MangoFile, entry: Entry)] = []
        var summary = MangoImportSummary(files: [], createdCategories: [])

        for file in MangoFile.allCases {
            guard let table = tables[file], !table.rows.isEmpty else { continue }
            var count = MangoImportSummary.FileCount(file: file)
            func skip(_ row: CSVTable.Row, _ reason: MangoSkipReason) {
                count.skipped.append(MangoSkippedRow(
                    row: row.number,
                    cells: row.cells.map { MangoSkippedRow.Cell(column: $0.column, value: $0.value) },
                    reason: reason
                ))
            }
            for row in table.rows {
                let item: MangoItem
                do throws(MangoSkipReason) {
                    item = try file.item(from: row)
                } catch {
                    skip(row, error)
                    continue
                }
                var notes = item.notes
                let payload: EntryPayload
                switch item.payload {
                case .entry(let entry):
                    payload = entry
                case .custom(let spec, let timing, let amount):
                    let name = CategoryName(name: spec.name, mode: spec.mode)
                    if categories[name] == nil {
                        let category = CustomCategory(
                            familyID: familyID,
                            name: spec.name,
                            mode: spec.mode,
                            unit: spec.unit ?? amount?.unit,
                            tracksNumber: spec.tracksNumber
                        ).normalized
                        created.append(category)
                        categories[name] = category
                        summary.createdCategories.append(spec.name)
                    }
                    let category = categories[name]!
                    var value: Double?
                    if let amount {
                        if category.tracksNumber, amount.unit == nil || amount.unit?.lowercased() == category.unit?.lowercased() {
                            value = amount.value
                        } else {
                            notes = joinedNotes(amount.text, notes)
                        }
                    }
                    payload = .custom(CustomEntry(categoryID: category.id, timing: timing, value: value))
                case .dose(let name, let at, let amount):
                    let unit = amount?.unit.map(MangoValue.medicationUnit)
                    let key = name.lowercased()
                    if medications[key] == nil {
                        guard let fileUnit = fileUnits[key] else {
                            skip(row, .medicationWithoutUnit(name: name))
                            continue
                        }
                        let medication = Medication(familyID: familyID, name: name, unit: fileUnit).normalized
                        medications[key] = medication
                        unusedMedications[medication.id] = medication
                    }
                    let medication = medications[key]!
                    var value: Double?
                    if let amount {
                        if unit == nil || unit == medication.unit {
                            value = amount.value
                        } else {
                            notes = joinedNotes(amount.text, notes)
                        }
                    }
                    payload = .dose(Dose(medicationID: medication.id, at: at, amount: value))
                }
                let entry = Entry(
                    babyID: babyID,
                    payload: payload,
                    notes: notes,
                    loggedBy: currentMemberID,
                    lastEditedBy: currentMemberID,
                    isImported: true,
                    createdAt: now
                )
                guard ImportKey.keysEarlierImportsUsed(for: entry).allSatisfy({ !imported.contains($0) }) else {
                    count.alreadyImported += 1
                    continue
                }
                if case .dose(let dose) = entry.payload, let medication = unusedMedications.removeValue(forKey: dose.medicationID) {
                    createdMedications.append(medication)
                    summary.createdMedications.append(medication.name)
                }
                additions.append((file, entry))
                count.imported += 1
            }
            summary.files.append(count)
        }
        return MangoImportPlan(
            babyID: babyID,
            familyID: familyID,
            summary: summary,
            categories: existing + created,
            medications: existingMedications + createdMedications,
            additions: additions
        )
    }

    /// Adds what the plan found. Entries are marked imported and credited to the Member who planned the Import.
    @discardableResult
    public func importMango(_ plan: MangoImportPlan) throws -> MangoImportSummary {
        try transaction {
            try requireParent(in: plan.familyID)
            let present = Set(try customCategories(in: plan.familyID).map(\.id))
            for category in plan.categories where !present.contains(category.id) {
                try insert(category, in: plan.familyID)
            }
            let presentMedications = Set(try medications(in: plan.familyID, includeArchived: true).map(\.id))
            for medication in plan.medications where !presentMedications.contains(medication.id) {
                try insert(medication, in: plan.familyID)
            }
            for (_, entry) in plan.additions {
                try insert(entry, in: plan.familyID)
            }
            return plan.summary
        }
    }

    /// Plans and confirms a Mango Import in one step.
    @discardableResult
    public func importMango(_ zip: Data, for babyID: BabyID) throws -> MangoImportSummary {
        try importMango(try planMangoImport(zip, for: babyID))
    }
}

private struct ImportKey: Hashable {
    private static let medicationBeforeDoses = "medication-before-doses"

    var kind: String
    var second: Int

    init(_ entry: Entry, medicationCategoriesBeforeDoses: Set<CustomCategoryID> = []) {
        kind = switch entry.payload {
        case .custom(let custom) where medicationCategoriesBeforeDoses.contains(custom.categoryID): Self.medicationBeforeDoses
        case .custom(let custom): "custom:" + custom.categoryID.rawValue
        case .measurement(let measurement): "measurement:" + measurement.kind.rawValue
        case .dose(let dose): "dose:" + dose.medicationID.rawValue
        default: entry.kind.rawValue
        }
        second = Int(entry.startedAt.timeIntervalSince1970.rounded(.down))
    }

    static func keysEarlierImportsUsed(for entry: Entry) -> [ImportKey] {
        let key = ImportKey(entry)
        guard entry.kind == .dose else { return [key] }
        return [key, ImportKey(kind: medicationBeforeDoses, second: key.second)]
    }

    private init(kind: String, second: Int) {
        self.kind = kind
        self.second = second
    }
}

struct CategoryName: Hashable {
    var name: String
    var mode: CustomCategoryMode

    init(name: String, mode: CustomCategoryMode) {
        self.name = name.lowercased()
        self.mode = mode
    }
}

/// The CSV files of Mango Baby's per-Baby export zip.
public struct MangoArchive: Sendable {
    var tables: [MangoFile: CSVTable] = [:]

    public init(_ zip: Data) throws {
        try self.init(zip: try ZipArchive(zip))
    }

    init(zip: ZipArchive) throws {
        for (path, data) in zip.files {
            let name = (path as NSString).lastPathComponent
            guard !path.hasPrefix("__MACOSX/"), !name.hasPrefix("._"),
                  let file = MangoFile.allCases.first(where: { $0.fileName.caseInsensitiveCompare(name) == .orderedSame })
            else { continue }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            tables[file] = CSVTable(text)
        }
        guard !tables.isEmpty else { throw MangoImportError.notAMangoExport }
    }
}

private struct MangoCategory {
    var name: String
    var mode: CustomCategoryMode
    var tracksNumber = false
    var unit: String?

    static let bath = MangoCategory(name: "Bath", mode: .timed)
    static let tummyTime = MangoCategory(name: "Tummy Time", mode: .timed)
    static let temperature = MangoCategory(name: "Temperature", mode: .moment, tracksNumber: true, unit: "°C")
    static let medicationBeforeDoses = "medication"
    static let solids = MangoCategory(name: "Solids", mode: .moment)
    static let notes = MangoCategory(name: "Notes", mode: .moment)
}

private struct MangoAmount {
    var value: Double
    var unit: String?
    var text: String
}

private struct MangoItem {
    enum Payload {
        case entry(EntryPayload)
        case custom(MangoCategory, CustomTiming, amount: MangoAmount?)
        case dose(medication: String, at: Date, amount: MangoAmount?)
    }

    var payload: Payload
    var notes: String
}

extension MangoFile {
    fileprivate func item(from row: CSVTable.Row) throws(MangoSkipReason) -> MangoItem {
        func required(_ column: String) throws(MangoSkipReason) -> String {
            guard let cell = row[column] else { throw .missingValue(column: column) }
            return cell
        }
        func parsed<Value>(_ column: String, _ cell: String, _ parse: (String) -> Value?) throws(MangoSkipReason) -> Value {
            guard let value = parse(cell) else { throw .unreadableValue(column: column, value: cell) }
            return value
        }
        func duration(_ column: String) throws(MangoSkipReason) -> TimeInterval {
            guard let cell = row[column] else { return 0 }
            return try parsed(column, cell, MangoValue.duration)
        }
        func optional(_ column: String, _ parse: (String) -> Double?) throws(MangoSkipReason) -> Double? {
            guard let cell = row[column] else { return nil }
            return try parsed(column, cell, parse)
        }
        let time = try parsed("Time", try required("Time"), MangoValue.time)
        let notes = row["Notes"] ?? ""
        func item(_ payload: EntryPayload, notes: String = notes) -> MangoItem {
            MangoItem(payload: .entry(payload), notes: notes)
        }
        func custom(_ category: MangoCategory, _ timing: CustomTiming, notes: String = notes, amount: MangoAmount? = nil) -> MangoItem {
            MangoItem(payload: .custom(category, timing, amount: amount), notes: notes)
        }

        switch self {
        case .nursing:
            let left = try duration("Left Duration"), right = try duration("Right Duration")
            let first: Breast
            switch row["Starting Side"] {
            case nil: first = .left
            case let side?:
                switch side.lowercased() {
                case "left": first = .left
                case "right": first = .right
                default: throw .unreadableValue(column: "Starting Side", value: side)
                }
            }
            let order: [(Breast, TimeInterval)] = first == .left ? [(.left, left), (.right, right)] : [(.right, right), (.left, left)]
            var start = time
            var sides: [Side<Breast>] = []
            for (breast, length) in order where length > 0 {
                sides.append(Side(breast: breast, start: start, end: start + length))
                start += length
            }
            guard !sides.isEmpty else { throw .noDuration }
            return item(.breastfeed(Breastfeed(sides: sides, endedAt: start)))

        case .diaper:
            let kind = try required("Kind")
            let contents: DiaperContents = switch kind.lowercased() {
            case "wet": .wet
            case "dirty": .dirty
            case "mixed", "both": .both
            default: throw .unreadableValue(column: "Kind", value: kind)
            }
            return item(.diaper(DiaperChange(at: time, contents: contents)))

        case .weight, .length, .headSize:
            let (column, kind, parse): (String, MeasurementKind, (String) -> Double?) = switch self {
            case .weight: ("Weight", .weight, MangoValue.mass)
            case .length: ("Length", .height, MangoValue.length)
            default: ("Head Size", .headCircumference, MangoValue.length)
            }
            let value = try parsed(column, try required(column), parse)
            return item(.measurement(BabyMeasurement(at: time, kind: kind, value: value)))

        case .bottle:
            let amount = try optional("Amount", MangoValue.volume)
            var extra = notes
            var contents: BottleContents?
            if let kind = row["Kind"] {
                switch kind.lowercased() {
                case let kind where kind.contains("breast"): contents = .breastMilk
                case let kind where kind.contains("formula"): contents = .formula
                case let kind where kind.contains("mix"): contents = .mixed
                default: extra = joinedNotes(kind, notes)
                }
            }
            return item(.bottle(BottleFeed(at: time, amount: amount.map(Volume.init(milliliters:)), contents: contents)), notes: extra)

        case .pumping:
            let length = try duration("Duration")
            let left = try optional("Left Amount", MangoValue.volume)
            let right = try optional("Right Amount", MangoValue.volume)
            var amounts: [PumpingBreast: Volume] = [:]
            amounts[.left] = left.map(Volume.init(milliliters:))
            amounts[.right] = right.map(Volume.init(milliliters:))
            let breast: PumpingBreast = switch (amounts[.left], amounts[.right]) {
            case (.some, nil): .left
            case (nil, .some): .right
            default: .both
            }
            let extra = amounts.isEmpty ? joinedNotes(row["Total Amount"].map { "Total \($0)" }, notes) : notes
            return item(.pumping(PumpingSession(
                sides: [Side(breast: breast, start: time, end: time + length)],
                amounts: amounts,
                endedAt: time + length
            )), notes: extra)

        case .sleep:
            let length = try duration("Duration")
            return item(.sleep(Sleep(start: time, end: time + length)))

        case .bath, .tummyTime:
            let length = try duration("Duration")
            return custom(self == .bath ? .bath : .tummyTime, .timed(start: time, end: time + length))

        case .temperature:
            let value = try optional("Temperature", MangoValue.temperature)
            return custom(.temperature, .moment(at: time), amount: value.map { MangoAmount(value: $0, unit: "°C", text: "") })

        case .medication:
            let name = try required("Medication")
            let cell = row["Amount"]
            let amount = try cell.map { cell throws(MangoSkipReason) in try parsed("Amount", cell, MangoValue.amount) }
            return MangoItem(
                payload: .dose(medication: name, at: time, amount: amount.map { MangoAmount(value: $0.value, unit: $0.unit, text: cell!) }),
                notes: notes
            )

        case .solid:
            return custom(.solids, .moment(at: time), notes: joinedNotes(row["Kind"], row["Amount"], notes))

        case .notes:
            guard !notes.isEmpty else { throw .emptyNote }
            return custom(.notes, .moment(at: time))
        }
    }
}

func joinedNotes(_ parts: String?...) -> String {
    parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
}
