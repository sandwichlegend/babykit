import BabylogCore
import SwiftUI

struct CustomCategoriesSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.iconStyle) private var iconStyle

    @State private var editor: CategoryEditor?
    @State private var deleting: CustomCategory?

    private enum CategoryEditor: Identifiable {
        case add
        case edit(CustomCategory)

        var id: String {
            switch self {
            case .add: ""
            case .edit(let category): category.id.rawValue
            }
        }

        var category: CustomCategory? {
            if case .edit(let category) = self { return category }
            return nil
        }
    }

    var body: some View {
        let permissions = model.permissions
        Section {
            NavigationLink(value: SettingsDestination.medications) {
                Label {
                    Text("Medications")
                } icon: {
                    AppIcon("ui-medications", size: 25)
                }
            }
            if permissions.canEditFamilySetup {
                editableCategories
            } else {
                ForEach(model.customCategories) { category in
                    CategoryRow(category: category)
                }
            }
        } header: {
            Text("Custom Categories")
        } footer: {
            if permissions.canEditFamilySetup {
                Text("Track anything else, like tummy time, medicine, or temperature.")
            } else {
                Text("Only a Parent can change Custom categories.")
            }
        }
    }

    @ViewBuilder private var editableCategories: some View {
        ForEach(model.customCategories) { category in
            Button {
                editor = .edit(category)
            } label: {
                CategoryRow(category: category)
            }
            .tint(.primary)
            .swipeActions {
                Button(role: .destructive) {
                    deleting = category
                } label: {
                    Label("Delete", image: iconStyle.assetName(for: "ui-trash"))
                }
            }
        }
        Button {
            editor = .add
        } label: {
            Label {
                Text("Add Custom Category")
            } icon: {
                AppIcon("ui-plus", size: 24)
            }
        }
        .sheet(item: $editor) { editor in
            CustomCategoryEditorScreen(editing: editor.category)
        }
        .confirmationDialog(
            "Delete \(deleting?.name ?? "")?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { category in
            Button("Delete Category", role: .destructive) {
                model.attempt { try model.store.deleteCustomCategory(category.id) }
            }
        } message: { _ in
            Text("It leaves the Quick actions. Entries already logged stay in the log.")
        }
    }
}

struct DataSettings: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false

    var body: some View {
        let permissions = model.permissions
        Section {
            NavigationLink {
                TrashScreen()
            } label: {
                Label {
                    Text("Trash")
                } icon: {
                    AppIcon("ui-trash", size: 25)
                }
            }
            NavigationLink {
                EditHistoryScreen()
            } label: {
                Label {
                    Text("Edit History")
                } icon: {
                    Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                        .font(.system(size: 20, weight: .medium))
                        .frame(width: 25, height: 25)
                }
            }
            .accessibilityIdentifier("settings.editHistory")
            if permissions.canImportOrExport {
                ExportButton()
                Button {
                    importing = true
                } label: {
                    Label {
                        Text("Import Data")
                    } icon: {
                        AppIcon("ui-download", size: 25)
                    }
                }
                .sheet(isPresented: $importing) {
                    ImportScreen(now: model.store.now)
                }
            }
        } header: {
            Text("Your Data")
        } footer: {
            if permissions.canImportOrExport {
                Text("Export makes spreadsheet files and one complete file you can import back into BabyKit. Import accepts BabyKit or Mango exports.")
            } else {
                Text("Only a Parent can import or export the Family's data.")
            }
        }
    }
}

private struct CategoryRow: View {
    let category: CustomCategory

    var body: some View {
        LabeledContent {
            Text(category.mode == .timed ? "Timed" : "Single moment")
        } label: {
            Label {
                Text(category.name)
            } icon: {
                let style = category.style
                KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 22)
            }
        }
    }
}

struct ExportButton: View {
    @Environment(AppModel.self) private var model
    @State private var export: ExportedFile?

    var body: some View {
        Button {
            model.attempt { export = try model.writeExport() }
        } label: {
            Label {
                Text("Export All Data")
            } icon: {
                AppIcon("ui-upload", size: 25)
            }
        }
        .sheet(item: $export) { file in
            ShareSheet(url: file.url)
                .accessibilityIdentifier("export.sheet")
                .accessibilityValue(file.url.lastPathComponent)
                .presentationDetents([.medium, .large])
        }
    }
}

struct ExportedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

extension AppModel {
    func writeExport() throws -> ExportedFile {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: store.exportFileName())
        try store.exportZip(of: familyID).write(to: url)
        return ExportedFile(url: url)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

func readPicked(_ url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    return try Data(contentsOf: url)
}

extension FamilyArchiveError: @retroactive LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notABabylogExport: String(localized: "That file isn't a BabyKit Export.")
        case .newerVersion: String(localized: "That Export comes from a newer version of BabyKit. Update BabyKit and try again.")
        case .familyNotEmpty: String(localized: "An Export can only be restored into a Family with no Babies or Medications yet.")
        case .unknownBaby, .unknownCustomCategory, .unknownMedication, .wrongUnit, .invalidAvatar: String(localized: "That Export is damaged and can't be restored.")
        }
    }
}

extension ImportFileError: @retroactive LocalizedError {
    public var errorDescription: String? {
        String(localized: "BabyKit can import its own Export (a .zip or .json file) or a Mango export (a .zip file). That file is neither.")
    }
}

extension MangoImportError: @retroactive LocalizedError {
    public var errorDescription: String? {
        String(localized: "That zip has no Mango files in it. In Mango, export a Baby's data and choose the zip it makes.")
    }
}

extension ZipError: @retroactive LocalizedError {
    public var errorDescription: String? {
        String(localized: "That file isn't a zip BabyKit can read.")
    }
}
