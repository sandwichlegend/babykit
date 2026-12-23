import BabylogCore
import SwiftUI

extension EntryKindDescriptor {
    static let custom = EntryKindDescriptor(.custom)
}

extension AppModel {
    var customCategories: [CustomCategory] {
        read([]) { try store.customCategories(in: familyID) }
    }

    func customCategory(_ id: CustomCategoryID) -> CustomCategory? {
        read(nil) { try store.customCategory(id) }
    }

    func title(of payload: EntryPayload) -> Text {
        switch payload {
        case .custom(let custom): customCategory(custom.categoryID).map { Text($0.name) } ?? Text(payload.kind.descriptor.title)
        case .dose(let dose): medication(dose.medicationID).map { Text($0.name) } ?? Text(payload.kind.descriptor.title)
        default: Text(payload.kind.descriptor.title)
        }
    }
}

struct CustomRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.homeRowContext) private var rowContext
    let entry: Entry
    let custom: CustomEntry

    var body: some View {
        let category = rowContext.customCategories[custom.categoryID] ?? model.customCategory(custom.categoryID)
        EntryRowLayout(entry: entry, title: category.map { Text($0.name) }) {
            HStack(spacing: 6) {
                if let value = custom.value, let category {
                    Text(category.formatted(value))
                }
                switch custom.timing {
                case .moment:
                    EmptyView()
                case .timed(let start, let end?):
                    Text(Duration.seconds(end.timeIntervalSince(start)), format: .units(allowed: [.hours, .minutes], width: .abbreviated))
                case .timed(let start, nil):
                    TimelineView(.periodic(from: start, by: 1)) { _ in
                        let elapsed = Duration.seconds(max(0, model.store.now.timeIntervalSince(start)))
                        let allowed: Set<Duration.UnitsFormatStyle.Unit> = [.hours, .minutes, .seconds]
                        Text("Started \(elapsed.formatted(.units(allowed: allowed, width: .abbreviated, maximumUnitCount: 2, fractionalPart: .hide(rounded: .down)))) ago")
                    }
                }
            }
        }
    }
}

struct CustomCategoryEditorScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private let existing: CustomCategory?
    @State private var name: String
    @State private var mode: CustomCategoryMode
    @State private var tracksNumber: Bool
    @State private var unit: String
    @State private var limitMinutes: Int?

    init(editing category: CustomCategory? = nil) {
        existing = category
        _name = State(initialValue: category?.name ?? "")
        _mode = State(initialValue: category?.mode ?? .moment)
        _tracksNumber = State(initialValue: category?.tracksNumber ?? false)
        _unit = State(initialValue: category?.unit ?? "")
        _limitMinutes = State(initialValue: category?.timerLimit.map { Int($0.timeInterval / 60) })
    }

    var body: some View {
        NavigationStack {
            Form {
                OutfitRows {
                    Section {
                        TextField("Name", text: $name, prompt: Text("Tummy time, medicine, temperature…"))
                            .accessibilityIdentifier("field.name")
                        Picker("Kind", selection: $mode) {
                            Text("Single moment").tag(CustomCategoryMode.moment)
                            Text("Timed").tag(CustomCategoryMode.timed)
                        }
                        .pickerStyle(.segmented)
                        .disabled(existing != nil)
                    } footer: {
                        if existing == nil {
                            Text("A single moment is logged at one time, like a dose of medicine. Timed runs a timer, like tummy time.")
                        }
                    }
                    Section {
                        Toggle("Record a number", isOn: $tracksNumber)
                        if tracksNumber {
                            TextField("Unit", text: $unit, prompt: Text("ml, °C, drops…"))
                                .accessibilityIdentifier("field.unit")
                        }
                    }
                    if mode == .timed {
                        Section {
                            Toggle("Timer limit", isOn: Binding(
                                get: { limitMinutes != nil },
                                set: { limitMinutes = $0 ? 30 : nil }
                            ))
                            if let minutes = limitMinutes {
                                Stepper(value: Binding(get: { minutes }, set: { limitMinutes = $0 }), in: 5...720, step: 5) {
                                    Text("\(minutes) min")
                                }
                            }
                        } footer: {
                            Text("BabyKit checks in when a timer runs past its limit. Off means no limit.")
                        }
                    }
                }
            }
            .outfitList(.settings)
            .navigationTitle(existing == nil ? Text("New Custom Category") : Text("Edit Custom Category"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func save() {
        let name = name.trimmingCharacters(in: .whitespaces)
        let limit = limitMinutes.map { Duration.seconds($0 * 60) }
        let saved = model.attempt {
            if let existing {
                try model.store.updateCustomCategory(existing.id) {
                    $0.name = name
                    $0.tracksNumber = tracksNumber
                    $0.unit = unit
                    $0.timerLimit = limit
                }
            } else {
                let category = try model.store.createCustomCategory(
                    in: model.familyID, name: name, mode: mode, tracksNumber: tracksNumber, unit: unit, timerLimit: limit
                )
                model.quickActions.add(.custom(category.id))
            }
        }
        if saved { dismiss() }
    }
}
