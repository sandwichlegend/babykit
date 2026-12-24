import Foundation

extension FieldKey {
    public static let name: FieldKey = "name"
    public static let createdAt: FieldKey = "createdAt"
    public static let deletedAt: FieldKey = "deletedAt"

    public static let timerLimitSide: FieldKey = "timerLimitSide"
    public static let timerLimitPumping: FieldKey = "timerLimitPumping"
    public static let timerLimitSleep: FieldKey = "timerLimitSleep"
    public static let bottleContentsDefault: FieldKey = "bottleContentsDefault"
    public static let diaperContentsDefault: FieldKey = "diaperContentsDefault"
    public static let overnightStart: FieldKey = "overnightStart"
    public static let overnightEnd: FieldKey = "overnightEnd"

    public static let displayName: FieldKey = "displayName"
    public static let ownerID: FieldKey = "ownerID"
    public static let role: FieldKey = "role"

    public static let birthDate: FieldKey = "birthDate"
    public static let sex: FieldKey = "sex"
    public static let dueDate: FieldKey = "dueDate"
    public static let encryptedAvatar: FieldKey = "encryptedAvatar"
    public static let encryptedEmojiColor: FieldKey = "encryptedEmojiColor"
    public static let encryptedBirthTime: FieldKey = "encryptedBirthTime"

    public static let mode: FieldKey = "mode"
    public static let unit: FieldKey = "unit"
    public static let tracksNumber: FieldKey = "tracksNumber"
    public static let timerLimit: FieldKey = "timerLimit"
    public static let iconSymbol: FieldKey = "iconSymbol"
    public static let colorName: FieldKey = "colorName"

    public static let archivedAt: FieldKey = "archivedAt"
    public static let symbol: FieldKey = "symbol"
    public static let amount: FieldKey = "amount"

    public static let subjectKind: FieldKey = "subjectKind"
    public static let filter: FieldKey = "filter"
    public static let metric: FieldKey = "metric"
    public static let schedule: FieldKey = "schedule"
    public static let presetGroupID: FieldKey = "presetGroupID"
    public static let presetKind: FieldKey = "presetKind"
}

extension Family: FieldMapConvertible {
    public static let recordType = RecordType.family

    public var recordID: String { id.rawValue }

    public var fields: FieldMap {
        var writer = FieldWriter()
        writer.set(.name, name)
        writer.set(.createdAt, createdAt)
        writer.set(.timerLimitSide, settings.timerLimits.side)
        writer.set(.timerLimitPumping, settings.timerLimits.pumping)
        writer.set(.timerLimitSleep, settings.timerLimits.sleep)
        writer.set(.bottleContentsDefault, settings.bottleContentsDefault?.rawValue)
        writer.set(.diaperContentsDefault, settings.diaperContentsDefault?.rawValue)
        writer.set(.overnightStart, settings.overnight.start.minutesFromMidnight)
        writer.set(.overnightEnd, settings.overnight.end.minutesFromMidnight)
        if let ownerID { writer.set(.ownerID, ownerID.rawValue) }
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        // Families from before the Overnight existed have neither field, and keep the default.
        let overnight = switch (try reader.optionalInt(.overnightStart), try reader.optionalInt(.overnightEnd)) {
        case (let start?, let end?): OvernightWindow(start: ClockTime(minutesFromMidnight: start), end: ClockTime(minutesFromMidnight: end))
        default: OvernightWindow.default
        }
        self.init(
            id: FamilyID(rawValue: recordID),
            name: try reader.string(.name),
            settings: FamilySettings(
                timerLimits: TimerLimits(
                    side: try reader.optionalDuration(.timerLimitSide),
                    pumping: try reader.optionalDuration(.timerLimitPumping),
                    sleep: try reader.optionalDuration(.timerLimitSleep)
                ),
                bottleContentsDefault: try reader.optionalEnum(.bottleContentsDefault),
                diaperContentsDefault: try reader.optionalEnum(.diaperContentsDefault),
                overnight: overnight
            ),
            createdAt: try reader.date(.createdAt),
            ownerID: try reader.optionalString(.ownerID).map(MemberID.init(rawValue:))
        )
    }
}

extension Member: FieldMapConvertible {
    public static let recordType = RecordType.member

    public var recordID: String { id.rawValue }

    public var fields: FieldMap {
        var writer = FieldWriter()
        writer.set(.displayName, displayName)
        writer.set(.role, role.rawValue)
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        self.init(
            id: MemberID(rawValue: recordID),
            familyID: familyID,
            displayName: try reader.string(.displayName),
            // Members who joined before roles existed are Parents.
            role: try reader.optionalEnum(.role) ?? .parent
        )
    }
}

extension PendingRole: FieldMapConvertible {
    public static let recordType = RecordType.pendingRole

