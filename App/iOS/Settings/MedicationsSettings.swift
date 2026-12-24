import BabylogCore
import SwiftUI

struct MedicationsSettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.iconStyle) private var iconStyle
    @State private var editor: EditorRequest?

    private struct EditorRequest: Identifiable {
        let id = UUID()
        let item: MedicationListItem?
        let draft: MedicationDraft
    }

    var body: some View {
        let list = model.read(nil as MedicationList?) { try model.store.medicationList(in: model.familyID) }
        Form {
            OutfitRows {
                Section {
                    ForEach(list?.current ?? []) { item in
                        row(item)
                    }
                    Button {
                        open(nil)
                    } label: {
                        Label {
                            Text("Add Medication")
                        } icon: {
                            AppIcon("ui-plus", size: 24)
                        }
                    }
                } footer: {
                    Text("Medications are shared with everyone in the Family. Each Baby has their own Default dose.")
                }
                if let archived = list?.archived, !archived.isEmpty {
                    Section {
                        ForEach(archived) { item in
                            row(item)
                        }
                    } header: {
                        Text("Archived")
                    } footer: {
                        Text("Archived Medications can't be logged, but their Doses stay in history.")
                    }
                }
            }
        }
        .outfitList(.settings)
        .navigationTitle("Medications")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editor) { request in
            MedicationEditorScreen(item: request.item, draft: request.draft)
        }
    }

    private func row(_ item: MedicationListItem) -> some View {
        Button {
            open(item)
        } label: {
            LabeledContent(item.medication.name) {
                Text(item.medication.unit.label)
            }
        }
        .tint(.primary)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if item.canDelete {
                Button(role: .destructive) {
                    model.attempt { try model.store.deleteMedication(item.id) }
                } label: {
                    Label("Delete", image: iconStyle.assetName(for: "ui-trash"))
                }
            }
            if item.canArchive {
                Button {
                    model.attempt { try model.store.archiveMedication(item.id) }
                } label: {
                    Label("Archive", image: iconStyle.assetName(for: "ui-archive"))
                }
                .tint(.orange)
            }
            if item.medication.isArchived {
                Button {
                    model.attempt { try model.store.unarchiveMedication(item.id) }
                } label: {
                    Label("Unarchive", image: iconStyle.assetName(for: "ui-archive-restore"))
                }
                .tint(.blue)
            }
        }
    }

    private func open(_ item: MedicationListItem?) {
        let draft = model.read(nil as MedicationDraft?) { try model.store.medicationDraft(editing: item?.id, in: model.familyID) }
        if let draft { editor = EditorRequest(item: item, draft: draft) }
    }
}

