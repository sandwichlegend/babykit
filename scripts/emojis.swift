#!/usr/bin/env swift
// Writes the emoji catalog the Baby emoji picker shows and searches, from this Mac's Apple emoji data.
//
// Run with `swift scripts/emojis.swift` on a Mac whose macOS is at least as new as the app's iOS
// deployment target. Writes App/iOS/Babies/Emojis.tsv, one emoji per line:
// `category<TAB>emoji<TAB>name<TAB>skinTone`, in the order of Apple's emoji keyboard.
//
// skinTone is 1 only when putting one Fitzpatrick modifier after the first modifier base gives exactly
// the variants Apple offers, which is the rule the app uses. Couples and families, which take a tone
// per person, stay 0. Apple's SkinToneEmoji set leaves out gendered and ZWJ people such as
// 🧑‍🍼, so each emoji's own variants decide instead.

import Foundation
import ObjectiveC

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let output = root.appendingPathComponent("App/iOS/Babies/Emojis.tsv")
let names = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/CoreEmoji.framework/Versions/A/Resources/en.lproj")

guard dlopen("/System/Library/PrivateFrameworks/EmojiFoundation.framework/EmojiFoundation", RTLD_NOW) != nil,
    let categoryClass = objc_getClass("EMFEmojiCategory") as? NSObject.Type,
    let tokenClass = objc_getClass("EMFEmojiToken") as? NSObject.Type
else {
    fatalError("EmojiFoundation is missing. Run this on macOS.")
}

func call(_ target: NSObject, _ selector: String) -> AnyObject? {
    target.perform(NSSelectorFromString(selector))?.takeUnretainedValue()
}

func emoji(in selector: String) -> AnyObject? {
    categoryClass.perform(NSSelectorFromString(selector))?.takeUnretainedValue()
}

func strings(_ file: String) -> [String: String] {
    let data = try! Data(contentsOf: names.appendingPathComponent(file))
    return try! PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
}

let categories: [(id: String, selector: String)] = [
    ("smileys", "PeopleEmoji"),
    ("nature", "NatureEmoji"),
    ("food", "FoodAndDrinkEmoji"),
    ("activity", "ActivityEmoji"),
    ("travel", "TravelAndPlacesEmoji"),
    ("objects", "ObjectsEmoji"),
    ("symbols", "SymbolsEmoji"),
    ("flags", "computeEmojiFlagsSortedByLanguage"),
]
let appleNames = strings("AppleName.strings")
let voiceOverNames = strings("Voiceover.strings")
let variationSelector: Unicode.Scalar = "\u{FE0F}"
let tones = ["\u{1F3FB}", "\u{1F3FC}", "\u{1F3FD}", "\u{1F3FE}", "\u{1F3FF}"].map { Unicode.Scalar($0)! }

func withoutVariationSelector(_ emoji: String) -> String {
    String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0 != variationSelector }))
}

func name(of emoji: String) -> String? {
    let bare = withoutVariationSelector(emoji)
    let voiceOverKey = { (text: String) in "UnicodeHex." + text.utf16.map { String(format: "%04x", $0) }.joined() }
    let found = appleNames[emoji] ?? appleNames[bare] ?? voiceOverNames[voiceOverKey(emoji)] ?? voiceOverNames[voiceOverKey(bare)]
    let indicators = emoji.unicodeScalars.filter { (0x1F1E6...0x1F1FF).contains($0.value) }
    guard indicators.count == 2, emoji.unicodeScalars.count == 2 else { return found }
    let region = String(indicators.map { Character(Unicode.Scalar($0.value - 0x1F1E6 + 65)!) })
    guard let country = Locale(identifier: "en").localizedString(forRegionCode: region) else { return found }
    guard let found else { return "flag: \(country)" }
    return found.localizedCaseInsensitiveContains(country) ? found : "\(found) \(country)"
}

/// The app's rule: the modifier goes right after the first modifier base, replacing its variation selector.
func toned(_ emoji: String, _ tone: Unicode.Scalar) -> String {
    var scalars = Array(emoji.unicodeScalars)
    guard let base = scalars.firstIndex(where: \.properties.isEmojiModifierBase) else { return emoji }
    if base + 1 < scalars.count, scalars[base + 1] == variationSelector { scalars.remove(at: base + 1) }
    scalars.insert(tone, at: base + 1)
    return String(String.UnicodeScalarView(scalars))
}

func supportsSkinTone(_ emoji: String) -> Bool {
    let token = tokenClass.perform(NSSelectorFromString("emojiTokenWithString:localeData:"), with: emoji, with: nil)?
        .takeUnretainedValue() as? NSObject
    guard let token, let variants = call(token, "skinToneVariants") as? [NSObject] else { return false }
    let apple = variants.compactMap { call($0, "string") as? String }.filter { $0 != emoji }
    return apple.map(withoutVariationSelector) == tones.map { withoutVariationSelector(toned(emoji, $0)) }
}

var seen = Set<String>()
var lines: [String] = []
var unnamed: [String] = []
var counts: [String: Int] = [:]
for category in categories {
    for emoji in emoji(in: category.selector) as! [String] where seen.insert(emoji).inserted {
        guard let found = name(of: emoji) else {
            unnamed.append(emoji)
            continue
        }
        let clean = found.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(of: "\t", with: " ")
        lines.append([category.id, emoji, clean, supportsSkinTone(emoji) ? "1" : "0"].joined(separator: "\t"))
        counts[category.id, default: 0] += 1
    }
}

try! (lines.joined(separator: "\n") + "\n").write(to: output, atomically: true, encoding: .utf8)
print("Wrote \(lines.count) emoji to \(output.path)")
for category in categories { print("  \(category.id): \(counts[category.id, default: 0])") }
print("  with skin tones: \(lines.filter { $0.hasSuffix("\t1") }.count)")
if !unnamed.isEmpty { print("Left out, with no English name: \(unnamed.joined(separator: " "))") }
