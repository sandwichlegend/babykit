import BabylogCore
import OSLog
import UserNotifications
import WidgetKit

@MainActor
final class TimerCoordinator: NSObject, UNUserNotificationCenterDelegate {
    static let shared = TimerCoordinator(store: .shared)

    private let store: BabyLog
    private let defaults: UserDefaults
    private let center = UNUserNotificationCenter.current()
    private let logger = Logger(subsystem: AppConfig.logSubsystem, category: "timers")
    private var categories: Set<UNNotificationCategory> = []
    private var lastRefresh: Task<Void, Never>?
    private var stoppedExpiryTask: Task<Void, Never>?

    private static let idPrefix = "checkIn:"
    private static let endedAction = "checkIn.ended"
    private static let stillGoingAction = "checkIn.stillGoing"

    init(store: BabyLog, defaults: UserDefaults = AppGroup.defaults) {
        self.store = store
        self.defaults = defaults
        super.init()
        center.delegate = self
    }

    func run() async {
        let changes = store.changes()
        await refresh()
        for await _ in changes {
            await refresh()
        }
    }

    static func requestPermission() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
    }

    /// Brings everything outside the app up to date with the store. Shortcuts actions await it,
    /// because the system may suspend the app as soon as an action returns.
    func refresh() async {
        let previous = lastRefresh
        let task = Task {
            await previous?.value
            do {
                try await BackgroundSync.prepareHandler?()
            } catch {
                stoppedExpiryTask?.cancel()
                stoppedExpiryTask = nil
                WidgetCenter.shared.reloadAllTimelines()
                ControlCenter.shared.reloadAllControls()
                await clearCheckIns()
                await TimerActivities.endAll()
                return
            }
            store.pruneExpiredStoppedTimers()
            WidgetCenter.shared.reloadAllTimelines()
            ControlCenter.shared.reloadAllControls()
            await rescheduleCheckIns()
            await TimerActivities.sync(with: store)
            scheduleStoppedTimerExpiry()
        }
        lastRefresh = task
        await task.value
    }

    private func scheduleStoppedTimerExpiry() {
        stoppedExpiryTask?.cancel()
        guard let nextExpiry = store.nextStoppedTimerExpiry() else {
            stoppedExpiryTask = nil
            return
        }
        let delay = max(0, nextExpiry.timeIntervalSince(store.now)) + 0.1
        stoppedExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            await self.refresh()
        }
    }

    private func rescheduleCheckIns() async {
        let checkIns: [CheckIn]
        do {
            checkIns = try store.families().flatMap { try store.checkIns(in: $0.id) }
        } catch {
            logger.error("Could not read check-ins: \(error)")
            return
        }
        await rescheduleCheckIns(checkIns)
    }

    private func clearCheckIns() async {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.idPrefix) }
        let delivered = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(Self.idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        center.removeDeliveredNotifications(withIdentifiers: delivered)
        var schedule = CheckInSchedule.load(from: defaults)
        let before = schedule
        schedule.clearPending(pending.map(Self.checkInID))
        if schedule != before { schedule.save(to: defaults) }
    }

    private func rescheduleCheckIns(_ checkIns: [CheckIn]) async {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.idPrefix) }
        let delivered = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(Self.idPrefix) }
        let status = await center.notificationSettings().authorizationStatus
        let authorized = [.authorized, .provisional, .ephemeral].contains(status)

        var schedule = CheckInSchedule.load(from: defaults)
        let before = schedule
        let plan = schedule.reconcile(
            checkIns: checkIns,
            pendingIDs: pending.map(Self.checkInID),
            deliveredIDs: delivered.map(Self.checkInID),
            authorized: authorized
        )
        center.removePendingNotificationRequests(withIdentifiers: plan.removePending.map { Self.idPrefix + $0 })
        center.removeDeliveredNotifications(withIdentifiers: plan.removeDelivered.map { Self.idPrefix + $0 })

        guard authorized else {
            if schedule != before { schedule.save(to: defaults) }
            return
        }

        let newCategories = categories.union(checkIns.map(Self.category))
        if newCategories != categories {
            categories = newCategories
            center.setNotificationCategories(categories)
        }
        for checkIn in plan.schedule {
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, checkIn.due.timeIntervalSince(store.now)),
                repeats: false
            )
            let request = UNNotificationRequest(identifier: Self.idPrefix + checkIn.id, content: content(for: checkIn), trigger: trigger)
            do {
                try await center.add(request)
                schedule.markScheduled(checkIn)
            } catch {
                logger.error("Could not schedule a check-in: \(error)")
            }
        }
        if schedule != before { schedule.save(to: defaults) }
    }

    private static func checkInID(from notificationID: String) -> String {
        String(notificationID.dropFirst(idPrefix.count))
    }

    private func content(for checkIn: CheckIn) -> UNMutableNotificationContent {
        let baby = (try? store.baby(checkIn.babyID))?.name ?? String(localized: "your Baby")
        let limit = checkIn.limit.formatted(.units(allowed: [.hours, .minutes], width: .wide))
        let content = UNMutableNotificationContent()
        switch checkIn.timerKind {
        case .side:
            content.title = String(localized: "Is \(baby) still feeding?")
            let breast = String(localized: (checkIn.breast ?? .left).title)
            content.body = String(localized: "The \(breast) Side has been running for \(limit).")
        case .pumping:
            content.title = String(localized: "Still pumping?")
            content.body = String(localized: "Pumping has been running for \(limit).")
        case .sleep:
            content.title = String(localized: "Is \(baby) still asleep?")
            content.body = String(localized: "The Sleep timer has been running for \(limit).")
        case .custom:
            content.title = String(localized: "Is \(baby)'s timer still going?")
            content.body = String(localized: "It has been running for \(limit).")
        }
        content.sound = .default
        content.categoryIdentifier = Self.categoryID(for: checkIn)
        content.userInfo = [
            "entryID": checkIn.entryID.rawValue,
            "since": checkIn.since.timeIntervalSinceReferenceDate,
            "endedAgo": checkIn.endedAgo.timeInterval,
        ]
        return content
    }

    /// The "ended X ago" button's title names X, and a category's buttons are fixed, so each X gets a category.
    private static func categoryID(for checkIn: CheckIn) -> String {
        "checkIn.\(Int(checkIn.endedAgo.timeInterval / 60))"
    }

    private static func category(for checkIn: CheckIn) -> UNNotificationCategory {
        let ago = checkIn.endedAgo.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return UNNotificationCategory(
            identifier: categoryID(for: checkIn),
            actions: [
                UNNotificationAction(identifier: endedAction, title: String(localized: "Ended \(ago) ago")),
                UNNotificationAction(identifier: stillGoingAction, title: String(localized: "Still going")),
            ],
            intentIdentifiers: []
        )
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let entryID = info["entryID"] as? String,
              let since = info["since"] as? TimeInterval,
              let endedAgo = info["endedAgo"] as? TimeInterval
        else { return }
        let answer: CheckInAnswer
        switch response.actionIdentifier {
        case Self.endedAction: answer = .endedAgo(.seconds(endedAgo))
        case Self.stillGoingAction: answer = .stillGoing
        default: return
        }
        await self.answer(answer, entryID: EntryID(rawValue: entryID), since: Date(timeIntervalSinceReferenceDate: since))
    }

    private func answer(_ answer: CheckInAnswer, entryID: EntryID, since: Date) async {
        do {
            try await BackgroundSync.prepareHandler?()
            try store.answer(answer, toCheckInFor: entryID, since: since)
        } catch is CancellationError {
            return
        } catch {
            logger.error("Could not answer a check-in: \(error)")
        }
        await refresh()
        await BackgroundSync.flush()
    }
}
