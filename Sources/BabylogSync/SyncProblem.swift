import BabylogCore

/// Why some changes on this device haven't reached iCloud. Cases run from least to most urgent, so `max()` picks
/// the one Settings shows.
public enum SyncProblem: Comparable, Sendable {
    case couldNotSync
    case storageFull
}

/// What a failed send means for the sync problem shown in Settings.
public enum SendFailure: Equatable, Sendable {
    /// Sync can't get past it on its own.
    case persistent(SyncProblem)
    /// Sync dealt with it, for example by merging iCloud's newer copy, so an earlier failure no longer stands.
    case handled
    /// It clears up by itself when the engine retries.
    case transient
}

/// Failed sends that nothing has fixed yet, each kept until its own record or zone goes through.
/// Saving one record says nothing about another that iCloud rejected, so it clears only its own failure.
public struct SyncProblemTracker: Sendable {
    public struct Key: Hashable, Sendable {
        public var family: FamilyID
        /// `nil` for the Family's zone itself.
        public var recordName: String?

        public init(family: FamilyID, recordName: String? = nil) {
            self.family = family
            self.recordName = recordName
        }
    }

    private var failures: [Key: SyncProblem] = [:]

    public init() {}

    public var problem: SyncProblem? { failures.values.max() }

    public mutating func record(_ failure: SendFailure, for key: Key) {
        switch failure {
        case .persistent(let problem): failures[key] = problem
        case .handled: failures[key] = nil
        case .transient: break
        }
    }

    public mutating func succeeded(_ key: Key) {
        failures[key] = nil
    }

    /// Drops every failure in a Family, for when its zone is deleted or gone.
    public mutating func clear(_ family: FamilyID) {
        failures = failures.filter { $0.key.family != family }
    }

    /// Drops record failures that no longer have a pending upload or delete, keeping zone failures intact.
    public mutating func prune(keeping pendingRecords: Set<Key>) {
        failures = failures.filter { $0.key.recordName == nil || pendingRecords.contains($0.key) }
    }
}
