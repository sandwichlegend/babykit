import AppIntents

struct BabylogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartBreastfeedIntent(),
            phrases: [
                "Start breastfeeding in \(.applicationName)",
                "Start a breastfeed in \(.applicationName)",
                "Start the \(\.$side) side in \(.applicationName)",
                "Switch to the \(\.$side) side in \(.applicationName)",
            ],
            shortTitle: "Start Breastfeed",
            systemImageName: "heart.fill"
        )
        AppShortcut(
            intent: EndBreastfeedIntent(),
            phrases: ["End breastfeeding in \(.applicationName)", "Stop breastfeeding in \(.applicationName)"],
            shortTitle: "End Breastfeed",
            systemImageName: "heart.slash"
        )
        AppShortcut(
            intent: ToggleBreastfeedIntent(),
            phrases: [
                "Toggle breastfeeding in \(.applicationName)",
                "Start or stop breastfeeding in \(.applicationName)",
            ],
            shortTitle: "Toggle Breastfeed",
            systemImageName: "heart.circle"
        )
        AppShortcut(
            intent: LogDiaperChangeIntent(),
            phrases: [
                "Log a diaper in \(.applicationName)",
                "Log a \(\.$contents) diaper in \(.applicationName)",
            ],
            shortTitle: "Log Diaper",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: LogBottleFeedIntent(),
            phrases: [
                "Log a bottle in \(.applicationName)",
                "Log a bottle feed in \(.applicationName)",
                "Repeat the \(\.$repeating) bottle in \(.applicationName)",
                "Log the \(\.$repeating) bottle in \(.applicationName)",
            ],
            shortTitle: "Log Bottle",
            systemImageName: "waterbottle.fill"
        )
        AppShortcut(
            intent: LogDoseIntent(),
            phrases: ["Log a dose in \(.applicationName)", "Log medicine in \(.applicationName)"],
            shortTitle: "Log Dose",
            systemImageName: "pills.fill"
        )
        AppShortcut(
            intent: StartSleepIntent(),
            phrases: ["Start sleep in \(.applicationName)", "Baby fell asleep in \(.applicationName)"],
            shortTitle: "Start Sleep",
            systemImageName: "moon.zzz.fill"
        )
        AppShortcut(
            intent: EndSleepIntent(),
            phrases: ["End sleep in \(.applicationName)", "Baby woke up in \(.applicationName)"],
            shortTitle: "End Sleep",
            systemImageName: "sun.max.fill"
        )
        AppShortcut(
            intent: ToggleSleepIntent(),
            phrases: ["Toggle sleep in \(.applicationName)", "Start or stop sleep in \(.applicationName)"],
            shortTitle: "Toggle Sleep",
            systemImageName: "moon.circle"
        )
        AppShortcut(
            intent: TogglePumpingIntent(),
            phrases: ["Toggle pumping in \(.applicationName)", "Start or stop pumping in \(.applicationName)"],
            shortTitle: "Toggle Pumping",
            systemImageName: "humidity"
        )
    }
}
