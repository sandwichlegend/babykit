import Foundation

/// The complete JSON file in an Export, which babylog restores from. `docs/export-format.md` documents it for other apps.
public struct FamilyArchive: Hashable, Sendable, Codable {
    public static let formatName = "babylog.family"
    public static let currentVersion = 9
    public static let fileName = "babylog-family.json"

    public var format: String
    public var version: Int
    public var exportedAt: Date
    public var family: Family
    public var members: [Member]
    public var babies: [Baby]
    public var customCategories: [CustomCategory]
    public var medications: [Medication]
    public var entries: [Entry]
    /// Absent from Exports made before Goals existed.
    public var goals: [Goal] = []

    public struct Family: Hashable, Sendable, Codable {
        public var id: String
        public var name: String
        public var settings: Settings
        /// The Member ID of the Family owner. Absent from Exports made before roles existed.
        public var ownerID: String? = nil
    }

    public struct Settings: Hashable, Sendable, Codable {
        public var timerLimits: TimerLimits
        public var bottleContentsDefault: BottleContents?
        public var diaperContentsDefault: DiaperContents?
        /// Absent from Exports made before the Overnight existed, which restore with the default.
        public var overnight: OvernightWindow? = nil

        public init(_ settings: FamilySettings) {
            timerLimits = TimerLimits(
                side: settings.timerLimits.side?.timeInterval,
                pumping: settings.timerLimits.pumping?.timeInterval,
                sleep: settings.timerLimits.sleep?.timeInterval
            )
            bottleContentsDefault = settings.bottleContentsDefault
            diaperContentsDefault = settings.diaperContentsDefault
            overnight = settings.overnight
        }

        var domain: FamilySettings {
            FamilySettings(
                timerLimits: BabylogCore.TimerLimits(
                    side: timerLimits.side.map { .seconds($0) },
                    pumping: timerLimits.pumping.map { .seconds($0) },
                    sleep: timerLimits.sleep.map { .seconds($0) }
                ),
                bottleContentsDefault: bottleContentsDefault,
                diaperContentsDefault: diaperContentsDefault,
                overnight: overnight ?? .default
            )
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(timerLimits, forKey: .timerLimits)
            try container.encode(bottleContentsDefault, forKey: .bottleContentsDefault)
            try container.encode(diaperContentsDefault, forKey: .diaperContentsDefault)
            try container.encode(overnight, forKey: .overnight)
        }
    }

