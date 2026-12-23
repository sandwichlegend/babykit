import BabylogCore
import SwiftUI

struct EntryMarks: Equatable {
    var names: [MemberID: String] = [:]
    var showsCredit = false
    var likelyDuplicates: Set<EntryID> = []
}

extension EnvironmentValues {
    @Entry var entryMarks = EntryMarks()
}

extension AppModel {
    func entryMarks(for days: [DayEntries]) -> EntryMarks {
        let entries = days.flatMap(\.entries)
        let members = Set(entries.flatMap { [$0.loggedBy, $0.lastEditedBy] })
        return EntryMarks(
            names: Dictionary(uniqueKeysWithValues: members.map { ($0, name(of: $0)) }),
            showsCredit: members != [store.currentMemberID] || read([]) { try store.members(in: familyID) }.count > 1,
            likelyDuplicates: Entry.likelyDuplicates(among: entries)
        )
    }
}

struct EntryCredit: View {
    let entry: Entry
    @Environment(\.entryMarks) private var marks

    var body: some View {
        if marks.showsCredit, let logger = marks.names[entry.loggedBy] {
            if entry.lastEditedBy != entry.loggedBy, let editor = marks.names[entry.lastEditedBy] {
                Text("Logged by \(logger), edited by \(editor)")
            } else {
                Text("Logged by \(logger)")
            }
        }
        if marks.likelyDuplicates.contains(entry.id) {
            // An HStack keeps the row's separator aligned with the title instead of indenting like a Label.
            HStack(spacing: 4) {
                AppIcon("ui-copy", size: 15)
                Text("Possible duplicate")
            }
            .foregroundStyle(.orange)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Possible duplicate")
        }
    }
}
