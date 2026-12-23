import BabylogCore
import SwiftUI

struct EmojiPickerSheet: View {
    let initialEmoji: String?
    let initialColor: AvatarColor?
    let babyName: String
    let defaultColor: AvatarColor
    let onSave: (String, AvatarColor?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedEmoji: String?
    @State private var selectedColor: AvatarColor
    @State private var query = ""
    @State private var selectedCategory = EmojiCategory.suggested

    init(
        initialEmoji: String?,
        initialColor: AvatarColor?,
        babyName: String,
        defaultColor: AvatarColor,
        onSave: @escaping (String, AvatarColor?) -> Void
    ) {
        self.initialEmoji = initialEmoji
        self.initialColor = initialColor
        self.babyName = babyName
        self.defaultColor = defaultColor
        self.onSave = onSave
        _selectedEmoji = State(initialValue: initialEmoji)
        _selectedColor = State(initialValue: initialColor ?? defaultColor)
    }

    private var results: [EmojiEntry] {
        EmojiCatalog.search(query)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    if query.isEmpty {
                        previewCard
                        jumpBar(proxy)
                        Divider()
                    }
                    ScrollView {
                        if query.isEmpty {
                            LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                                ForEach(EmojiCategory.allCases) { category in
                                    Section {
                                        grid(EmojiCatalog.entries(in: category))
                                    } header: {
                                        header(category.title)
                                    }
                                }
                            }
                            .padding(.horizontal)
                        } else {
                            grid(results)
                                .padding(.horizontal)
                                .padding(.top, 8)
                        }
                    }
                    .overlay {
                        if !query.isEmpty, results.isEmpty {
                            ContentUnavailableView.search(text: query)
                        }
                    }
                }
            }
            .outfitGround(.settings)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search emoji"))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .navigationTitle("Choose Emoji")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .disabled(selectedEmoji == nil)
                }
            }
        }
    }

    private func save() {
        guard let selectedEmoji else { return }
        // A Baby who never picked a color keeps following their ID's color until someone picks one.
        onSave(selectedEmoji, selectedColor == defaultColor && initialColor == nil ? nil : selectedColor)
        dismiss()
    }

    private var previewCard: some View {
        let tint = BabyAvatarView.tint(for: selectedColor)
        return VStack(spacing: 16) {
            ZStack {
                Circle().fill(tint.background)
                if let selectedEmoji {
                    Text(selectedEmoji)
                        .font(.system(size: 48))
                } else {
                    Text(Baby.initials(of: babyName))
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint.foreground)
                }
            }
            .frame(width: 88, height: 88)
            .accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 16), count: 5), spacing: 12) {
                ForEach(AvatarColor.allCases, id: \.self, content: swatch)
            }
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
    }

    private func swatch(_ color: AvatarColor) -> some View {
        let isSelected = color == selectedColor
        return Button {
            selectedColor = color
        } label: {
            Circle()
                .fill(BabyAvatarView.tint(for: color).background)
                .overlay { Circle().strokeBorder(.separator, lineWidth: 0.5) }
                .padding(4)
                .overlay {
                    if isSelected { Circle().strokeBorder(Color.accentColor, lineWidth: 2.5) }
                }
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(color.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("emoji.color.\(color.rawValue)")
    }

    private func jumpBar(_ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 0) {
            ForEach(EmojiCategory.allCases) { category in
                Button {
                    selectedCategory = category
                    withAnimation { proxy.scrollTo(category, anchor: .top) }
                } label: {
                    Image(systemName: category.symbol)
                        .font(.system(size: 17))
                        .foregroundStyle(category == selectedCategory ? Color.accentColor : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(category.title))
                .accessibilityAddTraits(category == selectedCategory ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
    }

    private func header(_ title: LocalizedStringResource) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .outfitGround(nil)
    }

    private func grid(_ entries: [EmojiEntry]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 6)], spacing: 6) {
            ForEach(entries, id: \.emoji, content: cell)
        }
        .padding(.bottom, 8)
    }

    private func cell(_ entry: EmojiEntry) -> some View {
        let isSelected = selectedEmoji.map(entry.variants.contains) ?? false
        return Button {
            selectedEmoji = entry.emoji
        } label: {
            Text(isSelected ? selectedEmoji ?? entry.emoji : entry.emoji)
                .font(.system(size: 32))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.18))
                    }
                }
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if entry.supportsSkinTone {
                ForEach(entry.variants, id: \.self) { variant in
                    Button(variant) { selectedEmoji = variant }
                }
            }
        }
        .accessibilityLabel(entry.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("emoji.\(entry.emoji)")
    }
}

