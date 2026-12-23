import BabylogCore
import Foundation

/// A link into the app, for widget taps that need the app's screens or its process.
enum AppLink: Hashable {
    case newEntry(QuickAction, BabyID)
    case editEntry(EntryID, BabyID)
    case chooseNewEntry(BabyID)
    /// Older placed widgets can still send this link until their timelines refresh.
    case act(EntryKind, BabyID, diaper: DiaperContents)

    init?(_ url: URL, scheme: String = AppConfig.urlScheme) {
        guard url.scheme == scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let babyID = components.queryItems?.first(where: { $0.name == "baby" })?.value, !babyID.isEmpty
        else { return nil }
        let baby = BabyID(rawValue: babyID)
        let path = String(components.path.dropFirst())
        switch (components.host, EntryKind(rawValue: path)) {
        case ("log", _):
            guard let action = QuickAction(storageKey: path) else { return nil }
            self = .newEntry(action, baby)
        case ("entry", _):
            guard !path.isEmpty else { return nil }
            self = .editEntry(EntryID(rawValue: path), baby)
        case ("add", _) where path.isEmpty:
            self = .chooseNewEntry(baby)
        case ("act", let kind?):
            let diaper = components.queryItems?.first { $0.name == "diaper" }?.value.flatMap(DiaperContents.init(rawValue:))
            self = .act(kind, baby, diaper: diaper ?? .wet)
        default:
            return nil
        }
    }

    var url: URL { url() }

    func url(scheme: String = AppConfig.urlScheme) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        switch self {
        case .newEntry(let action, let baby):
            components.host = "log"
            components.path = "/\(action.storageKey)"
            components.queryItems = [URLQueryItem(name: "baby", value: baby.rawValue)]
        case .editEntry(let entry, let baby):
            components.host = "entry"
            components.path = "/\(entry.rawValue)"
            components.queryItems = [URLQueryItem(name: "baby", value: baby.rawValue)]
        case .chooseNewEntry(let baby):
            components.host = "add"
            components.queryItems = [URLQueryItem(name: "baby", value: baby.rawValue)]
        case .act(let kind, let baby, let diaper):
            components.host = "act"
            components.path = "/\(kind.rawValue)"
            components.queryItems = [URLQueryItem(name: "baby", value: baby.rawValue), URLQueryItem(name: "diaper", value: diaper.rawValue)]
        }
        return components.url!
    }
}

extension BabyLog {
    func entryToEdit(_ entryID: EntryID, for babyID: BabyID) throws -> Entry? {
        guard let entry = try entry(entryID), entry.babyID == babyID, entry.deletedAt == nil else { return nil }
        return entry
    }
}

/// Hands app links from intents running in the app, which have no URL to open, to the app's views,
/// which connect as they appear. A link that comes in first waits for them.
@MainActor
final class AppLinkInbox {
    static let shared = AppLinkInbox()

    var handler: ((AppLink) -> Void)? {
        didSet {
            guard let handler else { return }
            let ready = waiting
            waiting = []
            ready.forEach(handler)
        }
    }

    private var waiting: [AppLink] = []

    func receive(_ link: AppLink) {
        if let handler {
            handler(link)
        } else {
            waiting.append(link)
        }
    }
}
