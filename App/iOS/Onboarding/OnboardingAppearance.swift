import BabylogCore
import SwiftUI

struct OnboardingAppearance: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(DesignLighting.storageKey) private var lighting = DesignLighting.system
    @AppStorage(OutfitCloset.storageKey) private var closet = OutfitCloset()

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                options
            }
            .scrollBounceBehavior(.basedOnSize)
            OnboardingAction("Continue", perform: model.showTerms)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Pick your outfit")
        .navigationBarTitleDisplayMode(.large)
    }

    private var options: some View {
        VStack(spacing: 16) {
            HomeMiniature()
            looks
            if closet.preferences.style == .outfits {
                Picker("Print", selection: $closet[nil].placement) {
                    ForEach(OutfitPlacement.allCases) { placement in
                        Text(verbatim: placement.title).tag(placement)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Picker("Appearance", selection: $lighting) {
                ForEach(DesignLighting.allCases, id: \.self) { option in
                    Text(verbatim: option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            glyphs
            Text("You can change these later in Settings under Appearance.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
    }

    private var looks: some View {
        let style = closet.preferences.style
        let count = typeSize.isAccessibilitySize ? 2 : (typeSize >= .xxLarge ? 3 : 5)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: count)
        return LazyVGrid(columns: columns, spacing: 6) {
            LookChoice(title: AppearanceStyle.standard.title, isOn: style == .standard, pick: {
                closet.preferences.style = .standard
            }) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 38))
                    .foregroundStyle(OutfitLook(surface: .standard).brand)
            }
            ForEach(Outfit.allCases) { outfit in
                LookChoice(title: outfit.title, isOn: style == .outfits && closet[nil].outfit == outfit, pick: {
                    closet[nil].outfit = outfit
                    closet.preferences.style = .outfits
                }) {
                    GarmentImage(outfit: outfit, size: 52)
                }
            }
        }
    }

    private var glyphs: some View {
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        return VStack(alignment: .leading, spacing: 6) {
            Text("Glyphs")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            row {
                ForEach(IconStyle.allCases) { style in
                    IconStyleChoice(style: style, isOn: model.iconStyle == style) {
                        model.iconStyle = style
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LookChoice<Glyph: View>: View {
    let title: String
    let isOn: Bool
    let pick: () -> Void
    @ViewBuilder let glyph: () -> Glyph

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 4) {
                glyph()
                    .accessibilityHidden(true)
                    .frame(width: 52, height: 52)
                Text(verbatim: title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .overlay {
                if isOn {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.tint, lineWidth: 2)
                }
            }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

private struct HomeMiniature: View {
    private static let cornerRadius: CGFloat = 44
    private static let age = BabyAge.weeksAndDays(weeks: 13, days: 0).formatted
    private static let avatarColor = BabyAvatarView.colorIndex(of: BabyID(rawValue: "sample-baby-robin"))

    var body: some View {
        ScaledPreview(scale: 0.78) { screen }
        .compositingGroup()
        .shadow(color: .black.opacity(0.09), radius: 6, y: 3)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var screen: some View {
        VStack(spacing: 14) {
            header
            TourQuickActions()
        }
        .padding(.horizontal, 16)
        .padding(.top, 34)
        .padding(.bottom, 20)
        .frame(width: 360)
        .background { OutfitBackdrop(scene: .home) }
        .environment(\.outfitStage, nil)
        .environment(\.windowLayout, .phone)
        .dynamicTypeSize(.large)
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1.5)
        }
    }

    private var header: some View {
        ZStack {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(verbatim: "Robin")
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    Text(verbatim: Self.age)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: BabyHeaderMetrics.barControlSize)
                .glassEffect(.regular, in: .capsule)
                Spacer(minLength: 0)
                AppIcon("ui-settings", size: 24)
                    .frame(width: BabyHeaderMetrics.barControlSize, height: BabyHeaderMetrics.barControlSize)
            }
            BabyAvatarView(avatar: nil, name: "Robin", colorIndex: Self.avatarColor, size: BabyHeaderMetrics.barControlSize)
        }
        .padding(.vertical, 4)
    }
}
