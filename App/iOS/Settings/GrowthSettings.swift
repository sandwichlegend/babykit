import BabylogCore
import SwiftUI

struct GrowthSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let canEdit = model.permissions.canEditFamilySetup
        Section {
            if canEdit {
                BottleFeedContentsPicker(title: "Bottle contents", contents: bottleContentsDefault)
                Picker("Diaper contents", selection: diaperContentsDefault) {
                    Text("Like the last one").tag(nil as DiaperContents?)
                    ForEach(DiaperContents.allCases, id: \.self) { contents in
                        Text(contents.summary).tag(contents as DiaperContents?)
                    }
                }
            } else {
                LabeledContent("Bottle contents") {
                    if let contents = bottleContentsDefault.wrappedValue { Text(contents.title) } else { Text("Not set") }
                }
                LabeledContent("Diaper contents") {
                    if let contents = diaperContentsDefault.wrappedValue { Text(contents.summary) } else { Text("Like the last one") }
                }
            }
        } header: {
            Text("Logging")
        } footer: {
            if canEdit {
                Text("New Bottle feeds and Diaper changes start with these contents for everyone in the Family.")
            } else {
                Text("New Bottle feeds and Diaper changes start with these contents for everyone in the Family. Only a Parent can change Family defaults.")
            }
        }
    }

    private var diaperContentsDefault: Binding<DiaperContents?> {
        Binding(
            get: { model.read(nil) { try model.store.family(model.familyID) }?.settings.diaperContentsDefault },
            set: { contents in
                model.attempt { try model.store.updateFamily(model.familyID) { $0.settings.diaperContentsDefault = contents } }
            }
        )
    }

    private var bottleContentsDefault: Binding<BottleContents?> {
        Binding(
            get: { model.read(nil) { try model.store.family(model.familyID) }?.settings.bottleContentsDefault },
            set: { contents in
                model.attempt { try model.store.updateFamily(model.familyID) { $0.settings.bottleContentsDefault = contents } }
            }
        )
    }
}
