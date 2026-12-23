import Foundation

/// The channel's identifiers, which the build writes into Info.plist from App/Config/Channels.
enum AppConfig {
    static let appGroup = value(for: "BabylogAppGroup")
    static let isDevChannel = value(for: "BabylogChannel") == "dev"
    static let cloudContainer = value(for: "BabylogCloudContainer")
    static let urlScheme = value(for: "BabylogURLScheme")
    static let logSubsystem = value(for: "BabylogLogSubsystem")
    /// Optional, so widgets and test bundles without the key read it as off.
    static let isPCCEntitlementEnabled = Bundle.main.object(forInfoDictionaryKey: "BabylogPCCEnabled") as? String == "YES"

    private static func value(for key: String) -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String, !value.isEmpty else {
            preconditionFailure("Info.plist has no \(key). Set it from the channel's xcconfig.")
        }
        return value
    }
}
