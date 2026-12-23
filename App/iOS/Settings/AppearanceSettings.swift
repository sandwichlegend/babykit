import BabylogCore
import SwiftUI

struct AppearanceSettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.outfitLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @AppStorage(DesignLighting.storageKey) private var lighting = DesignLighting.system
    @AppStorage(OutfitCloset.storageKey) private var closet = OutfitCloset()
    @AppStorage(SplitDetailSwitcherStyle.storageKey) private var splitSwitcher = SplitDetailSwitcherStyle.segmented

    var body: some View {
        Form {
            OutfitRows {
                appearanceSections
            }
        }
        .outfitList(.settings)
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var appearanceSections: some View {
        homeScreenSection
        themeSection
        if closet.preferences.style == .outfits {
            outfitSections
        }
        if AppConfig.isDevChannel {
            devSection
        }
        lightAndColorSection
    }

    private var themeSection: some View {
        Section("Theme") {
            Picker("Theme", selection: $closet.preferences.style) {
                ForEach(AppearanceStyle.allCases) { style in
                    Text(verbatim: style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("appearance.style")
        }
    }

    @ViewBuilder private var outfitSections: some View {
        let baby = model.currentBaby?.id
        let worn = closet[baby]

        Section {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible())], spacing: 9) {
                ForEach(Outfit.allCases) { outfit in
                    GarmentChoice(outfit: outfit, isOn: worn.outfit == outfit) {
                        closet[baby].outfit = outfit
                    }
                }
            }
            .padding(4)
            .listRowInsets(EdgeInsets())
            .coversPrint()
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("appearance.outfits")
        } header: {
            Text(verbatim: model.currentBaby.map { "\($0.name)’s outfit" } ?? "Outfit")
        }

        Section {
            // Checkmark rows rather than segments: the names are too long to share a row without truncating.
            Picker("Print", selection: $closet[baby].placement) {
                ForEach(OutfitPlacement.allCases) { placement in
                    Text(verbatim: placement.title).tag(placement)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()

            Toggle("Animate outfits", isOn: reduceMotion ? .constant(false) : $closet.preferences.animateOutfits)
                .disabled(reduceMotion)
                .accessibilityIdentifier("appearance.animateOutfits")
        } header: {
            Text("Print")
        } footer: {
            if reduceMotion {
                Text("Reduce Motion keeps outfit prints still.")
            }
        }

        Section {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible())], spacing: 9) {
                ForEach(OutfitMaterial.allCases) { option in
                    AppearanceChoiceButton(
                        title: Text(verbatim: option.title),
                        isOn: material.wrappedValue == option,
                        pick: { material.wrappedValue = option }
                    ) {
                        MaterialChoicePreview(material: option)
                    }
                }
            }
            .padding(.vertical, 4)
            .disabled(reduceTransparency)
        } header: {
            Text("Lists & Charts")
        } footer: {
            if reduceTransparency {
                Text("Reduce Transparency keeps lists and charts opaque.")
            } else {
                Text("System uses Frosted and switches to Opaque with Reduce Transparency.")
            }
        }
    }

    @ViewBuilder private func lightingIcon(_ option: DesignLighting) -> some View {
        switch option {
        case .system:
            Image(systemName: "circle.lefthalf.filled")
        case .day:
            Image(systemName: "sun.max.fill").foregroundStyle(.orange)
        case .night:
            Image(systemName: "moon.stars.fill").foregroundStyle(.indigo)
        }
    }

    private var lightAndColorSection: some View {
        Section {
            HStack(spacing: 6) {
                ForEach(DesignLighting.allCases, id: \.self) { option in
                    AppearanceChoiceButton(title: Text(verbatim: option.title), isOn: lighting == option, pick: {
                        lighting = option
                    }) {
                        lightingIcon(option)
                            .font(.system(size: 27, weight: .medium))
                            .frame(height: 36)
                    }
                    .accessibilityIdentifier("appearance.lighting.\(option.rawValue)")
                }
            }
            .padding(.vertical, 4)

            if closet.preferences.style == .outfits {
                Picker("Accent color", selection: $closet.preferences.tint) {
                    ForEach(OutfitTint.allCases) { tint in
                        Text(verbatim: tint.title).tag(tint)
                    }
                }
                .pickerStyle(.menu)
            }

            Toggle("Entry color glow", isOn: Binding(
                get: { look.showsEntryGlow },
                set: { closet.preferences.entryColorGlow = $0 }
            ))
            .accessibilityIdentifier("appearance.entryColorGlow")
        } header: {
            Text("Light & color")
        } footer: {
            Text("Adds a soft glow in the entry’s color when you add or edit it.")
        }
    }

    @ViewBuilder private var homeScreenSection: some View {
        @Bindable var model = model
        Section("Home Screen") {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: "Quick actions")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: 9) {
                    ForEach(QuickActionLayout.allCases) { layout in
                        QuickActionLayoutChoice(layout: layout, isOn: closet.preferences.quickActions == layout) {
                            closet.preferences.quickActions = layout
                        }
                    }
                }
                .padding(4)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Log layout")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("Log layout", selection: $model.logListStyle.animation(.easeInOut(duration: 0.18))) {
                    ForEach(LogListStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Chapters")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("Chapters", selection: $model.homeChapterAnchor.animation(.easeInOut(duration: 0.18))) {
                    Text("Off").tag(ChapterAnchor?.none)
                    ForEach(ChapterAnchor.allCases) { anchor in
                        Text(anchor.title).tag(Optional(anchor))
                    }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Icon style")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack(spacing: 9) {
                    ForEach(IconStyle.allCases) { style in
                        IconStyleChoice(style: style, isOn: model.iconStyle == style) {
                            model.iconStyle = style
                        }
                    }
                }
                .padding(4)
            }
        }
    }

    private var devSection: some View {
        Section {
            Picker(selection: $splitSwitcher) {
                ForEach(SplitDetailSwitcherStyle.allCases) { style in
                    Text(verbatim: style.title).tag(style)
                }
            } label: {
                Text(verbatim: "Split switcher")
            }
        } header: {
            Text(verbatim: "Split view (Dev)")
        } footer: {
            Text(verbatim: "How the detail pane switches between Data and Growth when Home sits beside it.")
        }
    }

    /// Shows Opaque while Reduce Transparency holds it there, keeping the saved choice for when it's turned off.
    private var material: Binding<OutfitMaterial> {
        Binding {
            reduceTransparency ? .opaque : closet.preferences.material
        } set: {
            closet.preferences.material = $0
        }
    }
}

