import Foundation

extension Entry {
    /// Entries that look like one event logged twice: same Baby, same kind, started within `window` of each other,
    /// logged by different Members. Nothing is merged. The list marks them so a Member can delete one.
    public static func likelyDuplicates(among entries: [Entry], within window: Duration = .seconds(5 * 60)) -> Set<EntryID> {
        var flagged: Set<EntryID> = []
        let live = entries.filter { $0.deletedAt == nil }
        for group in Dictionary(grouping: live, by: \.duplicateKey).values {
            let sorted = group.sorted { $0.startedAt < $1.startedAt }
            for (index, entry) in sorted.enumerated() {
                for other in sorted[(index + 1)...] {
                    guard other.startedAt.timeIntervalSince(entry.startedAt) <= window.timeInterval else { break }
                    if other.loggedBy != entry.loggedBy {
                        flagged.insert(entry.id)
                        flagged.insert(other.id)
                    }
                }
            }
        }
        return flagged
    }

    private struct DuplicateKey: Hashable {
        var babyID: BabyID
        var kind: EntryKind
        var detail: String
    }

    private var duplicateKey: DuplicateKey {
        let detail = switch payload {
        case .measurement(let measurement): measurement.kind.rawValue
        case .custom(let custom): custom.categoryID.rawValue
        case .dose(let dose): dose.medicationID.rawValue
        case .note: normalizedNoteText
        case .diaper, .breastfeed, .bottle, .pumping, .sleep: ""
        }
        return DuplicateKey(babyID: babyID, kind: kind, detail: detail)
    }

    private var normalizedNoteText: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