extension AvatarColor {
    var title: LocalizedStringResource {
        switch self {
        case .coral: "Coral"
        case .peach: "Peach"
        case .amber: "Amber"
        case .sage: "Sage"
        case .mint: "Mint"
        case .sky: "Sky"
        case .indigo: "Indigo"
        case .lavender: "Lavender"
        case .rose: "Rose"
        case .neutral: "Neutral"
        }
    }
}

enum EmojiCategory: String, CaseIterable, Identifiable {
    case suggested
    case smileys
    case nature
    case food
    case activity
    case travel
    case objects
    case symbols
    case flags

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .suggested: "Suggested"
        case .smileys: "Smileys & People"
        case .nature: "Animals & Nature"
        case .food: "Food & Drink"
        case .activity: "Activity"
        case .travel: "Travel & Places"
        case .objects: "Objects"
        case .symbols: "Symbols"
        case .flags: "Flags"
        }
    }

    var symbol: String {
        switch self {
        case .suggested: "sparkles"
        case .smileys: "face.smiling"
        case .nature: "pawprint"
        case .food: "fork.knife"
        case .activity: "figure.run"
        case .travel: "airplane"
        case .objects: "lightbulb"
        case .symbols: "heart"
        case .flags: "flag"
        }
    }
}

struct EmojiEntry: Hashable {
    let emoji: String
    let name: String
    let supportsSkinTone: Bool

    /// The emoji itself, then its five skin tones when it takes them.
    var variants: [String] {
        guard supportsSkinTone else { return [emoji] }
        return [emoji] + EmojiEntry.tones.map(toned)
    }

    private static let tones: [Unicode.Scalar] = ["\u{1F3FB}", "\u{1F3FC}", "\u{1F3FD}", "\u{1F3FE}", "\u{1F3FF}"]

    /// The tone goes right after the first modifier base, replacing its variation selector.
    /// `scripts/emojis.swift` marks an emoji as taking skin tones only when this gives Apple's own variants.
    private func toned(_ tone: Unicode.Scalar) -> String {
        var scalars = Array(emoji.unicodeScalars)
        guard let base = scalars.firstIndex(where: \.properties.isEmojiModifierBase) else { return emoji }
        if base + 1 < scalars.count, scalars[base + 1] == "\u{FE0F}" { scalars.remove(at: base + 1) }
        scalars.insert(tone, at: base + 1)
        return String(String.UnicodeScalarView(scalars))
    }
}

enum EmojiCatalog {
    static let suggestions = [
        "👶", "🍼", "🧸", "🐣", "🐥", "🐰", "🐻", "🐼",
        "🐨", "🦊", "🦁", "🐯", "🐸", "🐵", "🐶", "🐱",
        "🦉", "🐧", "🐳", "🐬", "🦋", "🐞", "🌸", "🌻",
        "🌈", "⭐️", "🌙", "☀️", "🍓", "🍉", "🚀", "🎈",
    ]

    /// Generated by `scripts/emojis.swift`; regenerate it rather than editing it by hand.
    private static let catalog: [(category: EmojiCategory, entry: EmojiEntry)] = {
        guard let url = Bundle.main.url(forResource: "Emojis", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard columns.count == 4, let category = EmojiCategory(rawValue: String(columns[0])) else { return nil }
            return (category, EmojiEntry(emoji: String(columns[1]), name: String(columns[2]), supportsSkinTone: columns[3] == "1"))
        }
    }()

    private static let all = catalog.map(\.entry)
    private static let searchable = all.map { (entry: $0, name: $0.name.lowercased(), bare: bare($0.emoji)) }

    private static let byCategory: [EmojiCategory: [EmojiEntry]] = {
        var sections = Dictionary(grouping: catalog, by: \.category).mapValues { $0.map(\.entry) }
        let byEmoji = Dictionary(all.map { (bare($0.emoji), $0) }, uniquingKeysWith: { first, _ in first })
        sections[.suggested] = suggestions.map { emoji in
            byEmoji[bare(emoji)] ?? EmojiEntry(emoji: emoji, name: emoji, supportsSkinTone: false)
        }
        return sections
    }()

    static func entries(in category: EmojiCategory) -> [EmojiEntry] {
        byCategory[category] ?? []
    }

    /// Entries whose name holds every word of the query, or the emoji itself when one is typed or pasted.
    static func search(_ query: String) -> [EmojiEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let words = trimmed.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return [] }
        let typed = bare(trimmed)
        return searchable.filter { item in item.bare == typed || words.allSatisfy(item.name.contains) }.map(\.entry)
    }

    /// Apple's lists and a typed emoji don't always agree on the invisible variation selector or skin tone.
    private static func bare(_ emoji: String) -> String {
        String(String.UnicodeScalarView(emoji.unicodeScalars.filter {
            $0 != "\u{FE0F}" && !(0x1F3FB...0x1F3FF).contains($0.value)
        }))
    }
}
