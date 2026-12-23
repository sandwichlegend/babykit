import BabylogCore
import Foundation

struct EditDiffLine: Hashable, Identifiable {
    let label: String
    let before: String
    let after: String

    var id: String { label }
}

extension AppModel {
    /// "Just now" for the last minute, then "2 hr. ago", "yesterday", and so on.
    func editedTime(_ change: EditChange) -> String {
        let now = store.now
        if now.timeIntervalSince(change.editedAt) < 60 { return String(localized: "Just now") }
        return now.formatted(Date.AnchoredRelativeFormatStyle(anchor: change.editedAt, presentation: .named, unitsStyle: .abbreviated))
    }

    func editor(of change: EditChange) -> String {
        name(of: change.editedBy, fallback: change.editedByName)
    }

    /// What the change was made to, such as "Bottle feed · Robin · 3:00 PM" or "Vitamin D · Default dose".
    func targetSummary(of change: EditChange) -> String {
        let babies = babies
        func babyName(_ id: BabyID) -> String? {
            babies.count > 1 ? babies.first { $0.id == id }?.name : nil
        }
        switch change.target {
        case .entry(let id):
            guard let entry = read(nil, { try store.entry(id) }) else { return String(localized: "An Entry") }
            return [entryTitle(entry.payload), babyName(entry.babyID), compactTime(entry.startedAt)].compactMap(\.self).joined(separator: " · ")
        case .medication(let id):
            return medication(id)?.name ?? String(localized: "A Medication")
        case .defaultDose(let medicationID, let babyID):
            let name = medication(medicationID)?.name ?? String(localized: "A Medication")
            let dose = babyName(babyID).map { String(localized: "Default dose for \($0)") } ?? String(localized: "Default dose")
            return "\(name) · \(dose)"
        }
    }

    func diffLines(of change: EditChange) -> [EditDiffLine] {
        let context = EditContext(model: self, change: change)
        return change.diffs.map { diff in
            EditDiffLine(
                label: context.label(of: diff.key),
                before: context.text(of: diff.before, for: diff.key, version: .before, in: change),
                after: context.text(of: diff.after, for: diff.key, version: .after, in: change)
            )
        }
    }

    /// A time today reads as "3:00 PM"; any other day as "Mar 8, 3:00 PM".
    func compactTime(_ date: Date) -> String {
        if Calendar.current.isDate(date, inSameDayAs: store.now) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    private func entryTitle(_ payload: EntryPayload) -> String {
        switch payload {
        case .custom(let custom): customCategory(custom.categoryID)?.name ?? String(localized: payload.kind.style.title)
        case .dose(let dose): medication(dose.medicationID)?.name ?? String(localized: payload.kind.style.title)
        default: String(localized: payload.kind.style.title)
        }
    }
}

@MainActor
private struct EditContext {
    enum Version { case before, after }

    let model: AppModel
    let entry: Entry?
    let medication: Medication?
    let category: CustomCategory?

    init(model: AppModel, change: EditChange) {
        self.model = model
        switch change.target {
        case .entry(let id):
            entry = model.read(nil) { try model.store.entry(id) }
            switch entry?.payload {
            case .dose(let dose): medication = model.medication(dose.medicationID)
            default: medication = nil
            }
            if case .custom(let custom) = entry?.payload {
                category = model.customCategory(custom.categoryID)
            } else {
                category = nil
            }
        case .medication(let id), .defaultDose(let id, _):
            entry = nil
            medication = model.medication(id)
            category = nil
        }
    }

    func label(of key: FieldKey) -> String {
        switch key {
        case .notes: String(localized: "Notes")
        case .startedAt: startsSpan ? String(localized: "Start") : String(localized: "Time")
        case .endedAt: String(localized: "End")
        case .sides: String(localized: "Sides")
        case .diaperContents, .bottleContents: String(localized: "Contents")
        case .bottleAmount, .doseAmount: String(localized: "Amount")
        case .bottleStart: String(localized: "Feed start")
        case .bottleEnd: String(localized: "Feed end")
        case .pumpedLeft: String(localized: "Left amount")
        case .pumpedRight: String(localized: "Right amount")
        case .pumpedBoth: String(localized: "Both sides amount")
        case .sleepLocation: String(localized: "Location")
        case .measurementKind: String(localized: "Measurement")
        case .measurementValue: measurementKind.map { String(localized: $0.title) } ?? String(localized: "Value")
        case .customCategoryID: String(localized: "Category")
        case .customMode: String(localized: "Timing")
        case .customValue: String(localized: "Value")
        case .medicationID: String(localized: "Medication")
        case .name: String(localized: "Name")
        case .unit: String(localized: "Unit")
        case .symbol: String(localized: "Icon")
        case .archivedAt: String(localized: "Status")
        case .amount: String(localized: "Default dose")
        default: key.rawValue
        }
    }