    public var recordID: String { id }

    public var fields: FieldMap {
        var writer = FieldWriter()
        writer.set(.role, role.rawValue)
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        self.init(id: recordID, familyID: familyID, role: try reader.enum(.role))
    }
}

extension Baby: FieldMapConvertible {
    public static let recordType = RecordType.baby

    public var recordID: String { id.rawValue }

    public var fields: FieldMap {
        var writer = FieldWriter()
        writer.set(.name, name)
        writer.set(.birthDate, birthDate)
        writer.set(.sex, sex.rawValue)
        writer.set(.dueDate, dueDate)
        writer.set(.encryptedAvatar, avatar?.fieldData)
        // Stored in its own additive field so older builds still read `encryptedAvatar`'s 0x01 emoji tag.
        writer.set(.encryptedEmojiColor, avatar?.emojiColor?.rawValue)
        // Its own field rather than the time in `birthDate`, so Babies without one keep reading as whole calendar days (ADR 0006).
        writer.set(.encryptedBirthTime, birthTime?.minutesFromMidnight)
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        let rawAvatar = try reader.optionalData(.encryptedAvatar).map(BabyAvatar.init(fieldData:))
        let emojiColor = try reader.optionalString(.encryptedEmojiColor).flatMap(AvatarColor.init(rawValue:))
        let avatar: BabyAvatar? = switch rawAvatar {
        case .emoji(let emoji, _): .emoji(emoji, color: emojiColor)
        case .photo(let jpeg): .photo(jpeg)
        case nil: nil
        }
        self.init(
            id: BabyID(rawValue: recordID),
            familyID: familyID,
            name: try reader.string(.name),
            birthDate: try reader.date(.birthDate),
            sex: try reader.enum(.sex),
            dueDate: try reader.optionalDate(.dueDate),
            avatar: avatar,
            birthTime: try reader.optionalInt(.encryptedBirthTime).map(ClockTime.init(minutesFromMidnight:))
        )
    }
}

/// One tagged field rather than one field per kind, so switching between photo, emoji, and initials
/// merges as a whole: two Members' edits can't leave a Baby with both (ADR 0003).
extension BabyAvatar {
    private static let emojiTag: UInt8 = 0x01
    private static let photoTag: UInt8 = 0x02

    var emojiColor: AvatarColor? {
        if case .emoji(_, let color) = self { return color }
        return nil
    }

    var fieldData: Data {
        switch self {
        case .emoji(let emoji, _): Data([Self.emojiTag]) + Data(emoji.utf8)
        case .photo(let jpeg): Data([Self.photoTag]) + jpeg
        }
    }

    init(fieldData data: Data) throws {
        let payload = data.dropFirst()
        switch data.first {
        case Self.emojiTag:
            guard let emoji = String(data: payload, encoding: .utf8), !emoji.isEmpty else { throw FieldMapError.invalid(.encryptedAvatar) }
            self = .emoji(emoji)
        case Self.photoTag where !payload.isEmpty:
            self = .photo(Data(payload))
        default:
            throw FieldMapError.invalid(.encryptedAvatar)
        }
    }
}

extension CustomCategory: FieldMapConvertible {
    public static let recordType = RecordType.customCategory

    public var recordID: String { id.rawValue }

    public var fields: FieldMap {
        var writer = FieldWriter()
        writer.set(.name, name)
        writer.set(.mode, mode.rawValue)
        writer.set(.unit, unit)
        writer.set(.tracksNumber, tracksNumber)
        writer.set(.timerLimit, timerLimit)
        writer.set(.iconSymbol, iconSymbol)
        writer.set(.colorName, colorName)
        writer.set(.deletedAt, deletedAt)
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        self.init(
            id: CustomCategoryID(rawValue: recordID),
            familyID: familyID,
            name: try reader.string(.name),
            mode: try reader.enum(.mode),
            unit: try reader.optionalString(.unit),
            tracksNumber: try reader.bool(.tracksNumber),
            timerLimit: try reader.optionalDuration(.timerLimit),
            iconSymbol: try reader.optionalString(.iconSymbol),
            colorName: try reader.optionalString(.colorName),
            deletedAt: try reader.optionalDate(.deletedAt)
        )
    }
}

extension Medication: FieldMapConvertible {
    public static let recordType = RecordType.medication

    public var recordID: String { id.rawValue }

    public var fields: FieldMap {
        var writer = FieldWriter()
        writer.set(.name, name)
        writer.set(.unit, unit.rawValue)
        writer.set(.symbol, symbol)
        writer.set(.archivedAt, archivedAt)
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        self.init(
            id: MedicationID(rawValue: recordID),
            familyID: familyID,
            name: try reader.string(.name),
            unit: try reader.enum(.unit),
            symbol: try reader.optionalString(.symbol),
            archivedAt: try reader.optionalDate(.archivedAt)
        )
    }
}

