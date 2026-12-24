import BabylogCore
import BabylogWatchCore
import Foundation
import SwiftUI

/// Where the Watch app, its widgets, and its Siri intents keep the one ``WatchPersistedState`` they share.
enum WatchStorage {
    static var stateURL: URL {
        let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroup) ?? .applicationSupportDirectory
        return folder.appending(path: "watch-state.plist")
    }
}

/// A place a link or widget tap opens. Every route only shows something, so opening one never writes an Entry.
enum WatchAppRoute: Hashable {
    case home
    case timers
    /// Falls back to the timers list when this timer has ended, so the tap never reaches a newer timer.
    case timer(EntryID)
    /// Opens the timer of the kind instead when one runs.
    case editor(QuickAction)

    init(_ target: WatchWidgetTapTarget) {
        switch target {
        case .app: self = .home
        case .timerList: self = .timers
        case .timerControls(let id): self = .timer(id)
        case .editor(let action): self = .editor(action)
        }
    }

    init?(url: URL) {
        guard url.scheme == AppConfig.urlScheme else { return nil }
        switch url.host() {
        case "home":
            self = .home
        case "timers":
            self = .timers
        case "timer":
            guard let id = url.pathComponents.dropFirst().first, !id.isEmpty else {
                self = .timers
                return
            }
            self = .timer(EntryID(rawValue: id))
        case "editor":
            guard let key = url.pathComponents.dropFirst().first, let action = QuickAction(storageKey: key) else { return nil }
            self = .editor(action)
        default:
            return nil
        }
    }

    var url: URL {
        var components = URLComponents()
        components.scheme = AppConfig.urlScheme
        switch self {
        case .home:
            components.host = "home"
        case .timers:
            components.host = "timers"
        case .timer(let id):
            components.host = "timer"
            components.path = "/\(id.rawValue)"
        case .editor(let action):
            components.host = "editor"
            components.path = "/\(action.storageKey)"
        }
        return components.url ?? URL(filePath: "/")
    }
}

extension WatchCustomCategory {
    var style: KindStyle {
        .custom(name, mode: mode, iconSymbol: iconSymbol, colorName: colorName)
    }
}

extension WatchTimerSummary {
    func style(in family: WatchFamilyState?) -> KindStyle {
        if let id = customCategoryID, let category = family?.category(id) { return category.style }
        guard let name = customCategoryName else { return kind.style }
        return .custom(name, mode: .timed, iconSymbol: nil, colorName: nil)
    }

    var countingFrom: Date? {
        currentRunStartedAt.map { $0.addingTimeInterval(-elapsedBeforeCurrentRun) }
    }

    var sideTitle: LocalizedStringResource? {
        activeBreast?.title ?? activePumpingBreast?.title
    }
}

extension WatchFamilyState {
    var categoryTints: [QuickAction: Color] {
        Dictionary(uniqueKeysWithValues: categories.map { (QuickAction.custom($0.id), $0.style.tint) })
    }

    func style(for action: QuickAction) -> KindStyle {
        switch action {
        case .custom(let id):
            return category(id)?.style ?? EntryKind.custom.style
        case .dose(let id):
            guard let medication = medication(id) else { return EntryKind.dose.style }
            return .dose(medication.name, symbol: nil, unit: medication.unit)
        case .breastfeed, .bottle, .diaper, .pumping, .sleep, .measurement, .note:
            return action.kind.style
        }
    }
}

extension WatchTimerSummary {
    /// The elapsed time, redrawn by the system from timestamps so it keeps counting without waking the app.
    var elapsedText: Text {
        guard let start = countingFrom else {
            let elapsed = elapsedBeforeCurrentRun
            return Text(Duration.seconds(elapsed).formatted(.time(pattern: elapsed >= 3600 ? .hourMinuteSecond : .minuteSecond)))
        }
        return Text(start, style: .timer)
    }
}

/// A timer's ``WatchTimerSummary/elapsedText`` as a view.
struct WatchElapsedText: View {
    let timer: WatchTimerSummary

    var body: some View {
        timer.elapsedText
    }
}