    /// Seconds. `nil` means no limit.
    public struct TimerLimits: Hashable, Sendable, Codable {
        public var side: Double?
        public var pumping: Double?
        public var sleep: Double?

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(side, forKey: .side)
            try container.encode(pumping, forKey: .pumping)
            try container.encode(sleep, forKey: .sleep)
        }
    }

    public struct Member: Hashable, Sendable, Codable {
        public var id: String
        public var displayName: String
        /// Absent from Exports made before roles existed, whose Members are all Parents.
        public var role: MemberRole? = nil
    }

    public struct Baby: Hashable, Sendable, Codable {
        public var id: String
        public var name: String
        public var birthDate: Date
        public var sex: Sex
        public var dueDate: Date?
        /// A base64 JPEG. A Baby has at most one of `photo` and `emoji`.
        public var photo: String? = nil
        public var emoji: String? = nil
        /// Only with `emoji`. `nil` means the color the Baby's ID gives them.
        public var emojiColor: AvatarColor? = nil
        public var birthTime: ClockTime? = nil
    }

    public struct CustomCategory: Hashable, Sendable, Codable {
        public var id: String
        public var name: String
        public var mode: CustomCategoryMode
        public var tracksNumber: Bool
        public var unit: String?
        /// Seconds. `nil` means no limit.
        public var timerLimit: Double?
        public var iconSymbol: String? = nil
        public var colorName: String? = nil
        public var deletedAt: Date?
    }

    public struct Medication: Hashable, Sendable, Codable {
        public var id: String
        public var name: String
        public var unit: MedicationUnit
        public var symbol: String?
        public var archivedAt: Date?
        public var defaultDoses: [DefaultDose]
    }

    public struct DefaultDose: Hashable, Sendable, Codable {
        public var babyID: String
        public var amount: Double
    }

    public struct Goal: Hashable, Sendable, Codable {
        public var id: String
        public var babyID: String
        public var name: String?
        public var subject: GoalSubject
        public var metric: GoalMetric
        public var schedule: GoalSchedule
        public var preset: GoalPresetTag?
        public var createdAt: Date
        public var archivedAt: Date?
    }

    public struct Entry: Hashable, Sendable, Codable {
        public var id: String
        public var babyID: String
        public var payload: EntryPayload
        public var notes: String
        public var loggedBy: String
        public var lastEditedBy: String
        public var isImported: Bool
        public var createdAt: Date
        public var deletedAt: Date?

        private enum CodingKeys: String, CodingKey {
            case id, babyID, kind, details, notes, loggedBy, lastEditedBy, isImported, createdAt, deletedAt
        }

        init(id: String, babyID: String, payload: EntryPayload, notes: String, loggedBy: String, lastEditedBy: String, isImported: Bool, createdAt: Date, deletedAt: Date?) {
            self.id = id
            self.babyID = babyID
            self.payload = payload
            self.notes = notes
            self.loggedBy = loggedBy
            self.lastEditedBy = lastEditedBy
            self.isImported = isImported
            self.createdAt = createdAt
            self.deletedAt = deletedAt
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            babyID = try container.decode(String.self, forKey: .babyID)
            let kind = try container.decode(EntryKind.self, forKey: .kind)
            payload = try kind.decodeDetails(from: container.superDecoder(forKey: .details))
            notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
            loggedBy = try container.decode(String.self, forKey: .loggedBy)
            lastEditedBy = try container.decodeIfPresent(String.self, forKey: .lastEditedBy) ?? loggedBy
            isImported = try container.decodeIfPresent(Bool.self, forKey: .isImported) ?? false
            createdAt = try container.decode(Date.self, forKey: .createdAt)
            deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(babyID, forKey: .babyID)
            try container.encode(payload.kind, forKey: .kind)
            try payload.encodeDetails(to: container.superEncoder(forKey: .details))
            try container.encode(notes, forKey: .notes)
            try container.encode(loggedBy, forKey: .loggedBy)
            try container.encode(lastEditedBy, forKey: .lastEditedBy)
            try container.encode(isImported, forKey: .isImported)
            try container.encode(createdAt, forKey: .createdAt)
            try container.encode(deletedAt, forKey: .deletedAt)
        }
    }
}

extension FamilyArchive {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = try container.decode(String.self, forKey: .format)
        version = try container.decode(Int.self, forKey: .version)
        exportedAt = try container.decode(Date.self, forKey: .exportedAt)
        family = try container.decode(Family.self, forKey: .family)
        members = try container.decode([Member].self, forKey: .members)
        babies = try container.decode([Baby].self, forKey: .babies)
        customCategories = try container.decode([CustomCategory].self, forKey: .customCategories)
        medications = try container.decodeIfPresent([Medication].self, forKey: .medications) ?? []
        entries = try container.decode([Entry].self, forKey: .entries)
        goals = try container.decodeIfPresent([Goal].self, forKey: .goals) ?? []
        // Version 8 clients export only the empty fallback for a synced Custom goal.
        goals.removeAll { $0.schedule == .ageStepped(steps: [], endsAfterLastStep: true) }
        for goal in goals {
            if case .custom(_, let targets) = goal.schedule, targets.isEmpty {
                throw FamilyArchiveError.notABabylogExport
            }
        }
    }
}

public enum FamilyArchiveError: Error, Equatable {
    case notABabylogExport
    case newerVersion(Int)
    case familyNotEmpty
    case unknownBaby(String)
    case invalidAvatar(String)
    case unknownCustomCategory(String)
    case unknownMedication(String)
    case wrongUnit(String)
}

extension FamilyArchive {
    /// Reads the JSON document, or the whole Export zip that holds it.
    public static func decode(_ data: Data) throws -> FamilyArchive {
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
            guard let json = jsonEntry(in: try ZipArchive(data)) else { throw FamilyArchiveError.notABabylogExport }
            return try decode(json)
        }
        guard let version = headerVersion(of: data) else { throw FamilyArchiveError.notABabylogExport }
        guard version <= currentVersion else { throw FamilyArchiveError.newerVersion(version) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            for style in [Date.ISO8601FormatStyle(includingFractionalSeconds: true), Date.ISO8601FormatStyle()] {
                if let date = try? style.parse(text) { return date }
            }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not an ISO 8601 date: \(text)"))
        }
        return try decoder.decode(FamilyArchive.self, from: data)
    }

    /// The JSON file in an Export zip. Finder's `__MACOSX` copies and `._` resource forks are not it.
    static func jsonEntry(in zip: ZipArchive) -> Data? {
        zip.files.first { path, _ in
            let name = (path as NSString).lastPathComponent
            return !path.hasPrefix("__MACOSX/") && !name.hasPrefix("._") && name == fileName
        }?.value
    }

    static func headerVersion(of data: Data) -> Int? {
        struct Header: Decodable { var format: String?; var version: Int? }
        guard let header = try? JSONDecoder().decode(Header.self, from: data), header.format == formatName else { return nil }
        return header.version
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return try encoder.encode(self)
    }
}

