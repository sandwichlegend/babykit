import BabylogCore
import BabylogWatchCore
import Foundation
import Observation
import SwiftUI
import WatchKit
import WidgetKit

enum WatchPage: Hashable {
    case timer(EntryID)
    case summary
    case action(QuickAction)
    case allActions
}

/// A screen pushed on the Watch's navigation stack.
enum WatchDestination: Hashable {
    case timers
    case timer(EntryID)
    case editor(QuickAction, Breast? = nil)
    case allActions
}

/// A choice the Watch asks for before anything is saved.
enum WatchSheet: Identifiable {
    case babyPicker
    case chooseTimer([WatchTimerSummary])
    case continueOrStartNew(WatchContinuableSummary, startNew: WatchTapOutcome, initialBreast: Breast? = nil)

    var id: String {
        switch self {
        case .babyPicker: "baby"
        case .chooseTimer(let timers): "timers-\(timers.map(\.entryID.rawValue).joined(separator: ","))"
        case .continueOrStartNew(let ended, _, _): "continue-\(ended.entryID.rawValue)"
        }
    }
}

/// The Watch app's state: the one ``WatchLocalEngine`` the app, its Siri intents, and the iPhone bridge save through.
/// After every change it redraws, reloads the widgets, and sends what's pending to the iPhone.
@MainActor
@Observable
final class WatchAppModel {
    static let shared = WatchAppModel()

    @ObservationIgnored let engine: WatchLocalEngine
    private(set) var state: WatchResolvedState
    var path: [WatchDestination] = []
    var page: WatchPage = .allActions
    var sheet: WatchSheet?
    var errorMessage: String?
    @ObservationIgnored private(set) lazy var bridge = WatchSessionBridge(model: self)
    @ObservationIgnored private var undoExpiry: Task<Void, Never>?

    private init() {
        let url = WatchStorage.stateURL
        let engine: WatchLocalEngine
        do {
            engine = try WatchLocalEngine(store: FileWatchStateStore(url: url))
        } catch {
            Self.quarantineUnreadableStore(at: url)
            engine = (try? WatchLocalEngine(store: FileWatchStateStore(url: url))) ?? WatchLocalEngine(inMemory: WatchPersistedState())
        }
        self.engine = engine
        state = engine.resolvedState(now: .now)
        page = defaultPage(for: state.selectedBaby)
    }

