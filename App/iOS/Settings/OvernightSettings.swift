import BabylogCore
import SwiftUI

struct OvernightSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar

    var body: some View {
        let canEdit = model.permissions.canEditFamilySetup
        Section {
            if canEdit {
                OvernightFields()
            } else {
                let overnight = model.familyOvernight
                LabeledContent("Starts", value: overnight.start.formatted(on: model.store.now, in: calendar))
                LabeledContent("Ends", value: overnight.end.formatted(on: model.store.now, in: calendar))
            }
        } header: {
            Text("Overnight")
        } footer: {
            if canEdit {
                Text("Applies to every Member in this Family. Drives Nap vs. Night sleep labels and Overnight Goals.")
            } else {
                Text("Applies to every Member in this Family. Drives Nap vs. Night sleep labels and Overnight Goals. Only a Parent can change Overnight hours.")
            }
        }
    }
}

/// The Family's Overnight hours on their own, for a screen that needs them without the rest of Settings.
struct OvernightEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                OutfitRows {
                    Section {
                        OvernightFields()
                    } footer: {
                        Text("Applies to every Member in this Family. Drives Nap vs. Night sleep labels and Overnight Goals.")
                    }
                }
            }
            .outfitList(.settings)
            .navigationTitle("Overnight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// Saves each change straight to the Family, like the other Family settings.
private struct OvernightFields: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @State private var rejectedSameTimeCount = 0

    var body: some View {
        DateField("Starts", selection: binding(\.start), displayedComponents: .hourAndMinute)
            .accessibilityIdentifier("settings.overnight.start")
        DateField("Ends", selection: binding(\.end), displayedComponents: .hourAndMinute)
            .accessibilityIdentifier("settings.overnight.end")
        if rejectedSameTimeCount > 0 {
            Text("Overnight can't start and end at the same time.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // Any one day works, since only the clock time is kept.
    private func binding(_ edge: WritableKeyPath<OvernightWindow, ClockTime>) -> Binding<Date> {
        let overnight = model.familyOvernight
        let day = model.store.now
        return Binding {
            overnight[keyPath: edge].date(on: day, in: calendar)
        } set: { date in
            var changed = overnight
            changed[keyPath: edge] = ClockTime(from: date, in: calendar)
            if changed.start == changed.end {
                // Incrementing redraws the picker on every repeat pick, snapping back to the saved time.
                rejectedSameTimeCount += 1
                return
            }
            rejectedSameTimeCount = 0
            guard changed != overnight else { return }
            model.attempt {
                try model.store.updateFamily(model.familyID) { $0.settings.overnight = changed }
            }
        }
    }
}

extension ClockTime {
    /// In the reader's 12- or 24-hour style.
    func formatted(on referenceDay: Date, in calendar: Calendar) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return date(on: referenceDay, in: calendar).formatted(style)
    }
}
