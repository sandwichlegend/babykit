import Foundation

public struct Family: Hashable, Sendable, Identifiable {
    public let id: FamilyID
    public var name: String
    public var settings: FamilySettings
    public let createdAt: Date
    /// `nil` for a Family made before roles existed, until a device learns who holds it in iCloud.
    public var ownerID: MemberID?

    public init(
        id: FamilyID = FamilyID(),
        name: String,
        settings: FamilySettings = FamilySettings(),
        createdAt: Date,
        ownerID: MemberID? = nil
    ) {
        self.id = id
        self.name = name
        self.settings = settings
        self.createdAt = createdAt
        self.ownerID = ownerID
    }
}

public struct FamilySettings: Hashable, Sendable {
    public var timerLimits: TimerLimits
    public var bottleContentsDefault: BottleContents?
    public var diaperContentsDefault: DiaperContents?
    public var overnight: OvernightWindow

    public init(
        timerLimits: TimerLimits = TimerLimits(),
        bottleContentsDefault: BottleContents? = nil,
        diaperContentsDefault: DiaperContents? = nil,
        overnight: OvernightWindow = .default
    ) {
        self.timerLimits = timerLimits
        self.bottleContentsDefault = bottleContentsDefault
        self.diaperContentsDefault = diaperContentsDefault
        self.overnight = overnight
    }
}

public enum TimerKind: Hashable, Sendable, Codable {
    case side
    case pumping
    case sleep
    case custom(CustomCategoryID)
}

/// The Family's Timer limits for the built-in kinds. `nil` means no limit.
/// A Custom category carries its own limit in `CustomCategory.timerLimit`.
public struct TimerLimits: Hashable, Sendable {
    public var side: Duration?
    public var pumping: Duration?
    public var sleep: Duration?

    public init(
        side: Duration? = .seconds(45 * 60),
        pumping: Duration? = .seconds(40 * 60),
        sleep: Duration? = .seconds(4 * 60 * 60)
    ) {
        self.side = side
        self.pumping = pumping
        self.sleep = sleep
    }
}

public enum MemberRole: String, Hashable, Codable, Sendable, CaseIterable {
    case parent
    case caregiver
}

public struct Member: Hashable, Sendable, Identifiable {
    public let id: MemberID
    public let familyID: FamilyID
    public var displayName: String
    public var role: MemberRole

    public init(id: MemberID, familyID: FamilyID, displayName: String, role: MemberRole = .parent) {
        self.id = id
        self.familyID = familyID
        self.displayName = displayName
        self.role = role
    }
}

/// The role a Parent picked for someone they invited, kept until that person joins.
/// `id` is the key their iCloud participant is known by.
public struct PendingRole: Hashable, Sendable, Identifiable {
    public let id: String
    public let familyID: FamilyID
    public var role: MemberRole

    public init(id: String, familyID: FamilyID, role: MemberRole) {
        self.id = id
        self.familyID = familyID
        self.role = role
    }
}

public enum Sex: String, Hashable, Sendable, CaseIterable {
    case female
    case male
}

/// A Baby's photo or emoji. A Baby with neither shows their initials.
public enum BabyAvatar: Hashable, Sendable {
    /// A square JPEG.
    case photo(Data)
    /// `color` is `nil` until a Member picks one, so the Baby keeps the color their ID gives them.
    case emoji(String, color: AvatarColor? = nil)
}

/// The background behind a Baby's emoji or initials.
public enum AvatarColor: String, Hashable, Sendable, CaseIterable, Codable {
    case coral
    case peach
    case amber
    case sage
    case mint
    case sky
    case indigo
    case lavender
    case rose
    case neutral

    /// The colors a Baby gets from their ID. Its order and count fix every existing Baby's color.
    public static let defaultPalette: [AvatarColor] = [.coral, .peach, .amber, .sage, .mint, .sky, .indigo, .lavender, .rose]

    public static func defaultColor(for id: BabyID) -> AvatarColor {
        defaultPalette[id.avatarColorIndex(paletteCount: defaultPalette.count)]
    }
}

public struct Baby: Hashable, Sendable, Identifiable {
    public let id: BabyID
    public let familyID: FamilyID
    public var name: String
    public var birthDate: Date
    /// The time of day on `birthDate` the Baby was born. `nil` when no Member has set it.
    public var birthTime: ClockTime?
    public var sex: Sex
    public var dueDate: Date?
    public var avatar: BabyAvatar?

    public init(
        id: BabyID = BabyID(),
        familyID: FamilyID,
        name: String,
        birthDate: Date,
        sex: Sex,
        dueDate: Date? = nil,
        avatar: BabyAvatar? = nil,
        birthTime: ClockTime? = nil
    ) {
        self.id = id
        self.familyID = familyID
        self.name = name
        self.birthDate = birthDate
        self.birthTime = birthTime
        self.sex = sex
        self.dueDate = dueDate
        self.avatar = avatar
    }
}

extension Baby {
    /// The first letter of the first and last words of the name, or `?` for a blank name.
    public static func initials(of name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        guard let first = words.first?.first else { return "?" }
        guard words.count > 1, let last = words.last?.first else { return first.uppercased() }
        return first.uppercased() + last.uppercased()
    }
}

extension BabyID {
    /// Picks the Baby's avatar color from a palette. FNV-1a over the ID rather than `hashValue`,
    /// which Swift seeds differently on every launch, so a Baby keeps their color.
    public func avatarColorIndex(paletteCount: Int) -> Int {
        precondition(paletteCount > 0)
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in rawValue.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return Int(hash % UInt64(paletteCount))
    }
}

public enum CustomCategoryMode: String, Hashable, Sendable, CaseIterable {
    case moment
    case timed
}

public struct CustomCategory: Hashable, Sendable, Identifiable {
    public let id: CustomCategoryID
    public let familyID: FamilyID
    public var name: String
    public var mode: CustomCategoryMode
    public var unit: String?
    public var tracksNumber: Bool
    public var timerLimit: Duration?
    public var iconSymbol: String?
    public var colorName: String?
    public var deletedAt: Date?

    public init(
        id: CustomCategoryID = CustomCategoryID(),
        familyID: FamilyID,
        name: String,
        mode: CustomCategoryMode,
        unit: String? = nil,
        tracksNumber: Bool = false,
        timerLimit: Duration? = nil,
        iconSymbol: String? = nil,
        colorName: String? = nil,
        deletedAt: Date? = nil
    ) {
        self.id = id
        self.familyID = familyID
        self.name = name
        self.mode = mode
        self.unit = unit
        self.tracksNumber = tracksNumber
        self.timerLimit = timerLimit
        self.iconSymbol = iconSymbol
        self.colorName = colorName
        self.deletedAt = deletedAt
    }
}
