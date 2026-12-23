import Foundation
import Observation
import SwiftData

public enum StoreError: Error, Equatable {
    case notFound(RecordType, id: String)
}

public struct StoreChange: Hashable, Sendable {
    public enum Origin: Hashable, Sendable {
        /// Made on this device. The sync adapter sends these.
        case local
        /// Applied from another device through `apply(remote:removing:)`.
        case remote
    }

    public var saved: Set<RecordRef>
    public var removed: Set<RecordRef>
    public var origin: Origin

    public init(saved: Set<RecordRef> = [], removed: Set<RecordRef> = [], origin: Origin) {
        self.saved = saved
        self.removed = removed
        self.origin = origin
    }
}

/// Queries register with Observation, so a SwiftUI view that calls one redraws after any change.
@MainActor
@Observable
public final class BabyLog {
    /// The Member that Entries logged and edited here are credited to.
    public var currentMemberID: MemberID

    // A ModelContext does not keep its container alive, and fetching after the container is gone traps.
    @ObservationIgnored private var container: ModelContainer
    @ObservationIgnored private var context: ModelContext
    @ObservationIgnored private let clock: any WallClock
    @ObservationIgnored private let stoppedTimersDefaults: UserDefaults?
    @ObservationIgnored private var stoppedTimers: StoppedTimerShelf
    @ObservationIgnored private var stagedStoppedTimers: StoppedTimerShelf?
    @ObservationIgnored private var subscribers: [UUID: AsyncStream<StoreChange>.Continuation] = [:]
    @ObservationIgnored private var open: (saved: Set<RecordRef>, removed: Set<RecordRef>)?
    private var revision = 0

    public init(
        container: ModelContainer,
        clock: any WallClock = SystemClock(),
        currentMemberID: MemberID,
        stoppedTimersDefaults: UserDefaults? = nil
    ) {
        self.container = container
        context = container.mainContext
        context.autosaveEnabled = false
        self.clock = clock
        self.currentMemberID = currentMemberID
        self.stoppedTimersDefaults = stoppedTimersDefaults
        stoppedTimers = stoppedTimersDefaults.map { StoppedTimerShelf.load(from: $0, now: clock.now) } ?? StoppedTimerShelf()
    }

    public var now: Date { clock.now }

    public static let schema = Schema([EntryRow.self, RecordRow.self])

    public static func container(at url: URL) throws -> ModelContainer {
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        try normalizeEntryRows(in: container)
        return container
    }

