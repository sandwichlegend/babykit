import BabylogCore
import SwiftUI

struct WideTabsHeader<Trailing: View>: ToolbarContent {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var window
    let baby: Baby
    @ViewBuilder let trailing: () -> Trailing

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            babyMenu
        }
        ToolbarItem(placement: .topBarTrailing) {
            HStack(spacing: 8) {
                trailing()
                BabyHeaderActionButton(icon: "ui-settings", iconSize: 24, accessibilityLabel: "Settings", action: window.openSettings)
            }
        }
        .sharedBackgroundVisibility(.hidden)
    }

    private var babyMenu: some View {
        let age = baby.age(at: model.store.now).formatted
        return Menu {
            BabyMenuItems(baby: baby) { window.addingBaby = true }
        } label: {
            HStack(spacing: 10) {
                BabyAvatarView(baby: baby, size: BabyHeaderMetrics.barControlSize - 8)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(baby.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    Text(age)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: 140, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.trailing, 4)
            .contentShape(.capsule)
        }
        .tint(.primary)
        .accessibilityIdentifier("baby.header.menu")
        .accessibilityLabel(baby.name)
        .accessibilityValue(age)
        .accessibilityHint("Shows your Babies")
        .id(baby.id)
    }
}