extension DefaultDose: FieldMapConvertible {
    public static let recordType = RecordType.defaultDose

    public var recordID: String { Self.recordID(of: medicationID, for: babyID) }

    public var fields: FieldMap {
        var writer = FieldWriter()
        writer.set(.medicationID, medicationID.rawValue)
        writer.set(.babyID, babyID.rawValue)
        writer.set(.amount, amount)
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        self.init(
            medicationID: MedicationID(rawValue: try reader.string(.medicationID)),
            babyID: BabyID(rawValue: try reader.string(.babyID)),
            amount: try reader.double(.amount)
        )
    }
}

// Older builds decode the whole Goals list at once. They skip a schedule with no steps and
// ignore the extra key, so syncing a custom Goal leaves the rest of their list readable.
private struct StoredGoalSchedule: Codable {
    private enum Key: String, CodingKey { case schedule, ageStepped }
    private struct LegacySteps: Encodable {
        let steps: [GoalAgeStep] = []
        let endsAfterLastStep = true
    }

    let schedule: GoalSchedule

    init(_ schedule: GoalSchedule) {
        self.schedule = schedule
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Key.self)
        schedule = try fields.decodeIfPresent(GoalSchedule.self, forKey: .schedule) ?? GoalSchedule(from: decoder)
    }

    func encode(to encoder: Encoder) throws {
        guard case .custom = schedule else { return try schedule.encode(to: encoder) }
        var fields = encoder.container(keyedBy: Key.self)
        try fields.encode(LegacySteps(), forKey: .ageStepped)
        try fields.encode(schedule, forKey: .schedule)
    }
}

/// The schedule is one JSON field, so a schedule edit merges as a whole and two phones can't interleave revisions (ADR 0006).
extension Goal: FieldMapConvertible {
    public static let recordType = RecordType.goal

    public var recordID: String { id.rawValue }

    private enum SubjectKind: String {
        case feed, breastfeed, bottle, pumping, diaper, sleep, custom
    }

    public var fields: FieldMap {
        let (kind, filter, categoryID): (SubjectKind, String?, String?) = switch subject {
        case .feed: (.feed, nil, nil)
        case .breastfeed: (.breastfeed, nil, nil)
        case .bottle(let filter): (.bottle, filter.rawValue, nil)
        case .pumping: (.pumping, nil, nil)
        case .diaper(let filter): (.diaper, filter.rawValue, nil)
        case .sleep: (.sleep, nil, nil)
        case .custom(let id): (.custom, nil, id.rawValue)
        }
        var writer = FieldWriter()
        writer.set(.babyID, babyID.rawValue)
        writer.set(.name, name)
        writer.set(.subjectKind, kind.rawValue)
        writer.set(.filter, filter)
        writer.set(.customCategoryID, categoryID)
        writer.set(.metric, metric.rawValue)
        writer.set(.schedule, encoding: StoredGoalSchedule(schedule))
        writer.set(.presetGroupID, preset?.groupID)
        writer.set(.presetKind, preset?.kind.rawValue)
        writer.set(.createdAt, createdAt)
        writer.set(.archivedAt, archivedAt)
        return writer.fields
    }

    public init(recordID: String, familyID: FamilyID, fields: FieldMap) throws {
        let reader = FieldReader(fields: fields)
        let subject: GoalSubject = switch try reader.enum(.subjectKind, SubjectKind.self) {
        case .feed: .feed
        case .breastfeed: .breastfeed
        case .bottle: .bottle(try reader.optionalEnum(.filter) ?? .any)
        case .pumping: .pumping
        case .diaper: .diaper(try reader.optionalEnum(.filter) ?? .any)
        case .sleep: .sleep
        case .custom: .custom(CustomCategoryID(rawValue: try reader.string(.customCategoryID)))
        }
        let preset: GoalPresetTag? = switch (try reader.optionalString(.presetGroupID), try reader.optionalEnum(.presetKind, GoalPresetKind.self)) {
        case (nil, nil): nil
        case (let groupID?, let kind?): GoalPresetTag(groupID: groupID, kind: kind)
        default: throw FieldMapError.invalid(.presetKind)
        }
        self.init(
            id: GoalID(rawValue: recordID),
            familyID: familyID,
            babyID: BabyID(rawValue: try reader.string(.babyID)),
            name: try reader.optionalString(.name),
            subject: subject,
            metric: try reader.enum(.metric),
            schedule: try reader.decoding(.schedule, StoredGoalSchedule.self).schedule,
            preset: preset,
            createdAt: try reader.date(.createdAt),
            archivedAt: try reader.optionalDate(.archivedAt)
        )
    }
}
