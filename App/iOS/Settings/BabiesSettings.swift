import BabylogCore
import SwiftUI

struct BabiesSettings: View {
    @Environment(AppModel.self) private var model

    @State private var editor: Editor?

    private enum Editor: Identifiable {
        case add
        case edit(Baby)

        var id: String {
            switch self {
            case .add: ""
            case .edit(let baby): baby.id.rawValue
            }
        }

        var baby: Baby? {
            if case .edit(let baby) = self { return baby }
            return nil
        }
    }

    var body: some View {
        if model.permissions.canEditFamilySetup {
            editableBabies
        } else {
            Section {
                ForEach(model.babies) { baby in
                    BabyRow(baby: baby)
                }
            } header: {
                Text("Babies")
            } footer: {
                Text("Only a Parent can add or edit Babies.")
            }
        }
    }

    private var editableBabies: some View {
        Section("Babies") {
            ForEach(model.babies) { baby in
                Button {
                    editor = .edit(baby)
                } label: {
                    BabyRow(baby: baby)
                }
                .tint(.primary)
            }
            Button {
                editor = .add
            } label: {
                Label {
                    Text("Add Baby")
                } icon: {
                    AppIcon("ui-plus", size: 24)
                }
            }
            // On the Section this sheet would be copied onto every row, and the copies dismiss Settings.
            .sheet(item: $editor) { editor in
                BabyEditorScreen(editing: editor.baby, now: model.store.now)
            }
        }
    }
}

private struct BabyRow: View {
    let baby: Baby

    var body: some View {
        LabeledContent {
            Text(baby.birthDate, format: .dateTime.year().month().day())
        } label: {
            HStack(spacing: 12) {
                BabyAvatarView(baby: baby, size: 32)
                Text(baby.name)
            }
        }
    }
}