    /// Backfills `endedAt` on stores written before that column existed, and settles legacy paused side timers.
    private static func normalizeEntryRows(in container: ModelContainer) throws {
        let context = ModelContext(container)
        let missingEnded = try context.fetch(FetchDescriptor<EntryRow>(predicate: #Predicate { $0.endedAt == nil && !$0.isRunning }))
        for row in missingEnded { try row.write(RowBody(decoding: row.body).record(row.ref)) }
        let running = try context.fetch(FetchDescriptor<EntryRow>(predicate: #Predicate { $0.isRunning }))
        for row in running {
            let record = try RowBody(decoding: row.body).record(row.ref)
            if let entry = try? record.decoded(as: Entry.self), !entry.payload.isRunning {
                try row.write(record)
            }
        }
        if context.hasChanges { try context.save() }
    }

    public static func inMemoryContainer() throws -> ModelContainer {
        let configuration = ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    /// Every change to the store, one event per transaction. Each call returns its own stream.
    public func changes() -> AsyncStream<StoreChange> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: StoreChange.self)
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.subscribers[id] = nil }
        }
        return stream
    }

    /// Runs several operations as one unit: saved together, announced as one change, rolled back together on a throw.
    public func transaction<T>(_ body: () throws -> T) throws -> T {
        try transaction(origin: .local, body)
    }

    func transaction<T>(origin: StoreChange.Origin, _ body: () throws -> T) throws -> T {
        if open != nil { return try body() }
        open = ([], [])
        stagedStoppedTimers = stoppedTimers
        defer {
            open = nil
            stagedStoppedTimers = nil
        }
        do {
            let result = try body()
            try context.save()
            if var staged = stagedStoppedTimers {
                staged.prune(at: clock.now)
                if staged != stoppedTimers {
                    stoppedTimers = staged
                    if let defaults = stoppedTimersDefaults { stoppedTimers.save(to: defaults) }
                }
            }
            if let open, !(open.saved.isEmpty && open.removed.isEmpty) {
                revision += 1
                let change = StoreChange(saved: open.saved, removed: open.removed, origin: origin)
                for subscriber in subscribers.values { subscriber.yield(change) }
            }
            return result
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Keep existing observers attached when the active account changes.
    public func rebind(to container: ModelContainer, currentMemberID: MemberID) {
        precondition(open == nil, "Cannot rebind BabyLog inside a transaction")
        context = container.mainContext
        self.container = container
        context.autosaveEnabled = false
        self.currentMemberID = currentMemberID
        clearStoppedTimers()
        revision += 1
        let change = StoreChange(saved: [], removed: [], origin: .remote)
        for subscriber in subscribers.values { subscriber.yield(change) }
    }

    func observeQueries() {
        _ = revision
    }
}

extension BabyLog {
    func insert<Record: FieldMapConvertible>(_ value: Record, in familyID: FamilyID) throws {
        var record = FieldRecord(ref: RecordRef(familyID: familyID, type: Record.recordType, id: value.recordID))
        record.set(value.fields, at: clock.now)
        try write(record, isNew: true)
    }

    @discardableResult
    func update<Record: FieldMapConvertible>(
        _ ref: RecordRef,
        as type: Record.Type = Record.self,
        _ change: (inout Record) throws -> Void
    ) throws -> Record {
        try transaction {
            guard var record = try record(for: ref) else { throw StoreError.notFound(ref.type, id: ref.id) }
            var value = try record.decoded(as: Record.self)
            try change(&value)
            let before = record
            record.set(value.fields, at: clock.now)
            if record != before { try write(record, isNew: false) }
            return value
        }
    }

    func value<Record: FieldMapConvertible>(_ ref: RecordRef, as type: Record.Type = Record.self) throws -> Record? {
        try record(for: ref)?.decoded(as: Record.self)
    }

    func values<Record: FieldMapConvertible>(of type: Record.Type = Record.self, in familyID: FamilyID? = nil) throws -> [Record] {
        observeQueries()
        let recordType = Record.recordType.rawValue
        let anyFamily = familyID == nil
        let family = familyID?.rawValue ?? ""
        let rows = try context.fetch(FetchDescriptor<RecordRow>(predicate: #Predicate {
            $0.recordType == recordType && (anyFamily || $0.familyID == family)
        }))
        let decoder = PropertyListDecoder()
        return try rows.map {
            try Record(recordID: $0.recordID, familyID: FamilyID(rawValue: $0.familyID), fields: RowBody(decoding: $0.body, using: decoder).fields)
        }
    }

    func entries(
        matching predicate: Predicate<EntryRow>,
        fetchLimit: Int? = nil,
        order: SortDescriptor<EntryRow> = SortDescriptor(\.startedAt, order: .reverse)
    ) throws -> [Entry] {
        observeQueries()
        var descriptor = FetchDescriptor(predicate: predicate, sortBy: [order])
        if let fetchLimit { descriptor.fetchLimit = fetchLimit }
        let decoder = PropertyListDecoder()
        return try context.fetch(descriptor).compactMap { row in
            try? RowBody(decoding: row.body, using: decoder).record(row.ref).decoded(as: Entry.self)
        }
    }

    func entryRef(_ id: EntryID) throws -> RecordRef? {
        try entryRow(id: id.rawValue, familyID: nil)?.ref
    }

    func write(_ record: FieldRecord, isNew: Bool) throws {
        try transaction {
            switch record.ref.type {
            case .entry:
                var wasRunning = false
                if !isNew, let row = try entryRow(id: record.ref.id, familyID: record.ref.familyID) {
                    wasRunning = row.isRunning
                    try row.write(record)
                } else {
                    context.insert(try EntryRow(record))
                }
                if let entry = try? record.decoded(as: Entry.self) {
                    updateStagedStoppedTimers(for: entry, wasRunning: wasRunning)
                }
            case .family, .member, .baby, .customCategory, .medication, .defaultDose, .pendingRole, .editChange, .goal:
                if !isNew, let row = try recordRow(record.ref) {
                    try row.write(record)
                } else {
                    context.insert(try RecordRow(record))
                }
            }
            open?.saved.insert(record.ref)
        }
    }

    func remove(_ ref: RecordRef) throws {
        try transaction {
            switch ref.type {
            case .entry:
                guard let row = try entryRow(id: ref.id, familyID: ref.familyID) else { return }
                context.delete(row)
                stagedStoppedTimers?.remove(entryID: EntryID(rawValue: ref.id))
            case .family, .member, .baby, .customCategory, .medication, .defaultDose, .pendingRole, .editChange, .goal:
                guard let row = try recordRow(ref) else { return }
                context.delete(row)
            }
            open?.removed.insert(ref)
        }
    }

    private func updateStagedStoppedTimers(for entry: Entry, wasRunning: Bool) {
        guard stagedStoppedTimers != nil else { return }
        if entry.deletedAt != nil {
            stagedStoppedTimers?.remove(entryID: entry.id)
            return
        }
        guard let kind = entry.payload.timerKind else { return }
        if entry.payload.isRunning {
            stagedStoppedTimers?.clearSameKind(babyID: entry.babyID, kind: kind)
        } else if wasRunning, kind.keepsStoppedControls, let endedAt = entry.payload.endedAt {
            stagedStoppedTimers?.recordPaused(entryID: entry.id, babyID: entry.babyID, kind: kind, at: endedAt)
        }
    }

    var currentStoppedTimers: StoppedTimerShelf {
        observeQueries()
        return stoppedTimers
    }

    public func dismissStoppedTimer(_ entryID: EntryID) {
        guard let pausedAt = stoppedTimers.items.first(where: { $0.entryID == entryID })?.pausedAt else { return }
        var updated = stoppedTimers
        updated.dismiss(entryID: entryID, pausedAt: pausedAt)
        updated.prune(at: now)
        guard updated != stoppedTimers else { return }
        stoppedTimers = updated
        if let defaults = stoppedTimersDefaults { stoppedTimers.save(to: defaults) }
        revision += 1
    }

    public func showsStoppedTimer(_ entryID: EntryID) -> Bool {
        observeQueries()
        guard let entry = try? entry(entryID),
              entry.deletedAt == nil,
              !entry.payload.isRunning,
              let kind = entry.payload.timerKind,
              kind.keepsStoppedControls,
              (try? runningTimer(kind, for: entry.babyID)) == nil
        else { return false }
        return stoppedTimerExpiry(for: entryID) != nil
    }

    public func stoppedTimerExpiry(for entryID: EntryID) -> Date? {
        currentStoppedTimers.items.first { $0.entryID == entryID && $0.expiresAt > now }?.expiresAt
    }

    public func nextStoppedTimerExpiry() -> Date? {
        currentStoppedTimers.items.map(\.expiresAt).min()
    }

    public func pruneExpiredStoppedTimers() {
        var updated = stoppedTimers
        guard updated.prune(at: now) else { return }
        stoppedTimers = updated
        if let defaults = stoppedTimersDefaults { stoppedTimers.save(to: defaults) }
        revision += 1
    }

    public func clearStoppedTimers() {
        guard stoppedTimers != StoppedTimerShelf() else { return }
        stoppedTimers = StoppedTimerShelf()
        if let defaults = stoppedTimersDefaults { stoppedTimers.save(to: defaults) }
        revision += 1
    }

    private func entryRow(id: String, familyID: FamilyID?) throws -> EntryRow? {
        let anyFamily = familyID == nil
        let family = familyID?.rawValue ?? ""
        var descriptor = FetchDescriptor<EntryRow>(predicate: #Predicate {
            $0.recordID == id && (anyFamily || $0.familyID == family)
        })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func recordRow(_ ref: RecordRef) throws -> RecordRow? {
        let (family, type, id) = (ref.familyID.rawValue, ref.type.rawValue, ref.id)
        var descriptor = FetchDescriptor<RecordRow>(predicate: #Predicate {
            $0.familyID == family && $0.recordType == type && $0.recordID == id
        })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

extension BabyLog {
    public func record(for ref: RecordRef) throws -> FieldRecord? {
        observeQueries()
        switch ref.type {
        case .entry:
            return try entryRow(id: ref.id, familyID: ref.familyID).map { try RowBody(decoding: $0.body).record(ref) }
        case .family, .member, .baby, .customCategory, .medication, .defaultDose, .pendingRole, .editChange, .goal:
            return try recordRow(ref).map { try RowBody(decoding: $0.body).record(ref) }
        }
    }

    public func records(in familyID: FamilyID) throws -> [FieldRecord] {
        observeQueries()
        let family = familyID.rawValue
        let records = try context.fetch(FetchDescriptor<RecordRow>(predicate: #Predicate { $0.familyID == family }))
        let entries = try context.fetch(FetchDescriptor<EntryRow>(predicate: #Predicate { $0.familyID == family }))
        return try records.compactMap { row in
            guard let type = RecordType(rawValue: row.recordType) else { return nil }
            return try RowBody(decoding: row.body).record(RecordRef(familyID: familyID, type: type, id: row.recordID))
        } + entries.map { try RowBody(decoding: $0.body).record($0.ref) }
    }

    /// Merges records from another device into the store using `FieldRecord.merged(with:)` and drops `removed`.
    public func apply(remote records: [FieldRecord], removing removed: [RecordRef] = []) throws {
        try transaction(origin: .remote) {
            for remote in records {
                let local = try record(for: remote.ref)
                let merged = local?.merged(with: remote) ?? remote
                if merged != local { try write(merged, isNew: local == nil) }
            }
            for ref in removed { try remove(ref) }
        }
    }

    /// Removes records for good. Other devices hear about it through the change stream.
    public func purge(_ refs: [RecordRef]) throws {
        try transaction {
            for ref in refs { try remove(ref) }
        }
    }
}
