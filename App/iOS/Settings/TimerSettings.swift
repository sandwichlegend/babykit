import BabylogCore
import SwiftUI

struct TimerSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let limits = model.read(nil) { try model.store.family(model.familyID) }?.settings.timerLimits ?? TimerLimits()
        let canEdit = model.permissions.canEditFamilySetup
        Section {
            if canEdit {
                LimitPicker(title: "Each Side", limit: limits.side, choices: [15, 20, 30, 45, 60, 90].map(minutes)) {
                    save(\.side, $0)
                }
                LimitPicker(title: "Pumping", limit: limits.pumping, choices: [20, 30, 40, 60, 90].map(minutes)) {
                    save(\.pumping, $0)
                }
                LimitPicker(title: "Sleep", limit: limits.sleep, choices: [2, 3, 4, 6, 8, 12].map { minutes($0 * 60) }) {
                    save(\.sleep, $0)
                }
            } else {
                LabeledContent("Each Side", value: limits.side.limitTitle)
                LabeledContent("Pumping", value: limits.pumping.limitTitle)
                LabeledContent("Sleep", value: limits.sleep.limitTitle)
            }
        } header: {
            Text("Timer limits")
        } footer: {
            if canEdit {
                Text("When a timer runs past its limit, BabyKit asks whether you forgot to stop it. Timers never stop on their own.")
            } else {
                Text("When a timer runs past its limit, BabyKit asks whether you forgot to stop it. Only a Parent can change Timer limits.")
            }
        }
    }

    private func minutes(_ count: Int) -> Duration {
        .seconds(count * 60)
    }

    private func save(_ limit: WritableKeyPath<TimerLimits, Duration?>, _ value: Duration?) {
        model.attempt {
            try model.store.updateFamily(model.familyID) { $0.settings.timerLimits[keyPath: limit] = value }
        }
    }
}

extension Duration? {
    fileprivate var limitTitle: String {
        map { $0.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) } ?? String(localized: "No limit")
    }
}

private struct LimitPicker: View {
    let title: LocalizedStringResource
    let limit: Duration?
    let choices: [Duration]
    let save: (Duration?) -> Void

    var body: some View {
        let options = limit.map { choices.contains($0) ? choices : (choices + [$0]).sorted() } ?? choices
        Picker(selection: Binding(get: { limit }, set: { save($0) })) {
            Text("No limit").tag(Duration?.none)
            ForEach(options, id: \.self) { option in
                Text(Duration?.some(option).limitTitle).tag(Duration?.some(option))
            }
        } label: {
            Text(title)
        }
    }
}