    private static func quarantineUnreadableStore(at url: URL) {
        let aside = url.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).plist")
        try? FileManager.default.moveItem(at: url, to: aside)
    }

    var family: WatchFamilyState? { state.family }

    var selectedBaby: WatchBaby? { state.selectedBaby }

    var timers: [WatchTimerSummary] {
        selectedBaby.map { state.activeTimers(for: $0.id) } ?? []
    }

    func verticalPages(for baby: WatchBaby?) -> [WatchPage] {
        Self.verticalPages(for: baby, in: state)
    }

    static func verticalPages(for baby: WatchBaby?, in state: WatchResolvedState) -> [WatchPage] {
        guard let baby, let family = state.family else { return [.allActions] }
        let babyTimers = state.activeTimers(for: baby.id)
        var pages: [WatchPage] = babyTimers.map { .timer($0.entryID) }
        pages.append(.summary)
        let runningKinds = Set(babyTimers.compactMap(\.timerKind))
        for item in family.favorites(for: baby.id) {
            if let kind = item.action.timerKind, runningKinds.contains(kind) {
                continue
            }
            pages.append(.action(item.action))
        }
        pages.append(.allActions)
        return pages
    }

    func defaultPage(for baby: WatchBaby?) -> WatchPage {
        verticalPages(for: baby).first ?? .allActions
    }

    func isStale(at now: Date) -> Bool {
        engine.state.lastSnapshot?.isStale(at: now) ?? state.isStale
    }

    func openFromSummary(action: QuickAction, reading: WatchCareReading) {
        if case .timer(let timer) = reading {
            showTimer(timer.entryID)
            return
        }
        if verticalPages(for: selectedBaby).contains(.action(action)) {
            page = .action(action)
        } else {
            tap(action)
        }
    }

    func showTimer(_ id: EntryID) {
        guard let timer = state.activeTimers(for: nil).first(where: { $0.entryID == id }) else {
            path = [.timers]
            return
        }
        // A link for another Baby must not change who the next quick log is for.
        guard timer.babyID == selectedBaby?.id else {
            path = [.timer(id)]
            return
        }
        path = []
        page = .timer(id)
    }

    func openTimerDetails(_ id: EntryID) {
        guard state.activeTimers(for: nil).contains(where: { $0.entryID == id }) else {
            path = [.timers]
            return
        }
        path.append(.timer(id))
    }

    func refresh(now: Date = .now) {
        let previous = timers.map(\.entryID)
        let previousPages = verticalPages(for: selectedBaby)
        let rejectedCount = state.rejectedActions.count
        let nextState = engine.resolvedState(now: now)
        let nextBaby = nextState.selectedBaby
        let nextTimers = nextBaby.map { nextState.activeTimers(for: $0.id) } ?? []
        let current = nextTimers.map(\.entryID)
        let validPages = Self.verticalPages(for: nextBaby, in: nextState)

        let nextPage: WatchPage
        if nextState.rejectedActions.count > rejectedCount {
            nextPage = validPages.first ?? .allActions
            if let newest = nextState.rejectedActions.last,
                case .rejected(let reason) = newest.deliveryState
            {
                errorMessage = "\(newest.displayTitle): \(reason.explanation)"
            }
        } else if let started = current.first(where: { !previous.contains($0) }) {
            nextPage = .timer(started)
        } else if !validPages.contains(page) {
            nextPage = validPages.first ?? .allActions
        } else {
            nextPage = page
        }

        if validPages != previousPages {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                state = nextState
                page = nextPage
            }
        } else {
            state = nextState
            if page != nextPage { page = nextPage }
        }
        scheduleUndoExpiry()
    }

    /// Shows a change everywhere: this app, the widgets, and the iPhone.
    func didChange(now: Date = .now) {
        refresh(now: now)
        WidgetCenter.shared.reloadAllTimelines()
        bridge.flush()
    }

    /// Runs one save and shows it. A failure is explained and changes nothing.
    @discardableResult
    func change<Result>(_ work: (WatchLocalEngine, Date) throws -> Result) -> Result? {
        let now = Date.now
        do {
            let result = try work(engine, now)
            didChange(now: now)
            return result
        } catch {
            errorMessage = Self.explanation(of: error)
            refresh(now: now)
            return nil
        }
    }

    func receive(_ envelope: WatchWireEnvelope) {
        change { engine, _ in
            switch envelope {
            case .snapshot(let snapshot): try engine.applySnapshot(snapshot)
            case .receipts(let receipts, let latest): try engine.applyReceipts(receipts, latestSnapshot: latest)
            case .actions: break
            }
        }
    }

    func selectBaby(_ id: BabyID) {
        guard state.selectedBabyID != id else {
            sheet = nil
            return
        }
        change { engine, _ in try engine.selectBaby(id) }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            page = defaultPage(for: selectedBaby)
        }
        sheet = nil
    }

    /// Opens what `action` needs: its editor, or the timer of its kind that already runs.
    func tap(_ action: QuickAction, initialBreast: Breast? = nil) {
        handle(engine.resolveTap(on: action, now: .now), initialBreast: initialBreast)
    }

    func endTimer(_ entryID: EntryID) {
        if change({ engine, now in try engine.endTimer(entryID, now: now) }) != nil,
            path.last == .timer(entryID)
        {
            path.removeLast()
        }
    }

    func deleteTimer(_ entryID: EntryID) {
        if change({ engine, now in try engine.deleteTimer(entryID, now: now) }) != nil {
            WKInterfaceDevice.current().play(.directionDown)
            if path.last == .timer(entryID) {
                path.removeLast()
            }
        }
    }

    func handle(_ outcome: WatchTapOutcome, initialBreast: Breast? = nil) {
        switch outcome {
        case .needsBaby:
            sheet = .babyPicker
        case .openTimerControls(let timer):
            showTimer(timer.entryID)
        case .chooseActiveTimer(let timers):
            sheet = .chooseTimer(timers)
        case .offerContinue(let ended, let startNew):
            sheet = .continueOrStartNew(ended, startNew: startNew, initialBreast: initialBreast)
        case .openEditor(let action):
            path.append(.editor(action, initialBreast))
        case .unavailable:
            errorMessage = "This was Archived or deleted on iPhone, so nothing was saved."
        }
    }

    func continueBreastfeed(_ ended: WatchContinuableSummary, on breast: Breast) {
        sheet = nil
        if change({ engine, now in try engine.continueBreastfeed(ended.entryID, on: breast, now: now) }) != nil {
            showTimer(ended.entryID)
        }
    }

    func continuePumping(_ ended: WatchContinuableSummary, on breast: PumpingBreast) {
        sheet = nil
        if change({ engine, now in try engine.continuePumping(ended.entryID, on: breast, now: now) }) != nil {
            showTimer(ended.entryID)
        }
    }

    func startNew(_ outcome: WatchTapOutcome, initialBreast: Breast? = nil) {
        sheet = nil
        handle(outcome, initialBreast: initialBreast)
    }

    func undo() {
        change { engine, now in try engine.undoLastNewEntry(now: now) }
    }

    @discardableResult
    func undoIfMatching(_ actionID: UUID) -> Bool {
        guard state.undo?.actionID == actionID else {
                return false
        }
        return change { engine, now in try engine.undoLastNewEntry(now: now) } != nil
    }

    func dismissRejected(_ actionID: UUID) {
        change { engine, _ in try engine.dismissRejected(actionID) }
    }

    private func scheduleUndoExpiry() {
        undoExpiry?.cancel()
        guard let expiresAt = state.undo?.expiresAt else { return }
        undoExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, expiresAt.timeIntervalSinceNow) + 0.1))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    /// Opens what a widget tap or link names. Shows things only: it never saves.
    func open(_ route: WatchAppRoute) {
        sheet = nil
        refresh()
        switch route {
        case .home:
            path = []
            page = defaultPage(for: selectedBaby)
        case .timers:
            path = [.timers]
        case .timer(let id):
            showTimer(id)
        case .editor(let action):
            switch engine.resolveTap(on: action, now: .now) {
            case .needsBaby:
                path = []
                sheet = .babyPicker
            case .openTimerControls(let timer):
                showTimer(timer.entryID)
            case .chooseActiveTimer:
                path = [.timers]
            case .offerContinue, .openEditor, .unavailable:
                path = [.editor(action)]
            }
        }
    }

    static func explanation(of error: any Error) -> String {
        switch error as? WatchEngineError {
        case .notSetUp?: "Open BabyKit on your iPhone to set up your Family first."
        case .noBabySelected?: "Choose a Baby first."
        case .babyUnavailable?: "This Baby is no longer in the Family. Choose a Baby first."
        case .invalid(let reason)?: reason
        case .medicationUnavailable?: "This Medication was Archived, so the Dose wasn't saved."
        case .categoryUnavailable?: "This Custom category was deleted, so nothing was saved."
        case .timerNotFound?: "This timer has already ended."
        case .notContinuable?: "This session ended more than 30 minutes ago, so it can't continue."
        case .nothingToUndo?, .undoExpired?: "It's too late to undo."
        case .permissionDenied?: "You can only delete entries you logged."
        case nil: "This couldn't be saved on your Watch."
        }
    }
}
