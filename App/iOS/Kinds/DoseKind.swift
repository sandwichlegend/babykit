import BabylogCore
import SwiftUI

extension EntryKindDescriptor {
    static let dose = EntryKindDescriptor(.dose)
}

extension AppModel {
    var medications: [Medication] {
        read([]) { try store.medications(in: familyID) }
    }

    func medication(_ id: MedicationID) -> Medication? {
        read(nil) { try store.medication(id) }
    }
}

struct DoseRow: View {
    @Environment(AppModel.self) private var model
    let entry: Entry
    let dose: Dose

    var body: some View {
        let medication = model.medication(dose.medicationID)
        EntryRowLayout(entry: entry, title: medication.map { Text($0.name) }, style: medication?.style) {
            if let medication, let amount = dose.amount {
                Text(medication.unit.formatted(amount))
            }
        }
    }
}

struct LastGivenText: View {
    @Environment(AppModel.self) private var model
    let dose: Entry

    var body: some View {
        TimelineView(.everyMinute) { _ in
            Self.text(dose, by: model.name(of: dose.loggedBy), now: model.store.now)
        }
    }

    static func text(_ dose: Entry, by member: String, now: Date) -> Text {
        let elapsed = now.timeIntervalSince(dose.startedAt)
        guard elapsed >= 60 else { return Text("Just now · \(member)") }
        let ago = Duration.seconds(elapsed).formatted(
            .units(allowed: [.days, .hours, .minutes], width: .narrow, maximumUnitCount: 2, fractionalPart: .hide(rounded: .down))
        )
        return Text("\(ago) ago · \(member)")
    }
}