extension EntryKind: Codable {}

/// An Entry's details in the Export file's shape, so a payload sent between devices reads the same way an Export does.
extension EntryPayload: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, details
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self = try container.decode(EntryKind.self, forKey: .kind).decodeDetails(from: container.superDecoder(forKey: .details))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try encodeDetails(to: container.superEncoder(forKey: .details))
    }
}
extension DiaperContents: Codable {}
extension BottleContents: Codable {}
extension SleepLocation: Codable {}
extension MeasurementKind: Codable {}
extension Sex: Codable {}
extension CustomCategoryMode: Codable {}
extension MedicationUnit: Codable {}

private struct DiaperDetails: Codable {
    var at: Date
    var contents: DiaperContents
}

/// A Side as the file writes it. A Moment's Sides have no times.
private struct ArchivedSide<Choice: SideChoice>: Codable {
    var breast: Choice
    var start: Date?
    var end: Date?
}

/// Set `at` only for a Moment.
private struct BreastfeedDetails: Codable {
    var at: Date?
    var sides: [ArchivedSide<Breast>]
    var endedAt: Date?
}

private struct BottleDetails: Codable {
    var at: Date
    var amountMilliliters: Double?
    var contents: BottleContents?
    var start: Date?
    var end: Date?
}

/// Set `at` only for a Moment.
private struct PumpingDetails: Codable {
    var at: Date?
    var sides: [ArchivedSide<PumpingBreast>]
    var leftMilliliters: Double?
    var rightMilliliters: Double?
    var bothMilliliters: Double?
    var endedAt: Date?
}

private struct SleepDetails: Codable {
    var start: Date
    var end: Date?
    var location: SleepLocation?
}

private struct MeasurementDetails: Codable {
    var at: Date
    var kind: MeasurementKind
    var value: Double
    var unit: String
}

private struct DoseDetails: Codable {
    var medicationID: String
    var at: Date
    var amount: Double?
}

private struct NoteDetails: Codable {
    var at: Date
}

private struct CustomDetails: Codable {
    var categoryID: String
    var mode: CustomCategoryMode
    var at: Date?
    var start: Date?
    var end: Date?
    var value: Double?
}

extension MeasurementKind {
    /// The metric unit babylog stores the kind in.
    public var unitSymbol: String {
        switch self {
        case .weight: "kg"
        case .height, .headCircumference: "cm"
        }
    }
}

extension EntryKind {
    fileprivate func decodeDetails(from decoder: any Decoder) throws -> EntryPayload {
        switch self {
        case .diaper:
            let details = try DiaperDetails(from: decoder)
            return .diaper(DiaperChange(at: details.at, contents: details.contents))
        case .breastfeed:
            let details = try BreastfeedDetails(from: decoder)
            return .breastfeed(Breastfeed(try SideTiming(at: details.at, sides: details.sides, endedAt: details.endedAt, decoder: decoder)))
        case .bottle:
            let details = try BottleDetails(from: decoder)
            return .bottle(BottleFeed(
                at: details.at,
                amount: details.amountMilliliters.map(Volume.init(milliliters:)),
                contents: details.contents,
                start: details.start,
                end: details.end
            ))
        case .pumping:
            let details = try PumpingDetails(from: decoder)
            var amounts: [PumpingBreast: Volume] = [:]
            amounts[.left] = details.leftMilliliters.map(Volume.init(milliliters:))
            amounts[.right] = details.rightMilliliters.map(Volume.init(milliliters:))
            amounts[.both] = details.bothMilliliters.map(Volume.init(milliliters:))
            let timing = try SideTiming(at: details.at, sides: details.sides, endedAt: details.endedAt, decoder: decoder)
            return .pumping(PumpingSession(timing, amounts: amounts))
        case .sleep:
            let details = try SleepDetails(from: decoder)
            return .sleep(Sleep(start: details.start, end: details.end, location: details.location))
        case .measurement:
            let details = try MeasurementDetails(from: decoder)
            guard details.unit == details.kind.unitSymbol else { throw FamilyArchiveError.wrongUnit(details.unit) }
            return .measurement(BabyMeasurement(at: details.at, kind: details.kind, value: details.value))
        case .custom:
            let details = try CustomDetails(from: decoder)
            let timing: CustomTiming
            switch details.mode {
            case .moment:
                guard let at = details.at ?? details.start else { throw DecodingError.keyNotFound(DetailKey.at, .init(codingPath: decoder.codingPath, debugDescription: "A moment needs \"at\"")) }
                timing = .moment(at: at)
            case .timed:
                guard let start = details.start ?? details.at else { throw DecodingError.keyNotFound(DetailKey.start, .init(codingPath: decoder.codingPath, debugDescription: "A timed Entry needs \"start\"")) }
                timing = .timed(start: start, end: details.end)
            }
            return .custom(CustomEntry(categoryID: CustomCategoryID(rawValue: details.categoryID), timing: timing, value: details.value))
        case .dose:
            let details = try DoseDetails(from: decoder)
            return .dose(Dose(medicationID: MedicationID(rawValue: details.medicationID), at: details.at, amount: details.amount))
        case .note:
            return .note(Note(at: try NoteDetails(from: decoder).at))
        }
    }
}

