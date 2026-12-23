import SwiftUI

struct LogSetupScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.outfitLook) private var look
    @State private var addingBaby = false
    @State private var importing = false

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                littleWardrobe
                if model.permissions.canEditFamilySetup {
                    Text("Let’s meet your baby")
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 12) {
                        choice("Add Baby", detail: "Start with a name and birth date.", icon: "ui-crib", color: .pink) {
                            addingBaby = true
                        }
                        choice("Import Data", detail: "Bring over a BabyKit or Mango export.", icon: "ui-download", color: .indigo) {
                            importing = true
                        }
                    }
                    Text("Joining someone’s Family? Open the iCloud invitation they sent you.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                } else {
                    Text("A Parent adds the Family's Babies. Once they do, you can start logging.")
                        .font(.title3.weight(.medium))
                        .multilineTextAlignment(.center)
                }
            }
            .padding(22)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .outfitBackground(.settings)
        .sheet(isPresented: $addingBaby) {
            BabyEditorScreen(now: model.store.now)
        }
        .sheet(isPresented: $importing) {
            ImportScreen(now: model.store.now)
        }
    }

    private var littleWardrobe: some View {
        ZStack {
            GarmentImage(outfit: look.activeOutfit == .cloud ? .duck : .cloud, size: 108)
                .rotationEffect(.degrees(-18))
                .offset(x: -72, y: 12)
            GarmentImage(outfit: look.activeOutfit == .tulip ? .berry : .tulip, size: 108)
                .rotationEffect(.degrees(18))
                .offset(x: 72, y: 12)
            if let outfit = look.activeOutfit {
                GarmentImage(outfit: outfit, size: 138)
            } else {
                Image("BabyKitLogo").resizable().scaledToFit().frame(width: 166)
            }
        }
        .frame(height: 164)
        .shadow(color: .black.opacity(0.13), radius: 8, y: 6)
        .accessibilityHidden(true)
    }

    private func choice(_ title: LocalizedStringKey, detail: LocalizedStringKey, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                AppIcon(icon, size: 34).foregroundStyle(color)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background { OutfitPanel(cornerRadius: 22, rimmed: true) }
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(detail))
    }
}
