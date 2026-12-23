import BabylogCore
import Foundation

@MainActor
enum SampleSeeding {
    private static let seededKey = "sampleDataSeed"

    static func isSeeded(in defaults: UserDefaults) -> Bool {
        isAvailable && defaults.string(forKey: seededKey) != nil
    }

    static var launchSeed: String? {
        isAvailable ? UserDefaults.standard.string(forKey: "BabylogSeed") : nil
    }

    static func seed(in url: URL) -> String? {
        guard isAvailable, url.scheme == AppConfig.urlScheme, url.host() == "seed" else { return nil }
        return url.lastPathComponent
    }

    static func forgetPreferences() {
        AppGroup.defaults.removePersistentDomain(forName: AppGroup.identifier)
        UserDefaults.standard.removeObject(forKey: OutfitCloset.storageKey)
        UserDefaults.standard.removeObject(forKey: DesignLighting.storageKey)
    }

    static func plant(_ name: String, model: AppModel, sync: CloudSync) {
        if name == "onboarding" {
            AppGroup.defaults.set(name, forKey: seededKey)
            sync.stopForSampleData()
            return
        }
        guard let seed = SampleSeed(rawValue: name) else {
            let names = SampleSeed.allCases.map(\.rawValue).joined(separator: ", ")
            return model.fail(SampleSeedError(message: "No sample data named “\(name)”. Try one of: \(names)."))
        }
        AppGroup.defaults.set(seed.rawValue, forKey: seededKey)
        sync.stopForSampleData()
        model.agreeToTerms()
        model.attempt {
            model.store.clearStoppedTimers()
            let family = try model.store.plantSample(seed, calendar: .current)
            model.select(family)
            if let baby = try model.store.babies(in: family).first { model.select(baby.id) }
        }
    }

    private static var isAvailable: Bool {
        #if targetEnvironment(simulator)
        AppConfig.isDevChannel
        #else
        false
        #endif
    }
}

private struct SampleSeedError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
