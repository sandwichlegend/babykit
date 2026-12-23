import BabylogCore
import Foundation

/// Who the Watch logs as and where: one channel, iCloud account, Family, and Member. Selection and pending saves
/// are kept per scope, so a change of any part never sends an Entry somewhere it wasn't meant for.
public struct WatchScope: Codable, Hashable, Sendable {
    /// The app channel, such as Dev or Prod, from `AppConfig`.
    public var channel: String
    /// The iCloud account the paired iPhone is signed in to. `nil` before it is known.
    public var accountID: String?
    public var familyID: FamilyID
    public var memberID: MemberID

    public init(channel: String, accountID: String?, familyID: FamilyID, memberID: MemberID) {
        self.channel = channel
        self.accountID = accountID
        self.familyID = familyID
        self.memberID = memberID
    }

    public var scopeKey: String {
        [channel, accountID ?? "-", familyID.rawValue, memberID.rawValue].joined(separator: "|")
    }
}
