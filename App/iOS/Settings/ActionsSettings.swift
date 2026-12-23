import BabylogCore
import SwiftUI

struct ActionsSettingsScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let categories = model.customCategories
        Form {
            OutfitRows {
                Section {
                    ForEach(LoggingStyle.Kind.all(categories: categories), id: \.self) { kind in
                        if let label = QuickActionLabel(kind.quickAction, categories: categories, medications: []) {
                            Picker(selection: $model.loggingStyle[kind]) {
                                Text("Timer").tag(LoggingStyle.Timing.timer)
                                Text("Moment").tag(LoggingStyle.Timing.moment)
                            } label: {
                                label.row
                            }
                        }
                    }
                } header: {
                    Text("Logging style")
                } footer: {
                    Text("Whether a Quick action's editor opens on a timer or a Moment, and whether a long-press starts a timer or logs a Moment. Only for you, and only on this iPhone.")
                }
                Section {
                    Toggle("Open editor when a timer starts", isOn: $model.opensEditorOnTimerStart)
                } footer: {
                    Text("When a Quick action starts a timer, its editor opens so you can add details. Only for you, and only on this iPhone.")
                }
            }
        }
        .outfitList(.settings)
        .navigationTitle("Actions")
        .navigationBarTitleDisplayMode(.inline)
    }
}
