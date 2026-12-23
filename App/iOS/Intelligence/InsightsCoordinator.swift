import BabylogCore
import Foundation
import Observation

@MainActor
@Observable
final class InsightsCoordinator {
    private(set) var babyID: BabyID?
    private(set) var report: InsightReport?
    private(set) var availability: IntelligenceAvailability = .unavailable(.deviceNotEligible)
    private(set) var isPCCSettingVisible = false
    private(set) var hasAcknowledgedAI: Bool
    private(set) var onDeviceOnly: Bool

    @ObservationIgnored private let store: BabyLog
    @ObservationIgnored private let backend: any IntelligenceBackend
    @ObservationIgnored private let preferences: IntelligencePreferences

    init(store: BabyLog, backend: any IntelligenceBackend, preferences: IntelligencePreferences) {
        self.store = store
        self.backend = backend
        self.preferences = preferences
        hasAcknowledgedAI = preferences.hasAcknowledgedAI
        onDeviceOnly = preferences.onDeviceOnly
        refreshAvailability()
    }

    var highlight: Highlight? { report?.highlight }

    func clearReport() {
        babyID = nil
        report = nil
    }

    func refreshAvailability() {
        let snapshot = backend.routingSnapshot(onDeviceOnly: onDeviceOnly)
        availability = IntelligenceRouter.resolve(snapshot)
        isPCCSettingVisible = IntelligenceRouter.isOnDeviceOnlySettingVisible(snapshot)
    }

    func load(for baby: Baby, unitSystem: UnitSystem, calendar: Calendar = .current) throws {
        refreshAvailability()
        if babyID != baby.id { report = nil }
        babyID = baby.id
        let dismissals = preferences.dismissals(for: baby.id)
        let fingerprint = try store.insightFingerprint(for: baby.id, calendar: calendar)
        let key = CachedInsightReport.key(fingerprint: fingerprint, unitSystem: unitSystem)
        if let cached = preferences.cachedReport(for: baby.id), cached.cacheKey == key, cached.dismissals == dismissals {
            report = cached.report
            return
        }
        let built = try store.insights(for: baby.id, unitSystem: unitSystem, calendar: calendar, dismissals: dismissals)
        preferences.saveReport(CachedInsightReport(cacheKey: key, dismissals: dismissals, report: built))
        report = built
    }

    func dismissAndReload(_ highlight: Highlight, for baby: Baby, unitSystem: UnitSystem, calendar: Calendar = .current) throws {
        preferences.dismiss(HighlightDismissal.all(in: highlight), for: baby.id)
        try load(for: baby, unitSystem: unitSystem, calendar: calendar)
    }

    func recordAcknowledgment() {
        preferences.hasAcknowledgedAI = true
        hasAcknowledgedAI = true
    }

    func setOnDeviceOnly(_ enabled: Bool) {
        preferences.onDeviceOnly = enabled
        onDeviceOnly = enabled
        refreshAvailability()
    }
}
