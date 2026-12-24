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
        EntryRowLayout(entry: entry, style: category?.style) {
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
    @State private var iconSymbol: String?
    @State private var color: CategoryColor

    private static let suggestedIcons = [
        "teddybear", "figure.play", "bathtub", "bubbles.and.sparkles", "medical.thermometer", "fork.knife", "carrot",
        "cup.and.saucer", "stroller", "sun.max", "leaf", "book", "music.note", "moon.stars", "heart", "sparkles",
        "star", "car", "cross.case",
    ]

    init(editing category: CustomCategory? = nil) {
        existing = category
        _name = State(initialValue: category?.name ?? "")
        _mode = State(initialValue: category?.mode ?? .moment)
        _tracksNumber = State(initialValue: category?.tracksNumber ?? false)
        _unit = State(initialValue: category?.unit ?? "")
        _limitMinutes = State(initialValue: category?.timerLimit.map { Int($0.timeInterval / 60) })
        _iconSymbol = State(initialValue: category?.iconSymbol)
        _color = State(initialValue: category?.colorName.flatMap(CategoryColor.init(rawValue:)) ?? .brown)
    }

    private var storedColorName: String? {
        color == .brown ? nil : color.rawValue
    }

    private var style: KindStyle {
        KindStyle.custom(name, mode: mode, iconSymbol: iconSymbol, colorName: storedColorName)
    }

    private var defaultStyle: KindStyle {
        KindStyle.custom(name, mode: mode, iconSymbol: nil, colorName: storedColorName)
    }

    private var hasCustomAppearance: Bool {
        iconSymbol != nil || color != .brown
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
                    appearanceSection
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

    private var appearanceSection: some View {
        Section {
            iconRow
            colorRow
            if hasCustomAppearance {
                Button("Reset to Default") {
                    iconSymbol = nil
                    color = .brown
                }
                .accessibilityIdentifier("customCategory.resetAppearance")
            }
        }
    }

    private var iconRow: some View {
        NavigationLink {
            SymbolIconPicker(
                symbol: $iconSymbol,
                defaultStyle: defaultStyle,
                suggested: Self.suggestedIcons,
                identifierPrefix: "customCategoryIcon"
            )
        } label: {
            LabeledContent("Icon") {
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 24)
            }
        }
        .accessibilityValue(iconSymbol.map { Text($0.replacing(".", with: " ")) } ?? Text("Default"))
        .accessibilityIdentifier("customCategory.icon")
    }

    private var colorRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Color")
                Spacer()
                Text(color.label)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
                ForEach(CategoryColor.allCases, id: \.self, content: colorSwatch)
            }
        }
        .padding(.vertical, 4)
    }

    private func colorSwatch(_ option: CategoryColor) -> some View {
        let isSelected = option == color
        return Button {
            color = option
        } label: {
            Circle()
                .fill(option.tint)
                .overlay { Circle().strokeBorder(.separator, lineWidth: 0.5) }
                .padding(4)
                .overlay {
                    if isSelected {
                        Circle().strokeBorder(option.tint, lineWidth: 2.5)
                    }
                }
                .frame(width: 36, height: 36)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(option.label))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("customCategory.color.\(option.rawValue)")
    }

    private func save() {
        let name = name.trimmingCharacters(in: .whitespaces)
        let limit = limitMinutes.map { Duration.seconds($0 * 60) }
        let colorName = storedColorName
        let saved = model.attempt {
            if let existing {
                try model.store.updateCustomCategory(existing.id) {
                    $0.name = name
                    $0.tracksNumber = tracksNumber
                    $0.unit = unit
                    $0.timerLimit = limit
                    $0.iconSymbol = iconSymbol
                    $0.colorName = colorName
                }
            } else {
                let category = try model.store.createCustomCategory(
                    in: model.familyID,
                    name: name,
                    mode: mode,
                    tracksNumber: tracksNumber,
                    unit: unit,
                    timerLimit: limit,
                    iconSymbol: iconSymbol,
                    colorName: colorName
                )
                model.quickActions.add(.custom(category.id))
            }
        }
        if saved { dismiss() }
    }
}
