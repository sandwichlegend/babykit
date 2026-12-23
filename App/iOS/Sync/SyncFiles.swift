import BabylogCore
import BabylogSync
import CloudKit
import OSLog

struct SyncFiles: Sendable {
    static var defaultRoot: URL {
        URL.applicationSupportDirectory.appending(path: "Sync")
    }

    private let directory: URL
    private static let logger = Logger(subsystem: AppConfig.logSubsystem, category: "sync")

    init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func read<Value: Decodable>(_ name: String, as type: Value.Type = Value.self) -> Value? {
        guard let data = try? Data(contentsOf: directory.appending(path: name)) else { return nil }
        do {
            return try PropertyListDecoder().decode(Value.self, from: data)
        } catch {
            Self.logger.error("Could not read \(name): \(error)")
            return nil
        }
    }

    private func write(_ value: some Encodable, to name: String) {
        do {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(value).write(to: directory.appending(path: name), options: .atomic)
        } catch {
            Self.logger.error("Could not write \(name): \(error)")
        }
    }

    @MainActor
    func loadLedger(for store: BabyLog) throws -> SyncLedger {
        var ledger = read("ledger.plist") ?? SyncLedger()
        // Older versions removed joined Families on account switches but kept their sync history.
        for (family, home) in ledger.homes where home != .owned {
            guard try store.family(family) == nil, try store.records(in: family).isEmpty else { continue }
            ledger.forget(family)
            let state = directory.appending(path: engineStateName(.joined))
            if FileManager.default.fileExists(atPath: state.path) {
                try FileManager.default.removeItem(at: state)
            }
        }
        return ledger
    }

    func save(_ ledger: SyncLedger) {
        write(ledger, to: "ledger.plist")
    }

    private func engineStateName(_ scope: DatabaseSync.Scope) -> String {
        "\(scope.rawValue).engine.plist"
    }

    func loadEngineState(_ scope: DatabaseSync.Scope) -> CKSyncEngine.State.Serialization? {
        read(engineStateName(scope))
    }

    func save(_ state: CKSyncEngine.State.Serialization, for scope: DatabaseSync.Scope) {
        write(state, to: engineStateName(scope))
    }

    func loadShares() -> [FamilyID: CKShare] {
        var shares: [FamilyID: CKShare] = [:]
        for (family, data) in read("shares.plist", as: [String: Data].self) ?? [:] {
            shares[FamilyID(rawValue: family)] = try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKShare.self, from: data)
        }
        return shares
    }

    func save(_ shares: [FamilyID: CKShare]) {
        var archived: [String: Data] = [:]
        for (family, share) in shares {
            archived[family.rawValue] = try? NSKeyedArchiver.archivedData(withRootObject: share, requiringSecureCoding: true)
        }
        write(archived, to: "shares.plist")
    }
}

actor LedgerWriter {
    private let files: SyncFiles

    init(files: SyncFiles) {
        self.files = files
    }

    func write(_ ledger: SyncLedger) {
        files.save(ledger)
    }
}
