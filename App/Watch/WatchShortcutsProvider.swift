import AppIntents

/// The Watch's App Shortcuts, grouped to stay inside Apple's limit of 10: one per way of logging, one each for Start,
/// End, and Switch Side across every timer, and one read-only question.
struct WatchShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: WatchLogDiaperIntent(),
            phrases: [
                "Log a diaper in \(.applicationName)",
                "Log a \(\.$contents) diaper in \(.applicationName)",
            ],
            shortTitle: "Log Diaper",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: WatchLogBottleIntent(),
            phrases: [
                "Log a bottle in \(.applicationName)",
                "Log a \(\.$contents) bottle in \(.applicationName)",
            ],
            shortTitle: "Log Bottle",
            systemImageName: "waterbottle.fill"
        )
        AppShortcut(
            intent: WatchLogNoteIntent(),
            phrases: ["Add a note in \(.applicationName)", "Log a note in \(.applicationName)"],
            shortTitle: "Log Note",
            systemImageName: "note.text"
        )
        AppShortcut(
            intent: WatchLogMeasurementIntent(),
            phrases: [
                "Log a measurement in \(.applicationName)",
                "Log \(\.$kind) in \(.applicationName)",
            ],
            shortTitle: "Log Measurement",
            systemImageName: "ruler.fill"
        )
        AppShortcut(
            intent: WatchLogDoseIntent(),
            phrases: ["Log a dose in \(.applicationName)", "Log medicine in \(.applicationName)"],
            shortTitle: "Log Dose",
            systemImageName: "pills.fill"
        )
        AppShortcut(
            intent: WatchStartTimerIntent(),
            phrases: [
                "Start \(\.$type) in \(.applicationName)",
                "Start the \(\.$side) side in \(.applicationName)",
            ],
            shortTitle: "Start Timer",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: WatchEndTimerIntent(),
            phrases: ["End \(\.$type) in \(.applicationName)", "Stop \(\.$type) in \(.applicationName)"],
            shortTitle: "End Timer",
            systemImageName: "stop.fill"
        )
        AppShortcut(
            intent: WatchSwitchSideIntent(),
            phrases: [
                "Switch sides in \(.applicationName)",
                "Switch \(\.$type) sides in \(.applicationName)",
            ],
            shortTitle: "Switch Side",
            systemImageName: "arrow.left.arrow.right"
        )
        AppShortcut(
            intent: WatchLogCustomCategoryIntent(),
            phrases: ["Log a custom category in \(.applicationName)", "Log a routine in \(.applicationName)"],
            shortTitle: "Log Custom",
            systemImageName: "star.fill"
        )
        AppShortcut(
            intent: WatchAskRecentCareIntent(),
            phrases: [
                "When was the last \(\.$topic) in \(.applicationName)",
                "Ask about the last \(\.$topic) in \(.applicationName)",
            ],
            shortTitle: "Recent Care",
            systemImageName: "clock.arrow.circlepath"
        )
    }
}
