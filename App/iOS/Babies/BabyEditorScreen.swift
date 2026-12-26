import BabylogCore
import PhotosUI
import SwiftUI

struct BabyEditorScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var draft: BabyDraft
    /// Only its clock time is kept.
    @State private var birthTimePicker: Date
    @State private var dueDatePicker: Date
    @State private var choosingPhoto = false
    @State private var photoItem: PhotosPickerItem?
    @State private var choosingEmoji = false
    @State private var photoStep: PhotoStep?

    private enum PhotoStep: Identifiable {
        case camera
        case crop(UIImage)

        var id: String {
            switch self {
            case .camera: "camera"
            case .crop(let image): "crop \(ObjectIdentifier(image))"
            }
        }
    }

    init(editing baby: Baby? = nil, id: BabyID = BabyID(), now: Date) {
        _draft = State(initialValue: BabyDraft(editing: baby, id: id, now: now))
        // A Birth date's own timestamp is just when it was entered, so an unset Birth time starts at noon.
        _birthTimePicker = State(initialValue: (baby?.birthTime ?? ClockTime(hour: 12)).date(on: baby?.birthDate ?? now, in: .current))
        _dueDatePicker = State(initialValue: baby?.dueDate ?? baby?.birthDate ?? now)
    }

    var body: some View {
        NavigationStack {
            Form {
                OutfitRows {
                    Section {
                        avatarMenu
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear)
                    }
                    Section {
                        TextField("Name", text: $draft.name)
                            .textContentType(.givenName)
                        DateField("Birth date", selection: $draft.birthDate, in: ...model.store.now, displayedComponents: .date)
                            .accessibilityIdentifier("baby.birthDate")
                        Toggle("Birth time", isOn: hasBirthTime.animation())
                            .accessibilityIdentifier("baby.hasBirthTime")
                        if draft.birthTime != nil {
                            DateField("Time", selection: birthTimeSelection, displayedComponents: .hourAndMinute)
                                .accessibilityIdentifier("baby.birthTime")
                        }
                        Picker("Sex", selection: $draft.sex) {
                            Text("Female").tag(Sex.female as Sex?)
                            Text("Male").tag(Sex.male as Sex?)
                        }
                        .pickerStyle(.segmented)
                    }
                    Section {
                        Toggle("Due date", isOn: hasDueDate.animation())
                        if draft.dueDate != nil {
                            DateField("Due date", selection: dueDateSelection, displayedComponents: .date)
                                .accessibilityIdentifier("baby.dueDate")
                        }
                    } footer: {
                        Text("For a Baby born early, growth is charted by Corrected age.")
                    }
                }
            }
            .outfitList(.settings)
            .navigationTitle(draft.isEditing ? Text("Edit Baby") : Text("Add Baby"))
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
            .photosPicker(isPresented: $choosingPhoto, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) {
                guard let item = photoItem else { return }
                photoItem = nil
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        photoStep = .crop(image)
                    }
                }
            }
            .sheet(isPresented: $choosingEmoji) {
                EmojiPickerSheet(
                    initialEmoji: { if case .emoji(let emoji, _) = draft.avatar { emoji } else { nil } }(),
                    initialColor: { if case .emoji(_, let color) = draft.avatar { color } else { nil } }(),
                    babyName: draft.name,
                    defaultColor: AvatarColor.defaultColor(for: draft.id)
                ) { emoji, color in
                    draft.avatar = .emoji(emoji, color: color)
                }
            }
            .fullScreenCover(item: $photoStep) { step in
                switch step {
                case .camera:
                    CameraPickerView { photoStep = .crop($0) } onCancel: { photoStep = nil }
                        .ignoresSafeArea()
                case .crop(let image):
                    AvatarCropperView(image: image) {
                        photoStep = nil
                    } onChoose: { jpeg in
                        draft.avatar = .photo(jpeg)
                        photoStep = nil
                    }
                }
            }
        }
    }

    private var hasBirthTime: Binding<Bool> {
        Binding(
            get: { draft.birthTime != nil },
            set: { draft.birthTime = $0 ? ClockTime(from: birthTimePicker, in: .current) : nil }
        )
    }

    private var birthTimeSelection: Binding<Date> {
        Binding(
            get: { birthTimePicker },
            set: {
                birthTimePicker = $0
                draft.birthTime = ClockTime(from: $0, in: .current)
            }
        )
    }

    private var hasDueDate: Binding<Bool> {
        Binding(
            get: { draft.dueDate != nil },
            set: { draft.dueDate = $0 ? dueDatePicker : nil }
        )
    }

    private var dueDateSelection: Binding<Date> {
        Binding(
            get: { dueDatePicker },
            set: {
                dueDatePicker = $0
                draft.dueDate = $0
            }
        )
    }

    private var avatarMenu: some View {
        Menu {
            Button("Choose Photo", systemImage: "photo.on.rectangle") { choosingPhoto = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo", systemImage: "camera") { photoStep = .camera }
            }
            Button("Choose Emoji", systemImage: "face.smiling") { choosingEmoji = true }
            switch draft.avatar {
            case .photo:
                Button("Remove Photo", systemImage: "trash", role: .destructive) { draft.avatar = nil }
            case .emoji:
                Button("Remove Emoji", systemImage: "trash", role: .destructive) { draft.avatar = nil }
            case nil:
                EmptyView()
            }
        } label: {
            VStack(spacing: 8) {
                BabyAvatarView(avatar: draft.avatar, name: draft.name, colorIndex: BabyAvatarView.colorIndex(of: draft.id), size: 92)
                Text(draft.avatar == nil ? "Add Photo or Emoji" : "Edit")
                    .font(.subheadline)
            }
        }
        .accessibilityIdentifier("baby.avatar.menu")
    }

    private func save() {
        guard draft.canSave else { return }
        let saved = model.attempt {
            let baby = try model.store.save(draft, in: model.familyID)
            if !draft.isEditing {
                model.select(baby.id)
            }
        }
        if saved { dismiss() }
    }
}
