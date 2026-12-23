import BabylogCore
import SwiftUI
import UIKit

/// What a child wears under the Outfits design: a printed bodysuit cut from its own fabric.
enum Outfit: String, CaseIterable, Identifiable, Codable {
    case duck, cloud, berry, tulip

    var id: Self { self }

    var title: String {
        switch self {
        case .duck: "Duck pond"
        case .cloud: "Raincloud"
        case .berry: "Berry patch"
        case .tulip: "Tulips"
        }
    }

    /// The cloth the outfit is cut from, shown under Full Print.
    var fabric: OutfitFabric {
        switch self {
        case .duck: .pointelle
        case .cloud, .tulip: .muslin
        case .berry: .quilt
        }
    }

    var colors: OutfitColors {
        switch self {
        case .duck:
            OutfitColors(
                sky: (0xC2E8D6, 0x184A41), ground: (0xE5F2E6, 0x182F34), sun: (0xFFF0C8, 0x584E37),
                base: (0xF7F8F1, 0x101D22), dye: (0x176651, 0x87E5C6), paper: (0xFFFFFF, 0x1D3537)
            )
        case .cloud:
            OutfitColors(
                sky: (0xAED4FF, 0x254C72), ground: (0xE2EDF9, 0x202D48), sun: (0xE6E2FF, 0x503F67),
                base: (0xF6F8FB, 0x101828), dye: (0x355F9F, 0xA9CAFF), paper: (0xFFFFFF, 0x1E2B40)
            )
        case .berry:
            OutfitColors(
                sky: (0xFFD0CC, 0x693545), ground: (0xFFEDE4, 0x3C2232), sun: (0xFFF0CC, 0x794936),
                base: (0xFCF7F4, 0x21151F), dye: (0xA13653, 0xFFA0B5), paper: (0xFFFDFA, 0x392832)
            )
        case .tulip:
            OutfitColors(
                sky: (0xDED2FA, 0x49376C), ground: (0xF2EAFA, 0x302843), sun: (0xFFE0E8, 0x653753),
                base: (0xF8F6FB, 0x1B1525), dye: (0x694593, 0xD6B7FA), paper: (0xFFFFFF, 0x30293E)
            )
        }
    }
}

/// How much of the outfit's print shows. The raw values are the ones earlier Dev builds saved.
enum OutfitPlacement: String, CaseIterable, Identifiable, Codable {
    case gradientColor = "gradient"
    case gradientPrint = "header"
    case fullPrint = "allOver"

    var id: Self { self }

    var title: String {
        switch self {
        case .gradientColor: "Gradient Color"
        case .gradientPrint: "Gradient Print"
        case .fullPrint: "Full Print"
        }
    }

    init(from decoder: any Decoder) throws {
        // Fabric, from earlier builds, was the full print on its weave. A value this build doesn't know falls back
        // rather than failing, since one bad value would drop every child's outfit with it.
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = raw == "fabric" ? .fullPrint : Self(rawValue: raw) ?? BabyOutfit().placement
    }
}

/// A cloth an outfit is cut from. Fleece and Sherpa are kept for a later outfit, though none wears them yet.
enum OutfitFabric: String, CaseIterable, Identifiable {
    case muslin, pointelle, quilt, fleece, sherpa

    var id: Self { self }

    var title: String {
        switch self {
        case .muslin: "Muslin"
        case .pointelle: "Pointelle"
        case .quilt: "Quilt"
        case .fleece: "Fleece"
        case .sherpa: "Sherpa"
        }
    }

    /// The repeat tile in the asset catalog.
    var texture: String { "outfit-\(rawValue)" }

    /// Fleece and Sherpa have the longer pile, so they show a little stronger.
    var isPlush: Bool { self == .fleece || self == .sherpa }
}

enum OutfitMaterial: String, CaseIterable, Identifiable, Codable {
    case system, opaque, frosted, clear

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "System"
        case .opaque: "Opaque"
        case .frosted: "Frosted"
        case .clear: "Clear"
        }
    }

    init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .system
    }
}

enum OutfitTint: String, CaseIterable, Identifiable, Codable {
    case ocean, matchOutfit

    var id: Self { self }

    var title: String {
        switch self {
        case .ocean: "Ocean"
        case .matchOutfit: "Match outfit"
        }
    }

    /// Ocean's brand color, the same whatever the child wears.
    static let oceanDye = Color(day: 0x006393, night: 0x89DAFA)
}

enum QuickActionLayout: String, CaseIterable, Identifiable, Codable {
    case tiles, compact

    var id: Self { self }

    var title: String {
        switch self {
        case .tiles: "Tiles"
        case .compact: "Compact"
        }
    }
}

/// A child's own choice, kept per Baby.
struct BabyOutfit: Equatable, Codable {
    var outfit = Outfit.duck
    var placement = OutfitPlacement.gradientPrint

    private enum CodingKeys: String, CodingKey {
        case outfit, placement
    }
}

extension BabyOutfit {
    init(from decoder: any Decoder) throws {
        // Earlier Dev builds also saved Glass and a picked fabric. Glass, which had no print, becomes Duck pond's plain
        // gradient; the fabric key is ignored, since each outfit now comes in its own. An outfit this build doesn't
        // know falls back rather than failing, since one bad value would drop every child's outfit with it.
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decode(String.self, forKey: .outfit)
        placement = try container.decode(OutfitPlacement.self, forKey: .placement)
        if raw == "glass" {
            outfit = .duck
            placement = .gradientColor
        } else {
            outfit = Outfit(rawValue: raw) ?? Self().outfit
        }
    }
}

