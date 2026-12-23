import BabylogCore
import SwiftUI

struct EditHistoryScreen: View {
    @Environment(AppModel.self) private var model
    @State private var opened: OpenedTarget?

    var body: some View {
        let changes = model.read([]) { try model.store.editHistory(in: model.familyID) }
        List {
            OutfitRows {
                ForEach(changes) { change in
                    EditChangeRow(change: change, showsTarget: true, openTarget: { open(change.target) })
                }
            }
        }
        .outfitList(.settings)
        .overlay {
            if changes.isEmpty {
                ContentUnavailableView {
                    Label("No edits yet", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                } description: {
                    Text("Changes to Entries, Medications, and Default doses stay here for 30 days.")
                }
            }
        }
        .navigationTitle("Edit History")
        .sheet(item: $opened) { opened in
            switch opened {
            case .entry(let entry): EntryEditorScreen(editing: entry)
            case .medication(let item, let draft): MedicationEditorScreen(item: item, draft: draft)
            }
        }
        .task {
            model.attempt { try model.store.purgeEditHistory() }
        }
    }

    private func open(_ target: EditTarget) {
        switch target {
        case .entry(let id):
            opened = model.read(nil) { try model.store.entry(id) }.map(OpenedTarget.entry)
        case .medication(let id), .defaultDose(let id, _):
            opened = model.read(nil) {
                let list = try model.store.medicationList(in: model.familyID)
                guard let item = (list.current + list.archived).first(where: { $0.id == id }) else { return nil }
                return OpenedTarget.medication(item, try model.store.medicationDraft(editing: id, in: model.familyID))
            }
        }
    }

    private enum OpenedTarget: Identifiable {
        case entry(Entry)
        case medication(MedicationListItem, MedicationDraft)

        var id: String {
            switch self {
            case .entry(let entry): entry.id.rawValue
            case .medication(let item, _): item.id.rawValue
            }
        }
    }
}

struct EntryEditHistoryScreen: View {
    @Environment(AppModel.self) private var model
    let entryID: EntryID

    var body: some View {
        let changes = model.read([]) { try model.store.editHistory(for: entryID) }
        List {
            OutfitRows {
                ForEach(changes) { change in
                    EditChangeRow(change: change)
                }
            }
        }
        .outfitList(.settings)
        .navigationTitle("Edit History")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct EditChangeRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var failure: String?

    let change: EditChange
    var showsTarget = false
    var openTarget: (() -> Void)?
    var onUndo: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsTarget {
                Button {
                    openTarget?()
                } label: {
                    Text(model.targetSummary(of: change))
                        .font(.headline)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("editHistory.target")
            }
            ForEach(model.diffLines(of: change)) { line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(Text(line.before).foregroundStyle(.secondary)) → \(Text(line.after))")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(line.label): \(line.before) to \(line.after)"))
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    byline
                    undoButton
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    byline
                    Spacer()
                    undoButton
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editHistory.change")
        .alert("Can't undo", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }, presenting: failure) { _ in
            Button("OK") {}
        } message: { failure in
            Text(failure)
        }
    }

    private var byline: some View {
        VStack(alignment: .leading, spacing: 2) {
            if change.isUndo {
                Text("Undid a change")
                    .font(.caption.weight(.semibold))
            }
            Text("\(model.editor(of: change)) · \(model.editedTime(change))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var undoButton: some View {
        if model.permissions.canUndo(change) {
            Button("Undo", action: undo)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("editHistory.undo")
        }
    }

    private func undo() {
        do {
            try withAnimation {
                _ = try model.store.undoEdit(change.id, in: model.familyID)
            }
            model.play(.tapped)
            onUndo?()
        } catch {
            failure = error.localizedDescription
        }
    }
}
