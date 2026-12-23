import BabylogCore
import Foundation

/// A report as last shown, with the state it was built under so a later load can tell whether it still holds.
struct CachedInsightReport: Codable, Hashable, Sendable {
    var cacheKey: String
    var dismissals: [HighlightDismissal]
    var report: InsightReport

    static func key(fingerprint: String, unitSystem: UnitSystem) -> String {
        "\(fingerprint)|\(unitSystem.rawValue)"
    }
}

@MainActor
final class IntelligencePreferences {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        purgeLegacyInsightKeys()
    }

    private static let acknowledgedKey = "intelligence.acknowledgedAI"
    private static let onDeviceOnlyKey = "intelligence.onDeviceOnly"
    private static let legacyInsightKeyPrefixes = ["intelligence.insightReport.", "intelligence.dismissedInsights."]

    var hasAcknowledgedAI: Bool {
        get { defaults.bool(forKey: Self.acknowledgedKey) }
        set { defaults.set(newValue, forKey: Self.acknowledgedKey) }
    }

    var onDeviceOnly: Bool {
        get { defaults.bool(forKey: Self.onDeviceOnlyKey) }
        set { defaults.set(newValue, forKey: Self.onDeviceOnlyKey) }
    }

    func dismissals(for babyID: BabyID) -> [HighlightDismissal] {
        defaults.data(forKey: dismissalsKey(babyID)).flatMap { try? JSONDecoder().decode([HighlightDismissal].self, from: $0) } ?? []
    }

    func dismiss(_ added: [HighlightDismissal], for babyID: BabyID) {
        let retained = dismissals(for: babyID).filter { previous in
            !added.contains { $0.measure == previous.measure }
        }
        guard let data = try? JSONEncoder().encode(retained + added) else { return }
        defaults.set(data, forKey: dismissalsKey(babyID))
    }

    func clearDismissals(for babyID: BabyID) {
        defaults.removeObject(forKey: dismissalsKey(babyID))
    }

    func cachedReport(for babyID: BabyID) -> CachedInsightReport? {
        defaults.data(forKey: reportKey(babyID)).flatMap { try? JSONDecoder().decode(CachedInsightReport.self, from: $0) }
    }

    func saveReport(_ cached: CachedInsightReport) {
        guard let data = try? JSONEncoder().encode(cached) else { return }
        defaults.set(data, forKey: reportKey(cached.report.babyID))
    }

    private func purgeLegacyInsightKeys() {
        for key in defaults.dictionaryRepresentation().keys where Self.legacyInsightKeyPrefixes.contains(where: key.hasPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    private func dismissalsKey(_ babyID: BabyID) -> String { "intelligence.dismissedHighlights.\(babyID.rawValue)" }
    private func reportKey(_ babyID: BabyID) -> String { "intelligence.highlightReport.\(babyID.rawValue)" }
}
