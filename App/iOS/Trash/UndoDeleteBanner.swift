import BabylogCore
import SwiftUI

extension AppModel {
    func delete(_ entry: Entry) {
        attempt {
            recentDeletion = try store.deleteEntry(entry.id)
            play(.deleted)
        }
    }

    func undoRecentDeletion() {
        guard let deletion = recentDeletion else { return }
        recentDeletion = nil
        attempt {
            try store.undo(deletion)
            play(.undone)
        }
    }
}

struct UndoDeleteBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let deletion = model.recentDeletion {
            HStack {
                Label {
                    Text("Entry deleted")
                } icon: {
                    AppIcon("ui-trash", size: 24)
                }
                .foregroundStyle(.secondary)
                Spacer()
                Button("Undo") {
                    model.undoRecentDeletion()
                }
                .bold()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal)
            .padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: deletion) {
                try? await Task.sleep(for: .seconds(max(0, deletion.undoableUntil.timeIntervalSince(model.store.now))))
                if model.recentDeletion == deletion {
                    withAnimation { model.recentDeletion = nil }
                }
            }
        }
    }
}
