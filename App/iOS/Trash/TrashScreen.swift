import BabylogCore
import SwiftUI

struct TrashScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let entries = model.read([]) { try model.store.trash(in: model.familyID) }
        let babies = model.babies
        let permissions = model.permissions
        List {
            OutfitRows {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        EntryRow(entry: entry)
                        HStack {
                            Group {
                                if let deletedAt = entry.deletedAt {
                                    Text("Deleted \(model.store.now, format: Date.AnchoredRelativeFormatStyle(anchor: deletedAt, presentation: .named))")
                                }
                                if babies.count > 1, let baby = babies.first(where: { $0.id == entry.babyID }) {
                                    Text(baby.name)
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            Spacer()
                            if permissions.canRestore(entry) {
                                Button("Restore") {
                                    withAnimation {
                                        _ = model.attempt { try model.store.restoreEntry(entry.id) }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("trash.entry")
                }
            }
        }
        .outfitList(.settings)
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("Trash is empty")
                    } icon: {
                        AppIcon("ui-trash", size: 58)
                            .foregroundStyle(.secondary)
                    }
                } description: {
                    Text("Deleted Entries stay here for 7 days. Parents can restore any of them; Caregivers can restore the ones they deleted.")
                }
            }
        }
        .navigationTitle("Trash")
        .task {
            model.attempt { try model.store.purgeTrash() }
        }
    }
}
