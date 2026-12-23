import BabylogCore
import SwiftUI

struct ImportScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum LoadedImport {
        case babylog(BabylogDraft)
        case mango(MangoDraft)
    }

    private struct BabylogDraft {
        let archive: FamilyArchive
        var explicitTargets: [String: BabyImportTarget] = [:]
        var plan: BabylogImportPlan
    }

    private struct MangoDraft {
        let archive: MangoArchive
        var target: BabyImportTarget
        var profile: NewBabyProfile
        var plan: MangoImportPlan
    }

    private enum CompletedImport: Equatable {
        case babylog(BabylogImportSummary)
        case mango(MangoImportSummary)
    }

    private let now: Date
    @State private var choosing = false
    @State private var pickedFileName: String?
    @State private var errorMessage: String?
    @State private var loaded: LoadedImport?
    @State private var completed: CompletedImport?

    init(now: Date) {
        self.now = now
    }

    var body: some View {
        NavigationStack {
            Form {
                OutfitRows {
                    switch completed {
                    case .babylog(let summary):
                        BabylogImportSummaryView(summary: summary)
                    case .mango(let summary):
                        MangoImportSummaryView(summary: summary)
                    case nil:
                        fileSection
                        switch loaded {
                        case .babylog(let draft):
                            BabylogBabiesSection(plan: draft.plan, babies: model.babies) { archivedID, target in
                                retarget(archivedID, to: target)
                            }
                            BabylogImportPreview(plan: draft.plan)
                        case .mango(let draft):
                            mangoSections(draft)
                        case nil:
                            EmptyView()
                        }
                    }
                }
            }
            .outfitList(.settings)
            .navigationTitle("Import Data")
            // An inline title between Cancel and Import has no room for the full name at XXXL.
            .navigationBarTitleDisplayMode(dynamicTypeSize >= .xxxLarge ? .large : .inline)
            .toolbar {
                if completed == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Import", action: performImport)
                            .disabled(!canImport)
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
            }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.zip, .json]) { result in
                do {
                    let url = try result.get()
                    let next = try load(try readPicked(url))
                    pickedFileName = url.lastPathComponent
                    loaded = next
                } catch is CancellationError {
                    return
                } catch let error as CocoaError where error.code == .userCancelled {
                    return
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .alert("Couldn't import", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }), presenting: errorMessage) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
        }
    }

    private var canImport: Bool {
        switch loaded {
        case .babylog(let draft):
            return draft.plan.summary.hasChanges
        case .mango(let draft):
            guard draft.plan.summary.imported > 0 else { return false }
            switch draft.target {
            case .existing: return true
            case .newBaby: return draft.profile.isComplete
            }
        case nil:
            return false
        }
    }

    private var fileSection: some View {
        Section {
            Button {
                choosing = true
            } label: {
                LabeledContent {
                    if let pickedFileName {
                        Text(pickedFileName)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } label: {
                    Label {
                        Text(pickedFileName == nil ? "Choose File" : "Change File")
                    } icon: {
                        AppIcon("ui-file-down", size: 25)
                    }
                }
            }
        } footer: {
            switch loaded {
            case .babylog(let draft):
                if draft.plan.summary.restoredFamilySettings {
                    Text("Detected a BabyKit Export. Family name and settings will be restored too.")
                } else {
                    Text("Detected a BabyKit Export.")
                }
            case .mango:
                Text("Detected a Mango export. Imported Entries are marked as imported, and importing again skips what's already here.")
            case nil:
                Text("Choose a BabyKit Export (.zip or .json), or a zip of one Baby's data exported from Mango. Importing again skips what's already here.")
            }
        }
    }

    @ViewBuilder
    private func mangoSections(_ draft: MangoDraft) -> some View {
        Section("Baby") {
            Picker("Import into", selection: Binding(get: { draft.target }, set: { retargetMango(to: $0) })) {
                ForEach(model.babies) { baby in
                    Text(baby.name).tag(BabyImportTarget.existing(baby.id))
                }
                Text("New Baby").tag(BabyImportTarget.newBaby)
            }
        }
        if draft.target == .newBaby {
            NewBabyProfileSection(profile: Binding(
                get: { draft.profile },
                set: { profile in
                    guard case .mango(var current) = loaded else { return }
                    current.profile = profile
                    loaded = .mango(current)
                }
            ))
        }
        MangoImportPreview(plan: draft.plan)
    }

    /// Reads the file before anything on screen changes, so a file that can't be read leaves the last one in place.
    private func load(_ data: Data) throws -> LoadedImport {
        switch try ImportSource.detect(data) {
        case .babylog(let archive):
            return .babylog(BabylogDraft(archive: archive, plan: try model.store.planBabylogImport(archive, into: model.familyID)))
        case .mango(let archive):
            let target: BabyImportTarget = model.currentBaby.map { .existing($0.id) } ?? .newBaby
            return .mango(MangoDraft(
                archive: archive,
                target: target,
                profile: NewBabyProfile(now: now),
                plan: try planMango(archive, target: target)
            ))
        }
    }

    private func planMango(_ archive: MangoArchive, target: BabyImportTarget) throws -> MangoImportPlan {
        switch target {
        case .existing(let babyID): try model.store.planMangoImport(archive, for: babyID)
        case .newBaby: try model.store.planMangoImport(archive, forNewBabyIn: model.familyID)
        }
    }

    private func retarget(_ archivedID: String, to target: BabyImportTarget) {
        guard case .babylog(var draft) = loaded else { return }
        draft.explicitTargets[archivedID] = target
        runInSheet {
            draft.plan = try model.store.planBabylogImport(draft.archive, into: model.familyID, targets: draft.explicitTargets)
            loaded = .babylog(draft)
        }
    }

    private func retargetMango(to target: BabyImportTarget) {
        guard case .mango(var draft) = loaded else { return }
        runInSheet {
            draft.plan = try planMango(draft.archive, target: target)
            draft.target = target
            loaded = .mango(draft)
        }
    }

    private func performImport() {
        runInSheet {
            switch loaded {
            case .babylog(let draft):
                let before = Set(model.babies.map(\.id))
                let summary = try model.store.importBabylog(draft.plan)
                if let added = model.babies.first(where: { !before.contains($0.id) }) {
                    model.select(added.id)
                } else if model.currentBaby == nil, let first = model.babies.first {
                    model.select(first.id)
                }
                completed = .babylog(summary)
            case .mango(let draft):
                switch draft.target {
                case .existing:
                    completed = .mango(try model.store.importMango(draft.plan))
                case .newBaby:
                    guard let sex = draft.profile.sex, draft.profile.isComplete else { return }
                    let (baby, summary) = try model.store.transaction {
                        let baby = try model.store.addBaby(
                            to: model.familyID,
                            name: draft.profile.trimmedName,
                            birthDate: draft.profile.birthDate,
                            sex: sex,
                            dueDate: draft.profile.hasDueDate ? draft.profile.dueDate : nil
                        )
                        return (baby, try model.store.importMango(try model.store.planMangoImport(draft.archive, for: baby.id)))
                    }
                    model.select(baby.id)
                    completed = .mango(summary)
                }
            case nil:
                return
            }
            loaded = nil
        }
    }

    private func runInSheet(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct NewBabyProfile {
    var name = ""
    var birthDate: Date
    var sex: Sex?
    var hasDueDate = false
    var dueDate: Date

    init(now: Date) {
        birthDate = now
        dueDate = now
    }

    var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isComplete: Bool {
        !trimmedName.isEmpty && sex != nil
    }
}

private struct NewBabyProfileSection: View {
    @Environment(AppModel.self) private var model
    @Binding var profile: NewBabyProfile

    var body: some View {
        Section {
            TextField("Name", text: $profile.name)
                .textContentType(.givenName)
            DateField("Birth date", selection: $profile.birthDate, in: ...model.store.now, displayedComponents: .date)
                .accessibilityIdentifier("mango.birthDate")
            Picker("Sex", selection: $profile.sex) {
                Text("Female").tag(Sex.female as Sex?)
                Text("Male").tag(Sex.male as Sex?)
            }
            .pickerStyle(.segmented)
            Toggle("Due date", isOn: $profile.hasDueDate.animation())
            if profile.hasDueDate {
                DateField("Due date", selection: $profile.dueDate, displayedComponents: .date)
            }
        } header: {
            Text("New Baby profile")
        } footer: {
            Text("Name, birth date, and sex are required before importing into a new Baby.")
        }
    }
}

private struct BabylogBabiesSection: View {
    let plan: BabylogImportPlan
    let babies: [Baby]
    let retarget: (String, BabyImportTarget) -> Void

    var body: some View {
        Section {
            ForEach(plan.babies) { planned in
                if babies.isEmpty {
                    LabeledContent(planned.archived.name) {
                        Text("New Baby")
                    }
                } else {
                    Picker(planned.archived.name, selection: Binding(get: { planned.target }, set: { retarget(planned.id, $0) })) {
                        Text("New Baby").tag(BabyImportTarget.newBaby)
                        ForEach(babies) { baby in
                            Text(baby.name).tag(BabyImportTarget.existing(baby.id))
                        }
                    }
                }
            }
        } header: {
            Text(plan.babies.count == 1 ? "Baby" : "Babies")
        } footer: {
            if !babies.isEmpty {
                Text("Each Baby in the file goes into the Baby you pick, or into a new Baby with the file's profile.")
            }
        }
    }
}

private struct BabylogImportPreview: View {
    let plan: BabylogImportPlan

    var body: some View {
        ForEach(plan.summary.kinds) { count in
            let entries = plan.entries(of: count.kind)
            Section {
                ForEach(entries.prefix(3)) { entry in
                    switch entry.payload {
                    case .custom(let custom):
                        LabeledContent(plan.categoryName(custom.categoryID) ?? String(localized: count.kind.style.title)) {
                            Text(entry.startedAt, format: .dateTime.month().day().hour().minute())
                        }
                    case .dose(let dose):
                        LabeledContent(plan.medicationName(dose.medicationID) ?? String(localized: count.kind.style.title)) {
                            Text(entry.startedAt, format: .dateTime.month().day().hour().minute())
                        }
                    default:
                        EntryRow(entry: entry)
                    }
                }
                if entries.count > 3 {
                    Text("and ^[\(entries.count - 3) more](inflect: true)")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("\(String(localized: count.kind.style.title)): ^[\(count.imported) Entry](inflect: true) to import")
            } footer: {
                if count.alreadyImported > 0 {
                    Text("^[\(count.alreadyImported) Entry](inflect: true) already here, so skipped.")
                }
            }
        }
        if plan.summary.addedDefaultDoses > 0 {
            Section {
                Text("^[\(plan.summary.addedDefaultDoses) Default dose](inflect: true) to add")
            }
        }
    }
}

private struct BabylogImportSummaryView: View {
    let summary: BabylogImportSummary

    var body: some View {
        Section {
            ForEach(summary.kinds) { count in
                LabeledContent {
                    Text("\(count.imported)")
                } label: {
                    Text(count.kind.style.title)
                    if count.alreadyImported > 0 {
                        Text("\(count.alreadyImported) already here")
                    }
                }
            }
        } header: {
            Text("Imported ^[\(summary.imported) Entry](inflect: true)")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if summary.alreadyImported > 0 {
                    Text("Skipped ^[\(summary.alreadyImported) Entry](inflect: true) already here.")
                }
                if summary.trashedImported > 0 {
                    Text("Restored ^[\(summary.trashedImported) Entry](inflect: true) to the Trash.")
                }
                if summary.restoredFamilySettings {
                    Text("Restored the Family's name and settings.")
                }
                if !summary.createdBabies.isEmpty {
                    Text("Added Babies: \(summary.createdBabies.formatted(.list(type: .and))).")
                }
                if !summary.createdCategories.isEmpty {
                    Text("Added Custom categories: \(summary.createdCategories.formatted(.list(type: .and))).")
                }
                if !summary.createdMedications.isEmpty {
                    Text("Added Medications: \(summary.createdMedications.formatted(.list(type: .and))).")
                }
                if summary.addedDefaultDoses > 0 {
                    Text("Added ^[\(summary.addedDefaultDoses) Default dose](inflect: true).")
                }
            }
        }
    }
}

private struct MangoImportPreview: View {
    let plan: MangoImportPlan

    var body: some View {
        MangoSkippedRowsSection(summary: plan.summary)
        ForEach(plan.summary.files) { file in
            let entries = plan.entries(from: file.file)
            Section {
                ForEach(entries.prefix(3)) { entry in
                    switch entry.payload {
                    case .custom(let custom):
                        LabeledContent(plan.categoryName(custom.categoryID) ?? file.file.rawValue) {
                            Text(entry.startedAt, format: .dateTime.month().day().hour().minute())
                        }
                    case .dose(let dose):
                        LabeledContent(plan.medicationName(dose.medicationID) ?? file.file.rawValue) {
                            Text(entry.startedAt, format: .dateTime.month().day().hour().minute())
                        }
                    default:
                        EntryRow(entry: entry)
                    }
                }
                if entries.count > 3 {
                    Text("and ^[\(entries.count - 3) more](inflect: true)")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("\(file.file.rawValue): ^[\(file.imported) Entry](inflect: true) to import")
            } footer: {
                if file.alreadyImported > 0 {
                    Text("^[\(file.alreadyImported) row](inflect: true) already imported, so skipped.")
                }
            }
        }
    }
}

private struct MangoImportSummaryView: View {
    let summary: MangoImportSummary

    var body: some View {
        MangoSkippedRowsSection(summary: summary)
        Section {
            ForEach(summary.files) { file in
                LabeledContent {
                    Text("\(file.imported)")
                } label: {
                    Text(verbatim: file.file.rawValue)
                    if file.alreadyImported > 0 {
                        Text("\(file.alreadyImported) already imported")
                    }
                    if file.unreadable > 0 {
                        Text("^[\(file.unreadable) row](inflect: true) couldn't be read")
                            .foregroundStyle(.orange)
                    }
                }
            }
        } header: {
            Text("Imported ^[\(summary.imported) Entry](inflect: true)")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if summary.alreadyImported > 0 {
                    Text("Skipped ^[\(summary.alreadyImported) Entry](inflect: true) imported before.")
                }
                if summary.unreadable > 0 {
                    Text("Skipped ^[\(summary.unreadable) row](inflect: true) BabyKit couldn't read.")
                }
                if !summary.createdCategories.isEmpty {
                    Text("Added Custom categories: \(summary.createdCategories.formatted(.list(type: .and))).")
                }
                if !summary.createdMedications.isEmpty {
                    Text("Added Medications: \(summary.createdMedications.formatted(.list(type: .and))).")
                }
            }
        }
    }
}

private struct MangoSkippedRowsSection: View {
    let summary: MangoImportSummary
    @State private var isExpanded = false

    var body: some View {
        if summary.unreadable > 0 {
            Section {
                DisclosureGroup(isExpanded: $isExpanded) {
                    ForEach(summary.files.filter { !$0.skipped.isEmpty }) { file in
                        ForEach(file.skipped) { skipped in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(file.file.rawValue), row \(skipped.row)")
                                    .font(.subheadline.weight(.semibold))
                                Text(skipped.reason.explanation)
                                Text(verbatim: skipped.cells.map { "\($0.column): \($0.value.isEmpty ? "–" : $0.value)" }.joined(separator: "\n"))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } label: {
                    Label {
                        Text("^[\(summary.unreadable) skipped row](inflect: true)")
                            .fontWeight(.medium)
                    } icon: {
                        AppIcon("ui-alert-triangle", size: 24)
                            .foregroundStyle(.orange)
                    }
                }
            } footer: {
                Text("These rows are still in your Mango export. Nothing else from the file was lost.")
            }
        }
    }
}

private extension MangoSkipReason {
    var explanation: String {
        switch self {
        case .missingValue(let column):
            String(localized: "The \(column) column is empty.")
        case .unreadableValue(let column, let value):
            String(localized: "BabyKit can't read \(column) “\(value)”.")
        case .noDuration:
            String(localized: "Both sides are 0 seconds, so there's no feed time to import.")
        case .emptyNote:
            String(localized: "The note is empty.")
        case .medicationWithoutUnit(let name):
            String(localized: "No row gives \(name) a unit. Add it in Settings, then import again.")
        }
    }
}
