import BabylogCore
import Foundation

/// What the iPhone remembers about Watch actions it handled, so a resent action gets its first answer again.
public struct WatchReceiptLedger: Codable, Equatable, Sendable {
    public var receipts: [UUID: WatchActionReceipt]
    /// Entries the Watch deleted before their save arrived, so a late save can't bring them back.
    public var deletedBeforeArrival: [EntryID: Date]
    /// Side changes already applied, so a resent one never adds a second Side.
    public var appliedSideCommands: [UUID: Date]

    public init(
        receipts: [UUID: WatchActionReceipt] = [:],
        deletedBeforeArrival: [EntryID: Date] = [:],
        appliedSideCommands: [UUID: Date] = [:]
    ) {
        self.receipts = receipts
        self.deletedBeforeArrival = deletedBeforeArrival
        self.appliedSideCommands = appliedSideCommands
    }

    /// Forgets what is older than `cutoff`. The Watch stops resending an action once it has its receipt.
    mutating func prune(before cutoff: Date) {
        receipts = receipts.filter { $0.value.processedAt >= cutoff }
        deletedBeforeArrival = deletedBeforeArrival.filter { $0.value >= cutoff }
        appliedSideCommands = appliedSideCommands.filter { $0.value >= cutoff }
    }
}

public protocol WatchReceiptStore: AnyObject {
    func load() throws -> WatchReceiptLedger
    func save(_ ledger: WatchReceiptLedger) throws
}

public final class InMemoryWatchReceiptStore: WatchReceiptStore {
    public private(set) var ledger: WatchReceiptLedger

    public init(_ ledger: WatchReceiptLedger = WatchReceiptLedger()) {
        self.ledger = ledger
    }

    public func load() throws -> WatchReceiptLedger { ledger }

    public func save(_ ledger: WatchReceiptLedger) throws {
        self.ledger = ledger
    }
}

public final class FileWatchReceiptStore: WatchReceiptStore {
    private let file: AtomicFile<WatchReceiptLedger>

    public init(url: URL) {
        file = AtomicFile(url: url)
    }

    public func load() throws -> WatchReceiptLedger {
        try file.read() ?? WatchReceiptLedger()
    }

    public func save(_ ledger: WatchReceiptLedger) throws {
        try file.write(ledger)
    }
}

/// A value kept in one file. A write lands in a temporary file that replaces the old one in a single rename,
/// so a crash leaves either the old value or the new one, never half of each.
struct AtomicFile<Value: Codable> {
    let url: URL

    func read() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try PropertyListDecoder().decode(Value.self, from: Data(contentsOf: url))
    }

    func write(_ value: Value) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
