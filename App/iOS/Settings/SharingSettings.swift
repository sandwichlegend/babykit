import BabylogCore
import CloudKit
import SwiftUI

struct FamilySettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(CloudSync.self) private var sync

    @State private var invitation: Invitation?
    @State private var pendingInvitation: PendingInvitation?
    @State private var pendingName = ""
    @State private var isPreparingInvitation = false
    @State private var isConfirmingDeparture = false
    @State private var export: ExportedFile?

    private struct Invitation: Identifiable {
        let share: CKShare
        let role: MemberRole
        let participantsBefore: Set<String>
        var id: CKRecord.ID { share.recordID }
    }

    private struct PendingInvitation {
        let family: Family
        let role: MemberRole
    }

    var body: some View {
        Form {
            OutfitRows {
                familySections
            }
        }
        .outfitList(.settings)
        .navigationTitle("Family")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var familySections: some View {
        let family = model.families.first { $0.id == model.familyID }
        let isFamilyOwner = sync.isFamilyOwner(of: model.familyID)
        let permissions = model.permissions
        let members = sync.members(of: model.familyID)

        Section {
            if permissions.canEditFamilySetup {
                CommittedTextField("Family name", text: family?.name ?? "") { [logID = model.logID, familyID = model.familyID] name in
                    guard model.logID == logID else { return }
                    model.attempt { try model.store.updateFamily(familyID) { $0.name = name } }
                }
                .id(model.familyID)
            } else {
                LabeledContent("Family name", value: family?.name ?? "")
            }
        } footer: {
            if !permissions.canEditFamilySetup {
                Text("Only a Parent can change the Family's name.")
            }
        }

        BabiesSettings()

        if model.families.count > 1 {
            Section {
                Picker("Family", selection: Binding(get: { model.familyID }, set: model.select)) {
                    ForEach(model.families) { family in
                        Text(family.name).tag(family.id)
                    }
                }
            }
        }

        Section {
            ForEach(members) { member in
                MemberRow(member: member, familyID: model.familyID, permissions: permissions) { role in
                    setRole(role, for: member)
                }
                .swipeActions {
                    if permissions.canManageMembers, !member.isFamilyOwner, !member.isCurrent {
                        Button("Remove", role: .destructive) {
                            remove(member)
                        }
                    }
                }
            }
            if permissions.canManageMembers {
                Menu {
                    Button("Invite a Caregiver") { invite(to: family, as: .caregiver) }
                    Button("Invite a Parent") { invite(to: family, as: .parent) }
                } label: {
                    Label {
                        Text("Invite a Member")
                    } icon: {
                        AppIcon("ui-user-plus", size: 25)
                    }
                }
                .disabled(!sync.isSignedIn || isPreparingInvitation)
                // On the Section this sheet would be copied onto every row, and the copies dismiss Settings.
                .sheet(item: $invitation) { invitation in
                    let familyID = model.familyID
                    CloudSharingSheet(share: invitation.share, container: sync.container, title: family?.name ?? "") {
                        Task {
                            await sync.finishInvitation(in: familyID, beforeParticipantIDs: invitation.participantsBefore, role: invitation.role)
                        }
                    }
                    .ignoresSafeArea()
                }
                .alert(
                    "Your name",
                    isPresented: Binding(get: { pendingInvitation != nil }, set: { if !$0 { pendingInvitation = nil } }),
                    presenting: pendingInvitation
                ) { pending in
                    TextField("Your name", text: $pendingName)
                    Button("Continue") {
                        let name = pendingName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        let role = model.read(.parent) { try model.store.role(of: model.store.currentMemberID, in: pending.family.id) }
                        if model.attempt({
                            try model.store.saveMember(Member(id: model.store.currentMemberID, familyID: pending.family.id, displayName: name, role: role))
                        }) {
                            startInvitation(to: pending.family, as: pending.role)
                        }
                    }
                    .disabled(pendingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Cancel", role: .cancel) {}
                } message: { _ in
                    Text("Other Members see this on Entries you log.")
                }
            }
        } header: {
            Text("Members")
        } footer: {
            if permissions.canManageMembers {
                Text("Parents can change anything in the Family and invite or remove Members. Caregivers can log and edit Entries, manage Medications, and delete only their own Entries. Swipe a Member to remove them.")
            } else {
                Text("Parents can invite, remove, and change roles for Members.")
            }
        }

        Section {
            LabeledContent("iCloud") {
                SyncStatus()
            }
        } footer: {
            if sync.account == .signedOut {
                Text("Sign in to iCloud in Settings to sync this Family to your other devices and share it. Until then, Entries stay on this iPhone.")
            } else if sync.isSignedIn, sync.problem == .couldNotSync {
                Text("Some changes couldn't sync to iCloud. They're safe on this iPhone, and BabyKit tries again each time you open it.")
            }
        }

        Section {
            Button(isFamilyOwner ? "Delete Family" : "Leave Family", role: .destructive) {
                isConfirmingDeparture = true
            }
            .sheet(item: $export) { file in
                ShareSheet(url: file.url)
                    .presentationDetents([.medium, .large])
            }
            .confirmationDialog(
                isFamilyOwner ? "Delete this Family?" : "Leave this Family?",
                isPresented: $isConfirmingDeparture,
                titleVisibility: .visible
            ) {
                if permissions.canImportOrExport {
                    Button("Export first") {
                        model.attempt { export = try model.writeExport() }
                    }
                }
                Button(isFamilyOwner ? "Delete Family" : "Leave Family", role: .destructive) {
                    let family = model.familyID
                    Task { await sync.deleteOrLeave(family) }
                }
            } message: {
                if !isFamilyOwner, !permissions.canImportOrExport {
                    Text("Its Babies and Entries leave this iPhone. The Family stays with its other Members.")
                } else if !isFamilyOwner {
                    Text("Its Babies and Entries leave this iPhone. The Family stays with its other Members. Export a copy first if you want to keep one.")
                } else if sync.isSignedIn {
                    Text("Every Baby and Entry in it is deleted for all Members, from every device and from iCloud. This can't be undone. Export a copy first.")
                } else {
                    Text("Every Baby and Entry in it is deleted from this iPhone. This can't be undone. Export a copy first.")
                }
            }
        }
    }

    private func invite(to family: Family?, as role: MemberRole) {
        guard let family else { return }
        let current = model.read(nil) { try model.store.member(model.store.currentMemberID, in: family.id) }
        if let current, CloudSync.placeholderNames.contains(current.displayName) {
            pendingName = ""
            pendingInvitation = PendingInvitation(family: family, role: role)
            return
        }
        startInvitation(to: family, as: role)
    }

    private func startInvitation(to family: Family, as role: MemberRole) {
        isPreparingInvitation = true
        performSharingChange {
            defer { isPreparingInvitation = false }
            let share = try await sync.share(for: family)
            invitation = Invitation(share: share, role: role, participantsBefore: Set(share.participants.map(\.participantID)))
        }
    }

    private func setRole(_ role: MemberRole, for member: CloudSync.FamilyMember) {
        let family = model.familyID
        performSharingChange { try await sync.setRole(role, for: member, in: family) }
    }

    private func remove(_ member: CloudSync.FamilyMember) {
        let family = model.familyID
        performSharingChange { try await sync.remove(member, from: family) }
    }

    private func performSharingChange(_ change: @escaping @MainActor () async throws -> Void) {
        let account = sync.account
        Task {
            guard sync.account == account else { return }
            do {
                try await change()
            } catch {
                guard sync.account == account, !(error is CancellationError) else { return }
                model.fail(error)
            }
        }
    }
}

private struct SyncStatus: View {
    @Environment(CloudSync.self) private var sync

    var body: some View {
        switch sync.account {
        case .checking: Text("Checking")
        case .signedOut: Text("Signed out")
        case .unavailable, .storeUnavailable: Text("Unavailable")
        case .signedIn:
            switch sync.problem {
            case .storageFull: Text("iCloud storage is full")
            case .couldNotSync: Text("Couldn't sync")
            case nil: sync.isSyncing ? Text("Syncing") : Text("On")
            }
        }
    }
}

private struct MemberRow: View {
    @Environment(AppModel.self) private var model
    let member: CloudSync.FamilyMember
    let familyID: FamilyID
    let permissions: FamilyPermissions
    let setRole: (MemberRole) -> Void

    @State private var isConfirmingSwitch = false

    var body: some View {
        HStack {
            if member.isCurrent {
                CommittedTextField("Your name", text: member.name) { [logID = model.logID] name in
                    guard model.logID == logID else { return }
                    model.attempt {
                        try model.store.saveMember(Member(id: model.store.currentMemberID, familyID: familyID, displayName: name, role: member.role))
                    }
                }
            } else {
                Text(member.name)
                Spacer()
            }
            if canChangeRole {
                Menu {
                    Picker("Role", selection: Binding(get: { member.role }, set: choose)) {
                        ForEach(MemberRole.allCases, id: \.self) { role in
                            Text(role.title).tag(role)
                        }
                    }
                } label: {
                    Text(status)
                }
                .confirmationDialog("Switch to Caregiver?", isPresented: $isConfirmingSwitch, titleVisibility: .visible) {
                    Button("Switch to Caregiver", role: .destructive) {
                        setRole(.caregiver)
                    }
                } message: {
                    Text("You won't be able to change Babies, Family settings, Members, Import, or Export until another Parent makes you a Parent again.")
                }
            } else {
                Text(status)
                    .foregroundStyle(.secondary)
            }
        }
        // A row that starts with a text field would otherwise hang its separator from the trailing text.
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }

    private var canChangeRole: Bool {
        guard !member.isFamilyOwner else { return false }
        return member.status == .invited ? permissions.canManageMembers : permissions.canChangeRole(of: MemberID(rawValue: member.id))
    }

    private var status: String {
        if member.isFamilyOwner { return String(localized: "Family owner") }
        switch member.status {
        case .invited: return canChangeRole ? String(localized: "Invited · \(member.role.title)") : String(localized: "Invited")
        case .joined: return member.role.title
        }
    }

    private func choose(_ role: MemberRole) {
        guard role != member.role else { return }
        if member.isCurrent, role == .caregiver {
            isConfirmingSwitch = true
        } else {
            setRole(role)
        }
    }
}

extension MemberRole {
    fileprivate var title: String {
        switch self {
        case .parent: String(localized: "Parent")
        case .caregiver: String(localized: "Caregiver")
        }
    }
}

private struct CommittedTextField: View {
    private let title: LocalizedStringKey
    private let text: String
    private let commit: (String) -> Void
    @State private var draft: String
    @FocusState private var isFocused: Bool

    init(_ title: LocalizedStringKey, text: String, commit: @escaping (String) -> Void) {
        self.title = title
        self.text = text
        self.commit = commit
        _draft = State(initialValue: text)
    }

    var body: some View {
        TextField(title, text: $draft)
            .focused($isFocused)
            .onSubmit(save)
            .onChange(of: isFocused) { _, focused in
                if !focused { save() }
            }
            .onChange(of: text) { _, text in
                if !isFocused { draft = text }
            }
            .onDisappear(perform: save)
    }

    private func save() {
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            draft = text
        } else if name != text {
            commit(name)
        }
    }
}
