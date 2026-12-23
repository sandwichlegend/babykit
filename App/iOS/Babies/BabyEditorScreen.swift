import BabylogCore
import PhotosUI
import SwiftUI

struct BabyEditorScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private let existing: Baby?
    private let id: BabyID
    @State private var name: String
    @State private var birthDate: Date
    @State private var hasBirthTime: Bool
    /// Only its clock time is kept.
    @State private var birthTime: Date
    @State private var sex: Sex?
    @State private var hasDueDate: Bool
    @State private var dueDate: Date
    @State private var avatar: BabyAvatar?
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
        existing = baby
        self.id = baby?.id ?? id
        _name = State(initialValue: baby?.name ?? "")
        _birthDate = State(initialValue: baby?.birthDate ?? now)
        _hasBirthTime = State(initialValue: baby?.birthTime != nil)
        // A Birth date's own timestamp is just when it was entered, so an unset Birth time starts at noon.
        _birthTime = State(initialValue: (baby?.birthTime ?? ClockTime(hour: 12)).date(on: baby?.birthDate ?? now, in: .current))
        _sex = State(initialValue: baby?.sex)
        _hasDueDate = State(initialValue: baby?.dueDate != nil)
        _dueDate = State(initialValue: baby?.dueDate ?? baby?.birthDate ?? now)
        _avatar = State(initialValue: baby?.avatar)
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
                        TextField("Name", text: $name)
                            .textContentType(.givenName)
                        DateField("Birth date", selection: $birthDate, in: ...model.store.now, displayedComponents: .date)
                            .accessibilityIdentifier("baby.birthDate")
                        Toggle("Birth time", isOn: $hasBirthTime.animation())
                            .accessibilityIdentifier("baby.hasBirthTime")
                        if hasBirthTime {
                            DateField("Time", selection: $birthTime, displayedComponents: .hourAndMinute)
                                .accessibilityIdentifier("baby.birthTime")
                        }
                        Picker("Sex", selection: $sex) {
                            Text("Female").tag(Sex.female as Sex?)
                            Text("Male").tag(Sex.male as Sex?)
                        }
                        .pickerStyle(.segmented)
                    }
                    Section {
                        Toggle("Due date", isOn: $hasDueDate.animation())
                        if hasDueDate {
                            DateField("Due date", selection: $dueDate, displayedComponents: .date)
                                .accessibilityIdentifier("baby.dueDate")
                        }
                    } footer: {
                        Text("For a Baby born early, growth is charted by Corrected age.")
                    }
                }
            }
            .outfitList(.settings)
            .navigationTitle(existing == nil ? Text("Add Baby") : Text("Edit Baby"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(trimmedName.isEmpty || sex == nil)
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
                    initialEmoji: { if case .emoji(let emoji, _) = avatar { emoji } else { nil } }(),
                    initialColor: { if case .emoji(_, let color) = avatar { color } else { nil } }(),
                    babyName: name,
                    defaultColor: AvatarColor.defaultColor(for: id)
                ) { emoji, color in
                    avatar = .emoji(emoji, color: color)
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
                        avatar = .photo(jpeg)
                        photoStep = nil
                    }
                }
            }
        }
    }

    private var avatarMenu: some View {
        Menu {
            Button("Choose Photo", systemImage: "photo.on.rectangle") { choosingPhoto = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take Photo", systemImage: "camera") { photoStep = .camera }
            }
            Button("Choose Emoji", systemImage: "face.smiling") { choosingEmoji = true }
            switch avatar {
            case .photo:
                Button("Remove Photo", systemImage: "trash", role: .destructive) { avatar = nil }
            case .emoji:
                Button("Remove Emoji", systemImage: "trash", role: .destructive) { avatar = nil }
            case nil:
                EmptyView()
            }
        } label: {
            VStack(spacing: 8) {
                BabyAvatarView(avatar: avatar, name: name, colorIndex: BabyAvatarView.colorIndex(of: id), size: 92)
                Text(avatar == nil ? "Add Photo or Emoji" : "Edit")
                    .font(.subheadline)
            }
        }
        .accessibilityIdentifier("baby.avatar.menu")
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func save() {
        guard let sex else { return }
        let due = hasDueDate ? dueDate : nil
        let time = hasBirthTime ? ClockTime(from: birthTime, in: .current) : nil
        let saved = model.attempt {
            if let existing {
                try model.store.updateBaby(existing.id) {
                    $0.name = trimmedName
                    $0.birthDate = birthDate
                    $0.sex = sex
                    $0.dueDate = due
                    $0.birthTime = time
                    $0.avatar = avatar
                }
            } else {
                let baby = try model.store.addBaby(
                    id: id, to: model.familyID, name: trimmedName, birthDate: birthDate, sex: sex, dueDate: due, avatar: avatar, birthTime: time
                )
                model.select(baby.id)
            }
        }
        if saved { dismiss() }
    }
}
