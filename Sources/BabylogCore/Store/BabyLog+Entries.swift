import Foundation

public struct DayEntries: Hashable, Sendable, Identifiable {
    /// The start of the day in the calendar the list was built with.
    public var day: Date
    /// Newest first.
    public var entries: [Entry]

    public init(day: Date, entries: [Entry]) {
        self.day = day
        self.entries = entries
    }

    public var id: Date { day }
}

extension BabyLog {
    /// Logs a new Entry. A device that saved it first, such as a Watch, passes its `id` and `createdAt` so the Entry
    /// keeps the identity and creation time it was given there.
    @discardableResult
    public func log(
        _ payload: EntryPayload,
        for babyID: BabyID,
        id: EntryID = EntryID(),
        notes: String = "",
        isImported: Bool = false,
        createdAt: Date? = nil
    ) throws -> Entry {
        try payload.validateTimes(now: now)
        return try transaction {
            guard let baby = try baby(babyID) else { throw StoreError.notFound(.baby, id: babyID.rawValue) }
            if let medicationID = payload.medicationID { try checkLoggable(medicationID, in: baby.familyID) }
            let entry = Entry(
                id: id,
                babyID: babyID,
                payload: payload,
                notes: notes,
                loggedBy: currentMemberID,
                lastEditedBy: currentMemberID,
                isImported: isImported,
                createdAt: createdAt ?? now
            )
            try insert(entry, in: baby.familyID)
            return entry
        }
    }

    /// Edits an Entry. A change that alters anything but its deletion time credits the current Member as its last editor,
    /// so deleting and restoring bring the Entry back as it was.
    @discardableResult
    public func updateEntry(_ id: EntryID, _ change: (inout Entry) throws -> Void) throws -> Entry {
        guard let ref = try entryRef(id) else { throw StoreError.notFound(.entry, id: id.rawValue) }
        return try transaction {
            var original: Entry?
            let edited = try update(ref, as: Entry.self) { entry in
                let before = entry
                original = before
                try change(&entry)
                if entry.payload != before.payload { try entry.payload.validateTimes(now: now) }
                var undeleted = entry
                undeleted.deletedAt = before.deletedAt
                undeleted.deletedBy = before.deletedBy
                if undeleted != before { entry.lastEditedBy = currentMemberID }
            }
            if let original, original.isSettled, edited.isSettled {
                try recordEdit(of: .entry(id), from: original.fields, to: edited.fields, in: ref.familyID)
            }
            return edited
        }
    }

    public func entry(_ id: EntryID) throws -> Entry? {
        guard let ref = try entryRef(id) else { return nil }
        return try value(ref)
    }

    /// A Baby's Entries that start in `from ..< to`, newest first. Deleted Entries are left out.
    public func entries(
        for babyID: BabyID,
        kind: EntryKind? = nil,
        from: Date = .distantPast,
        to: Date = .distantFuture
    ) throws -> [Entry] {
        let baby = babyID.rawValue
        let anyKind = kind == nil
        let kindName = kind?.rawValue ?? ""
        return try entries(matching: #Predicate {
            $0.babyID == baby && $0.deletedAt == nil && (anyKind || $0.kind == kindName)
                && $0.startedAt >= from && $0.startedAt < to
        })
    }

    public func runningEntries(for babyID: BabyID) throws -> [Entry] {
        let baby = babyID.rawValue
        return try entries(matching: #Predicate { $0.babyID == baby && $0.deletedAt == nil && $0.isRunning })
    }

    /// Every running Timed entry in the Family, whichever Baby it belongs to, newest start first.
    public func runningEntries(in familyID: FamilyID) throws -> [Entry] {
        let family = familyID.rawValue
        return try entries(matching: #Predicate { $0.familyID == family && $0.deletedAt == nil && $0.isRunning })
    }

    /// Every Entry from today and the days before it, grouped by day, newest day first. Days with no Entry are left out.
    public func recentDays(for babyID: BabyID, days: Int = 7, calendar: Calendar = .current) throws -> [DayEntries] {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: 1 - days, to: today)!
        let finished = try entries(for: babyID, from: first).filter { !$0.payload.isRunning }
        let grouped = Dictionary(grouping: finished) { calendar.startOfDay(for: $0.startedAt) }
        return grouped.keys.sorted(by: >).map { DayEntries(day: $0, entries: grouped[$0]!) }
    }
}

extension Entry {
    /// Only an Entry that has ended and isn't in the Trash keeps Edit history: running a timer and deleting aren't edits.
    fileprivate var isSettled: Bool { !payload.isRunning && deletedAt == nil }
}

extension BabyLog {
    @discardableResult
    public func logDiaperChange(
        for babyID: BabyID,
        contents: DiaperContents,
        at: Date? = nil,
        notes: String = ""
    ) throws -> Entry {
        try log(.diaper(DiaperChange(at: at ?? now, contents: contents)), for: babyID, notes: notes)
    }
}

extension BabyLog {
    @discardableResult
    public func logNote(for babyID: BabyID, _ notes: String, at: Date? = nil) throws -> Entry {
        try log(.note(Note(at: at ?? now)), for: babyID, notes: notes)
    }
}
