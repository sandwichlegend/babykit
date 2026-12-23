import Foundation

/// A delete that can still be undone.
public struct Deletion: Hashable, Sendable, Identifiable {
    public var entryID: EntryID
    public var deletedAt: Date

    public var id: EntryID { entryID }

    public var undoableUntil: Date { deletedAt + BabyLog.undoWindow.timeInterval }
}

public enum TrashError: Error, Equatable {
    case undoExpired
}

extension BabyLog {
    nonisolated public static let undoWindow: Duration = .seconds(15)
    nonisolated public static let trashRetention: Duration = .seconds(7 * 24 * 60 * 60)

    /// Moves an Entry to the Trash. Every query except `trash(in:)` and `entry(_:)` leaves it out.
    @discardableResult
    public func deleteEntry(_ id: EntryID) throws -> Deletion {
        let deletedAt = now
        try transaction {
            guard let ref = try entryRef(id), let entry = try entry(id) else { throw StoreError.notFound(.entry, id: id.rawValue) }
            guard try permissions(in: ref.familyID).canDelete(entry) else { throw PermissionError.notYoursToDelete }
            try updateEntry(id) {
                $0.deletedAt = deletedAt
                $0.deletedBy = currentMemberID
            }
        }
        return Deletion(entryID: id, deletedAt: deletedAt)
    }

    /// Takes back a delete in the moments after it. Later, the Entry comes back through `restoreEntry(_:)`.
    public func undo(_ deletion: Deletion) throws {
        guard now <= deletion.undoableUntil else { throw TrashError.undoExpired }
        try restoreEntry(deletion.entryID)
    }

    /// Brings an Entry back. A running Timed entry comes back ended at its deletion time
    /// when another of its kind now runs for the Baby, so at most one runs per kind.
    public func restoreEntry(_ id: EntryID) throws {
        try transaction {
            guard let ref = try entryRef(id), let entry = try entry(id) else { throw StoreError.notFound(.entry, id: id.rawValue) }
            guard try permissions(in: ref.familyID).canRestore(entry) else { throw PermissionError.notYoursToRestore }
            var endsAt: Date?
            if entry.payload.isRunning, let kind = entry.payload.timerKind, try runningTimer(kind, for: entry.babyID) != nil {
                endsAt = entry.deletedAt
            }
            try updateEntry(id) { entry in
                if let endsAt { try entry.payload.perform(.end, at: endsAt) }
                entry.deletedAt = nil
                entry.deletedBy = nil
            }
        }
    }

    /// Deleted Entries of every Baby in the Family still inside the 7 days, most recently deleted first.
    public func trash(in familyID: FamilyID) throws -> [Entry] {
        let family = familyID.rawValue
        let cutoff = now - Self.trashRetention.timeInterval
        return try entries(matching: #Predicate { $0.familyID == family && $0.deletedAt != nil })
            .filter { $0.deletedAt! > cutoff }
            .sorted { $0.deletedAt! > $1.deletedAt! }
    }

    /// Removes for good every Entry deleted more than 7 days ago, with its Edit history. Any device may run it, and running it twice is harmless.
    public func purgeTrash() throws {
        let cutoff = now - Self.trashRetention.timeInterval
        let rows = try entries(matching: #Predicate { $0.deletedAt != nil })
        let expired = rows.filter { $0.deletedAt! <= cutoff }
        guard !expired.isEmpty else { return }
        let expiredIDs = Set(expired.map(\.id))
        let history = try editChanges(targeting: { if case .entry(let id) = $0 { expiredIDs.contains(id) } else { false } })
        try purge(try expired.compactMap { try entryRef($0.id) } + history.map(\.ref))
    }
}