private struct GarmentChoice: View {
    let outfit: Outfit
    let isOn: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 2) {
                GarmentImage(outfit: outfit, size: 68)
                Text(verbatim: outfit.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(verbatim: outfit.fabric.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .background { OutfitPanel(cornerRadius: 20, rimmed: true) }
            .overlay {
                if isOn {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.tint, lineWidth: 2)
                }
            }
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: outfit.title))
        .accessibilityValue(Text(verbatim: outfit.fabric.title))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// Tiles or Compact, each drawn as a small sketch of the grid it makes.
private struct QuickActionLayoutChoice: View {
    let layout: QuickActionLayout
    let isOn: Bool
    let pick: () -> Void

    var body: some View {
        AppearanceChoiceButton(title: Text(verbatim: layout.title), isOn: isOn, pick: pick) {
            QuickActionSample(layout: layout)
                .frame(height: 55)
        }
    }
}

private struct QuickActionSample: View {
    let layout: QuickActionLayout

    var body: some View {
        let kinds: [EntryKind] = [.breastfeed, .bottle, .diaper, .sleep]
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: layout == .tiles ? 2 : 4), spacing: 4) {
            ForEach(kinds, id: \.self) { kind in
                HStack(spacing: 5) {
                    KindIcon(asset: kind.style.iconAsset, symbol: kind.style.symbol, tint: kind.style.tint, size: 16)
                    if layout == .tiles {
                        Capsule()
                            .fill(.secondary.opacity(0.56))
                            .frame(width: 26, height: 3)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: layout == .tiles ? 24 : 30)
                .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: layout == .tiles ? 8 : 11, style: .continuous))
            }
        }
    }
}

struct IconStyleChoice: View {
    let style: IconStyle
    let isOn: Bool
    let pick: () -> Void

    var body: some View {
        let kinds: [EntryKind] = [.bottle, .diaper, .sleep]
        AppearanceChoiceButton(title: Text(style.title), isOn: isOn, pick: pick) {
            HStack(spacing: 12) {
                ForEach(kinds, id: \.self) { kind in
                    KindIcon(asset: kind.style.iconAsset, symbol: kind.style.symbol, tint: kind.style.tint, size: 24)
                }
            }
            .environment(\.iconStyle, style)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }
}

private struct AppearanceChoiceButton<Preview: View>: View {
    let title: Text
    let isOn: Bool
    let pick: () -> Void
    @ViewBuilder let preview: () -> Preview

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 7) {
                preview()
                title
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .overlay {
                if isOn {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(.tint, lineWidth: 2)
                }
            }
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

private struct MaterialChoicePreview: View {
    @Environment(\.outfitLook) private var look
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let material: OutfitMaterial

    private var previewLook: OutfitLook {
        var preview = look
        if case .outfit(let outfit, let placement, _, let tint) = look.surface {
            let effective = material == .system && reduceTransparency ? .opaque : material
            preview.surface = .outfit(outfit, placement: placement, material: effective, tint: tint)
        }
        return preview
    }

    var body: some View {
        ZStack {
            pattern
            HStack(spacing: 8) {
                miniChart
                miniList
            }
            .padding(7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                OutfitPanel(cornerRadius: 8, rimmed: true)
                    .environment(\.outfitLook, previewLook)
            }
            .padding(7)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 68)
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var pattern: some View {
        if let outfit = look.activeOutfit {
            LinearGradient(colors: [outfit.colors.sky, outfit.colors.sun], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay {
                    Image(decorative: "outfit-\(outfit.rawValue)-tile")
                        .resizable()
                        .scaledToFill()
                }
        }
    }

    @ViewBuilder private var miniChart: some View {
        let bars: [CGFloat] = [14, 24, 18, 30, 22]
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(bars.enumerated()), id: \.offset) { index, height in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(look.brand.opacity(index.isMultiple(of: 2) ? 0.65 : 0.95))
                    .frame(width: 5, height: height)
            }
        }
        .frame(height: 32, alignment: .bottom)
    }

    @ViewBuilder private var miniList: some View {
        let rows: [(Color, CGFloat)] = [
            (.pink, 0),
            (.teal, 14),
            (.orange, 7),
        ]
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 4) {
                    Circle()
                        .fill(row.0)
                        .frame(width: 5, height: 5)
                    Capsule()
                        .fill(Color.primary.opacity(0.5))
                        .frame(height: 3.5)
                        .padding(.trailing, row.1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
