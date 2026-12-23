import AppIntents
import BabylogCore
import SwiftUI
import WidgetKit

struct BreastfeedControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.sandwichlegend.babykit.breastfeed", provider: BreastfeedRunning()) { isRunning in
            ControlWidgetToggle("Breastfeed", isOn: isRunning, action: BreastfeedControlIntent()) { isOn in
                Label(isOn ? "Feeding" : "Start", systemImage: isOn ? "heart.fill" : "heart")
            }
            .tint(.pink)
        }
        .displayName("Breastfeed")
        .description("Start a Breastfeed on the next Side, or end the one running.")
    }
}

struct BreastfeedRunning: ControlValueProvider {
    let previewValue = false

    func currentValue() async throws -> Bool {
        try await MainActor.run {
            let store = try BabyLog.forReading()
            guard let baby = try store.defaultBaby() else { return false }
            return try store.runningTimer(.side, for: baby.id) != nil
        }
    }
}

struct DiaperControlConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Diaper change"

    @Parameter(title: "Diaper", default: .wet)
    var contents: DiaperOption

    init() {}
}

struct DiaperControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "com.sandwichlegend.babykit.diaper", provider: DiaperChoice()) { contents in
            ControlWidgetButton(action: LogDiaperChangeIntent(contents: contents)) {
                Label {
                    Text(DiaperOption.caseDisplayRepresentations[contents]?.title ?? "Diaper")
                } icon: {
                    Image(systemName: "drop.fill")
                }
            }
            .tint(.teal)
        }
        .displayName("Log Diaper Change")
        .description("Logs a Diaper change for the Baby the app last showed.")
        .promptsForUserConfiguration()
    }
}

struct DiaperChoice: AppIntentControlValueProvider {
    func previewValue(configuration: DiaperControlConfiguration) -> DiaperOption {
        configuration.contents
    }

    func currentValue(configuration: DiaperControlConfiguration) async throws -> DiaperOption {
        configuration.contents
    }
}
