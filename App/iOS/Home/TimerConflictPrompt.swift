import BabylogCore
import SwiftUI

/// A timer that didn't start or continue because one of its kind already runs for the Baby.
struct TimerConflict {
    enum Start {
        case new(EntryPayload, notes: String)
        /// Continues an ended Breastfeed or Pumping session on a Side.
        case continuing(EntryID, on: QuickSide)
    }

    let running: Entry
    let start: Start
}

enum TimerStartOutcome {
    case started(Entry)
    case conflict(TimerConflict)
}

extension AppModel {
    /// Seeded Simulator launches skip the system prompt so UI tests never meet it.
    private func requestTimerAlerts() {
        if SampleSeeding.launchSeed == nil { TimerCoordinator.requestPermission() }
    }

    /// Starts a timer for the Baby, or hands back the running one of its kind for the Member to settle.
    func startTimer(_ payload: EntryPayload, for babyID: BabyID, notes: String = "") throws -> TimerStartOutcome {
        requestTimerAlerts()
        switch try store.startTimer(payload, for: babyID, notes: notes) {
        case .started(let entry):
            play(.timerStarted)
            return .started(entry)
        case .alreadyRunning(let running):
            play(.warning)
            return .conflict(TimerConflict(running: running, start: .new(payload, notes: notes)))
        }
    }

    /// Continues an ended Breastfeed or Pumping session on `side`, or hands back the running one of its kind for the Member to settle.
    func continueTimer(_ id: EntryID, on side: QuickSide) throws -> TimerStartOutcome {
        requestTimerAlerts()
        switch try store.continueTimer(id, on: side) {
        case .started(let entry):
            play(.timerStarted)
            return .started(entry)
        case .alreadyRunning(let running):
            play(.warning)
            return .conflict(TimerConflict(running: running, start: .continuing(id, on: side)))
        }
    }

    func perform(_ command: TimerCommand, on entryID: EntryID) throws {
        try store.perform(command, on: entryID)
        play(Haptic(command))
    }
}

extension View {
    func timerConflictPrompt(_ conflict: Binding<TimerConflict?>, for babyID: BabyID, started: @escaping (Entry) -> Void) -> some View {
        modifier(TimerConflictPrompt(conflict: conflict, babyID: babyID, started: started))
    }
}

private struct TimerConflictPrompt: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var conflict: TimerConflict?
    let babyID: BabyID
    let started: (Entry) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            title,
            isPresented: Binding { conflict != nil } set: { if !$0 { conflict = nil } },
            titleVisibility: .visible,
            presenting: conflict
        ) { conflict in
            Button(conflict.endTitle) {
                var start: TimerStart?
                model.attempt {
                    start = try model.store.transaction {
                        try model.store.perform(.end, on: conflict.running.id)
                        return switch conflict.start {
                        case .new(let payload, let notes): try model.store.startTimer(payload, for: babyID, notes: notes)
                        case .continuing(let id, let side): try model.store.continueTimer(id, on: side)
                        }
                    }
                }
                if case .started(let entry) = start {
                    model.play(.timerStarted)
                    started(entry)
                }
            }
            Button("Keep it running", role: .cancel) {}
        }
    }

    private var title: Text {
        guard let conflict else { return Text("") }
        return Text("A \(model.title(of: conflict.running.payload)) is already running")
    }
}

extension TimerConflict {
    fileprivate var endTitle: LocalizedStringResource {
        switch start {
        case .new: "End it and start a new one"
        case .continuing: "End it and continue this one"
        }
    }
}