struct MedicationEditorScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let item: MedicationListItem?
    let onSave: ((Medication) -> Void)?
    @State private var draft: MedicationDraft
    @State private var amounts: [BabyID: String]
    @State private var confirmingDelete = false
    @State private var saveFailure: String?

    init(item: MedicationListItem?, draft: MedicationDraft, onSave: ((Medication) -> Void)? = nil) {
        self.item = item
        self.onSave = onSave
        _draft = State(initialValue: draft)
        _amounts = State(initialValue: Self.amounts(in: draft))
    }

    private static func amounts(in draft: MedicationDraft) -> [BabyID: String] {
        Dictionary(uniqueKeysWithValues: draft.defaultDoses.map {
            ($0.babyID, $0.amount?.formatted(.number.grouping(.never)) ?? "")
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                OutfitRows {
                    Section {
                        TextField("Name", text: $draft.name, prompt: Text("Tylenol, Vitamin D…"))
                        Picker("Unit", selection: $draft.unitChoice) {
                            ForEach(MedicationUnit.listed, id: \.self) { unit in
                                Text(unit.label).tag(MedicationDraft.UnitChoice.listed(unit))
                            }
                            Text("Other").tag(MedicationDraft.UnitChoice.other)
                        }
                        .disabled(draft.isUnitLocked)
                        if draft.unitChoice == .other {
                            TextField("Unit name", text: $draft.otherUnit, prompt: Text("Unit name"))
                                .disabled(draft.isUnitLocked)
                        }
                        iconRow
                    } footer: {
                        if draft.isUnitLocked {
                            Text("The unit is locked because this Medication has Doses, so their amounts keep their meaning.")
                        }
                    }
                    if !draft.defaultDoses.isEmpty {
                        defaultDoses
                    }
                    if let item {
                        recentChanges(item)
                        actions(item)
                    }
                }
            }
            .outfitList(.settings)
            .navigationTitle(item == nil ? Text("New Medication") : Text("Edit Medication"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!draft.canSave)
                }
            }
            .alert("Can't save", isPresented: Binding { saveFailure != nil } set: { if !$0 { saveFailure = nil } }, presenting: saveFailure) { _ in
                Button("OK") {}
            } message: { failure in
                Text(failure)
            }
        }
    }

    private static let suggestedIcons = [
        "pills", "pill", "cross.vial", "syringe", "bandage", "cross.case", "medical.thermometer", "eyedropper",
        "drop", "inhaler", "ivfluid.bag", "facemask", "stethoscope", "cross", "staroflife", "heart.text.square",
        "allergens", "lungs",
    ]

    private var iconRow: some View {
        let unit = draft.unit ?? .other("")
        let style = KindStyle.dose(draft.name, symbol: draft.symbol, unit: unit)
        let defaultStyle = KindStyle.dose("", symbol: nil, unit: unit)
        return NavigationLink {
            SymbolIconPicker(
                symbol: $draft.symbol,
                defaultStyle: defaultStyle,
                suggested: Self.suggestedIcons,
                identifierPrefix: "medicationIcon"
            )
        } label: {
            LabeledContent("Icon") {
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 24)
            }
        }
        .accessibilityIdentifier("medication.icon")
    }

    private var defaultDoses: some View {
        Section {
            ForEach(draft.defaultDoses) { row in
                LabeledContent {
                    HStack(spacing: 4) {
                        TextField("None", text: amountText(row.babyID))
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("medication.defaultDose.\(row.babyID.rawValue)")
                            .multilineTextAlignment(.trailing)
                        if let unit = draft.unit, !(amounts[row.babyID] ?? "").isEmpty {
                            Text(unit.label)
                                .foregroundStyle(.secondary)
                        }
                    }
                } label: {
                    switch row.title {
                    case .defaultDose: Text("Default dose")
                    case .baby(let name): Text(name)
                    }
                }
            }
        } header: {
            if draft.defaultDoses.count > 1 {
                Text("Default dose")
            }
        } footer: {
            if draft.hasInvalidDefaultDose {
                Text("A Default dose must be more than zero. Leave it empty for none.")
            } else {
                Text("Optional. Each Baby has their own, because doses depend on age and weight.")
            }
        }
    }

    /// Undoing a change reloads the editor, so it shows what the undo put back.
    @ViewBuilder
    private func recentChanges(_ item: MedicationListItem) -> some View {
        let history = model.read([]) { try model.store.editHistory(for: item.id) }
        if !history.isEmpty {
            Section {
                ForEach(history.prefix(5)) { change in
                    EditChangeRow(change: change, onUndo: {
                        if let reloaded = model.read(nil, { try model.store.medicationDraft(editing: item.id, in: model.familyID) }) {
                            draft = reloaded
                            amounts = Self.amounts(in: reloaded)
                        }
                    })
                }
            } header: {
                Text("Recent changes")
            }
        }
    }

    private func actions(_ item: MedicationListItem) -> some View {
        Section {
            if item.canArchive {
                Button("Archive Medication") {
                    change { try model.store.archiveMedication(item.id) }
                }
            }
            if item.medication.isArchived {
                Button("Unarchive Medication") {
                    change { try model.store.unarchiveMedication(item.id) }
                }
            }
            if item.canDelete {
                Button("Delete Medication", role: .destructive) {
                    confirmingDelete = true
                }
                .confirmationDialog("Delete \(item.medication.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete Medication", role: .destructive) {
                        change { try model.store.deleteMedication(item.id) }
                    }
                }
            }
        } footer: {
            if item.canArchive {
                Text("A Medication with Doses can't be deleted. Archive it to stop logging it and keep its Doses in history.")
            }
        }
    }

    private func amountText(_ babyID: BabyID) -> Binding<String> {
        Binding {
            amounts[babyID] ?? ""
        } set: { text in
            amounts[babyID] = text
            if let index = draft.defaultDoses.firstIndex(where: { $0.babyID == babyID }) {
                draft.defaultDoses[index].amount = try? Double(text, format: .number)
            }
        }
    }

    private func save() {
        do {
            let saved = try model.store.save(draft, in: model.familyID)
            if let onSave { onSave(saved) } else { dismiss() }
        } catch {
            saveFailure = error.localizedDescription
        }
    }

    private func change(_ body: () throws -> Void) {
        if model.attempt(body) { dismiss() }
    }
}

extension MedicationError: @retroactive LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .nameTaken(let existing, isArchived: false): String(localized: "There's already a Medication called \(existing).")
        case .nameTaken(let existing, isArchived: true):
            String(localized: "There's already an Archived Medication called \(existing). Unarchive it instead.")
        case .unitLocked: String(localized: "The unit can't change once a Medication has a Dose.")
        case .hasDoses: String(localized: "A Medication with Doses can't be deleted. Archive it instead.")
        case .archived: String(localized: "This Medication is Archived. Unarchive it to log a Dose.")
        case .invalidDefaultDose: String(localized: "A Default dose must be more than zero. Leave it empty for none.")
        }
    }
}