private enum DetailKey: String, CodingKey {
    case at, start
}

extension SideTiming {
    fileprivate init(at: Date?, sides: [ArchivedSide<Choice>], endedAt: Date?, decoder: any Decoder) throws {
        if let at {
            self = .moment(at: at, sides: sides.map(\.breast))
            return
        }
        let timed = try sides.map { side in
            guard let start = side.start else {
                throw DecodingError.keyNotFound(DetailKey.start, .init(codingPath: decoder.codingPath, debugDescription: "A timed Side needs \"start\""))
            }
            return Side(breast: side.breast, start: start, end: side.end)
        }
        self = .timed(SideTimer(sides: timed, endedAt: endedAt))
    }

    fileprivate var archived: (at: Date?, sides: [ArchivedSide<Choice>], endedAt: Date?) {
        switch self {
        case .timed(let timer):
            (nil, timer.sides.map { ArchivedSide(breast: $0.breast, start: $0.start, end: $0.end) }, timer.endedAt)
        case .moment(let at, let breasts):
            (at, breasts.map { ArchivedSide(breast: $0) }, nil)
        }
    }
}

extension EntryPayload {
    fileprivate func encodeDetails(to encoder: any Encoder) throws {
        switch self {
        case .diaper(let diaper):
            try DiaperDetails(at: diaper.at, contents: diaper.contents).encode(to: encoder)
        case .breastfeed(let breastfeed):
            let archived = breastfeed.timing.archived
            try BreastfeedDetails(at: archived.at, sides: archived.sides, endedAt: archived.endedAt).encode(to: encoder)
        case .bottle(let bottle):
            try BottleDetails(
                at: bottle.at,
                amountMilliliters: bottle.amount?.milliliters,
                contents: bottle.contents,
                start: bottle.start,
                end: bottle.end
            ).encode(to: encoder)
        case .pumping(let pumping):
            let archived = pumping.timing.archived
            try PumpingDetails(
                at: archived.at,
                sides: archived.sides,
                leftMilliliters: pumping.amounts[.left]?.milliliters,
                rightMilliliters: pumping.amounts[.right]?.milliliters,
                bothMilliliters: pumping.amounts[.both]?.milliliters,
                endedAt: archived.endedAt
            ).encode(to: encoder)
        case .sleep(let sleep):
            try SleepDetails(start: sleep.start, end: sleep.end, location: sleep.location).encode(to: encoder)
        case .measurement(let measurement):
            try MeasurementDetails(at: measurement.at, kind: measurement.kind, value: measurement.value, unit: measurement.kind.unitSymbol).encode(to: encoder)
        case .custom(let custom):
            let details = switch custom.timing {
            case .moment(let at):
                CustomDetails(categoryID: custom.categoryID.rawValue, mode: .moment, at: at, value: custom.value)
            case .timed(let start, let end):
                CustomDetails(categoryID: custom.categoryID.rawValue, mode: .timed, start: start, end: end, value: custom.value)
            }
            try details.encode(to: encoder)
        case .dose(let dose):
            try DoseDetails(medicationID: dose.medicationID.rawValue, at: dose.at, amount: dose.amount).encode(to: encoder)
        case .note(let note):
            try NoteDetails(at: note.at).encode(to: encoder)
        }
    }
}
