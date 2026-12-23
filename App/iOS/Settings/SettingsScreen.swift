import BabylogCore
import SwiftUI

enum SettingsDestination: Hashable {
    case actions
    case appearance
    case family
    case medications
    case watch
}

struct SettingsSheet: Identifiable {
    let id = UUID()
    let destination: SettingsDestination?
}

struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    private let initialDestination: SettingsDestination?
    @State private var path: [SettingsDestination] = []
    @State private var appliedInitialDestination = false

    init(initialDestination: SettingsDestination? = nil) {
        self.initialDestination = initialDestination
    }

    var body: some View {
        NavigationStack(path: $path) {
            Form {
                OutfitRows {
                    settingsSections
                }
            }
            .outfitList(.settings)
            .navigationDestination(for: SettingsDestination.self) { destination in
                switch destination {
                case .actions: ActionsSettingsScreen()
                case .appearance: AppearanceSettingsScreen()
                case .family: FamilySettingsScreen()
                case .medications: MedicationsSettingsScreen()
                case .watch: WatchSettingsScreen()
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            guard !appliedInitialDestination else { return }
            appliedInitialDestination = true
            if let initialDestination {
                path = [initialDestination]
            }
        }
    }

    private var familyName: String {
        model.families.first { $0.id == model.familyID }?.name ?? ""
    }

    @ViewBuilder private var settingsSections: some View {
        Section {
            NavigationLink(value: SettingsDestination.family) {
                LabeledContent {
                    Text(verbatim: familyName)
                } label: {
                    Label("Family", systemImage: "person.2.fill")
                }
            }
            .accessibilityLabel("Family")
            .accessibilityValue(Text(verbatim: familyName))
        }
        DeviceSettings()
        GrowthSettings()
        CustomCategoriesSettings()
        IntelligenceSettings()
        TimerSettings()
        OvernightSettings()
        DataSettings()
        Section("About") {
            LegalDocumentLinks()
        }
    }
}

private struct DeviceSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.outfitLook) private var look

    var body: some View {
        @Bindable var model = model
        Section {
            NavigationLink(value: SettingsDestination.appearance) {
                Label {
                    HStack {
                        Text("Appearance")
                        Spacer()
                        Text(verbatim: look.summaryTitle).foregroundStyle(.secondary)
                    }
                } icon: {
                    if let outfit = look.activeOutfit {
                        GarmentImage(outfit: outfit, size: 30)
                    } else {
                        AppIcon("ui-appearance", size: 25)
                    }
                }
            }
            .accessibilityLabel("Appearance")
            .accessibilityValue(Text(verbatim: look.summaryTitle))
            NavigationLink(value: SettingsDestination.watch) {
                Label {
                    Text("Watch")
                } icon: {
                    Image(systemName: "applewatch")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 25, height: 25)
                }
            }
            NavigationLink(value: SettingsDestination.actions) {
                Label {
                    Text("Actions")
                } icon: {
                    AppIcon("ui-actions", size: 25)
                }
            }
            Picker("Units", selection: $model.unitSystem) {
                ForEach(UnitSystem.allCases, id: \.self) { system in
                    Text(system.title).tag(system)
                }
            }
            Toggle("Haptics", isOn: $model.haptics)
        } header: {
            Text("Your preferences")
        } footer: {
            Text("Units apply to Measurements and bottles. With Haptics on, you feel a tap when a timer starts or stops, you save an Entry, or something needs your attention.")
        }
    }
}

private struct IntelligenceSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if model.insights.isPCCSettingVisible {
            Section {
                Toggle("On-Device Only", isOn: $model.onDeviceOnlyIntelligence)
                    .accessibilityIdentifier("settings.onDeviceOnly")
            } header: {
                Text("Apple Intelligence")
            } footer: {
                Text("Keep Apple Intelligence processing on this iPhone instead of Apple's Private Cloud Compute. Only for you, and only on this iPhone.")
            }
        }
    }
}