enum AppearanceStyle: String, CaseIterable, Identifiable, Codable {
    case standard, outfits

    var id: Self { self }

    var title: String {
        switch self {
        case .outfits: "Outfits"
        case .standard: "Standard"
        }
    }

    init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .outfits
    }
}

/// How the app wears outfits on this iPhone, the same for every child.
struct OutfitPreferences: Equatable, Codable {
    var style = AppearanceStyle.outfits
    var animateOutfits = true
    var material = OutfitMaterial.system
    var tint = OutfitTint.matchOutfit
    var quickActions = QuickActionLayout.tiles
    var entryColorGlow: Bool?

    private enum CodingKeys: String, CodingKey {
        case style, animateOutfits, material, tint, quickActions, entryColorGlow
    }
}

extension OutfitPreferences {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self()
        style = try container.decodeIfPresent(AppearanceStyle.self, forKey: .style) ?? defaults.style
        animateOutfits = try container.decodeIfPresent(Bool.self, forKey: .animateOutfits) ?? defaults.animateOutfits
        material = try container.decodeIfPresent(OutfitMaterial.self, forKey: .material) ?? defaults.material
        tint = try container.decodeIfPresent(OutfitTint.self, forKey: .tint) ?? defaults.tint
        quickActions = try container.decodeIfPresent(QuickActionLayout.self, forKey: .quickActions) ?? defaults.quickActions
        entryColorGlow = try container.decodeIfPresent(Bool.self, forKey: .entryColorGlow)
    }
}

/// Every Outfits choice on this iPhone. It stays out of the store and iCloud: a co-parent dresses the app their own way.
struct OutfitCloset: Equatable {
    static let storageKey = "outfitCloset"

    var preferences = OutfitPreferences()
    private var defaultOutfit: BabyOutfit?
    private var worn: [String: BabyOutfit] = [:]

    init() {}

    // RawRepresentable's equality compares JSON strings, whose key order can change on each read.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.preferences == rhs.preferences && lhs.defaultOutfit == rhs.defaultOutfit && lhs.worn == rhs.worn
    }

    subscript(baby: BabyID?) -> BabyOutfit {
        get { baby.flatMap { worn[$0.rawValue] } ?? defaultOutfit ?? BabyOutfit() }
        set {
            if let baby {
                worn[baby.rawValue] = newValue
            } else {
                defaultOutfit = newValue
            }
        }
    }
}

extension OutfitCloset {
    static func shared(in defaults: UserDefaults = AppGroup.defaults) -> OutfitCloset {
        defaults.string(forKey: storageKey).flatMap(OutfitCloset.init(rawValue:)) ?? OutfitCloset()
    }

    func share(in defaults: UserDefaults = AppGroup.defaults) -> Bool {
        guard Self.shared(in: defaults) != self else { return false }
        defaults.set(rawValue, forKey: Self.storageKey)
        return true
    }
}

extension OutfitCloset: RawRepresentable {
    // A separate Codable shape, because a String-backed RawRepresentable picks up the standard library's Codable
    // through `rawValue`, which would encode by calling itself.
    private struct Stored: Codable {
        var preferences: OutfitPreferences
        var defaultOutfit: BabyOutfit?
        var worn: [String: BabyOutfit]
    }

    init?(rawValue: String) {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: Data(rawValue.utf8)) else { return nil }
        preferences = stored.preferences
        defaultOutfit = stored.defaultOutfit
        worn = stored.worn
    }

    var rawValue: String {
        let data = (try? JSONEncoder().encode(Stored(preferences: preferences, defaultOutfit: defaultOutfit, worn: worn))) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}

enum WidgetSurface: Equatable {
    case standard
    case outfit(Outfit, OutfitPlacement)

    init(_ closet: OutfitCloset, baby: BabyID) {
        switch closet.preferences.style {
        case .standard: self = .standard
        case .outfits:
            let worn = closet[baby]
            self = .outfit(worn.outfit, worn.placement)
        }
    }

    var nameColor: Color {
        if case .outfit(let outfit, _) = self { outfit.colors.dye } else { .secondary }
    }
}

/// An outfit's colors, each switching between its day and night value with the appearance.
struct OutfitColors {
    let sky: Color
    let ground: Color
    let sun: Color
    let base: Color
    let dye: Color
    let paper: Color

    typealias Pair = (day: UInt32, night: UInt32)

    init(sky: Pair, ground: Pair, sun: Pair, base: Pair, dye: Pair, paper: Pair) {
        self.sky = Color(day: sky.day, night: sky.night)
        self.ground = Color(day: ground.day, night: ground.night)
        self.sun = Color(day: sun.day, night: sun.night)
        self.base = Color(day: base.day, night: base.night)
        self.dye = Color(day: dye.day, night: dye.night)
        self.paper = Color(day: paper.day, night: paper.night)
    }
}

extension Color {
    init(day: UInt32, night: UInt32) {
        self.init(uiColor: UIColor { traits in UIColor(rgb: traits.userInterfaceStyle == .dark ? night : day) })
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