    func text(of value: FieldValue, for key: FieldKey, version: Version, in change: EditChange) -> String {
        let none = String(localized: "None")
        switch (key, value) {
        case (.archivedAt, .null): return String(localized: "Active")
        case (.archivedAt, _): return String(localized: "Archived")
        case (.symbol, .null): return String(localized: "Default")
        case (_, .null), (_, .string("")): return none
        case (.bottleAmount, .double(let ml)), (.pumpedLeft, .double(let ml)), (.pumpedRight, .double(let ml)), (.pumpedBoth, .double(let ml)):
            return model.unitSystem.formatted(Volume(milliliters: ml))
        case (.measurementValue, .double(let metric)):
            let kind = measurementKind(in: change, version: version) ?? measurementKind
            guard let kind else { return metric.formatted() }
            return model.unitSystem.formatted(BabyMeasurement(at: model.store.now, kind: kind, value: metric))
        case (.amount, .double(let amount)), (.doseAmount, .double(let amount)):
            return medication?.unit.formatted(amount) ?? amount.formatted()
        case (.customValue, .double(let number)):
            return category?.formatted(number) ?? number.formatted()
        case (.sides, .data(let data)):
            return sides(data) ?? String(localized: "Changed")
        case (.diaperContents, .string(let raw)):
            return DiaperContents(rawValue: raw).map { String(localized: $0.title) } ?? raw
        case (.bottleContents, .string(let raw)):
            return BottleContents(rawValue: raw).map { String(localized: $0.title) } ?? raw
        case (.sleepLocation, .string(let raw)):
            return SleepLocation(rawValue: raw).map { String(localized: $0.title) } ?? raw
        case (.measurementKind, .string(let raw)):
            return MeasurementKind(rawValue: raw).map { String(localized: $0.title) } ?? raw
        case (.customMode, .string(let raw)):
            switch CustomCategoryMode(rawValue: raw) {
            case .moment: return String(localized: "Single moment")
            case .timed: return String(localized: "Timed")
            case nil: return raw
            }
        case (.unit, .string(let raw)):
            return MedicationUnit(rawValue: raw)?.label ?? raw
        case (.medicationID, .string(let raw)):
            return model.medication(MedicationID(rawValue: raw))?.name ?? String(localized: "A Medication")
        case (.customCategoryID, .string(let raw)):
            return model.customCategory(CustomCategoryID(rawValue: raw))?.name ?? String(localized: "A Custom category")
        case (_, .string(let text)): return text
        case (_, .date(let date)): return model.compactTime(date)
        case (_, .double(let number)): return number.formatted()
        case (_, .int(let number)): return number.formatted()
        case (_, .bool(let flag)): return flag ? String(localized: "Yes") : String(localized: "No")
        case (_, .data): return String(localized: "Changed")
        }
    }

    /// A Sleep or a timed Custom entry starts and ends, so its `startedAt` is its Start rather than its Time.
    private var startsSpan: Bool {
        switch entry?.payload {
        case .sleep: true
        case .custom(let custom): if case .timed = custom.timing { true } else { false }
        default: false
        }
    }

    private var measurementKind: MeasurementKind? {
        if case .measurement(let measurement) = entry?.payload { measurement.kind } else { nil }
    }

    /// The Measurement kind the change itself recorded, when it changed the kind too.
    private func measurementKind(in change: EditChange, version: Version) -> MeasurementKind? {
        guard let diff = change.diffs.first(where: { $0.key == .measurementKind }) else { return nil }
        guard case .string(let raw) = version == .before ? diff.before : diff.after else { return nil }
        return MeasurementKind(rawValue: raw)
    }

    /// "Left 10 min, Right 8 min" for timed Sides, or "Left, Right" for a Moment's Sides of no length.
    private func sides(_ data: Data) -> String? {
        guard let sides = try? JSONDecoder().decode([Side<PumpingBreast>].self, from: data) else { return nil }
        if sides.isEmpty { return String(localized: "None") }
        return sides.map { side in
            let name = String(localized: side.breast.title)
            guard let end = side.end else { return String(localized: "\(name) running") }
            guard end > side.start else { return name }
            return "\(name) \(end.timeIntervalSince(side.start).minutesText)"
        }
        .joined(separator: ", ")
    }
}
