import BabylogCore
import BabylogSync
import BabylogWatchCore
import CloudKit
import Observation
import OSLog
import SwiftUI
import WidgetKit

@MainActor
@Observable
final class CloudSync {
    enum Account: Equatable {
        case checking
        case signedOut
        case unavailable
        case storeUnavailable
        case signedIn(user: String)
    }

    enum SharingError: LocalizedError {
        case signedOut
        case cannotManageShare

        var errorDescription: String? {
            switch self {
            case .signedOut: String(localized: "Sign in to iCloud in Settings to share a Family.")
            case .cannotManageShare: String(localized: "iCloud couldn't find who this Family is shared with. Try again in a moment.")
            }
        }
    }

    struct AccountLookup {
        var status: @MainActor () async throws -> CKAccountStatus
        var userRecordID: @MainActor () async throws -> String

        static func container(_ container: CKContainer) -> Self {
            Self(
                status: { try await container.accountStatus() },
                userRecordID: { try await container.userRecordID().recordName }
            )
        }
    }

    static let containerID = AppConfig.cloudContainer

    private(set) var account = Account.checking
    private(set) var problem: SyncProblem?
    private(set) var shares: [FamilyID: CKShare] = [:]
    private var homes: [FamilyID: FamilyHome] = [:]
    private var running = 0

    @ObservationIgnored let container = CKContainer(identifier: CloudSync.containerID)
    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let stores: AccountStores
    @ObservationIgnored private let syncRoot: URL
    @ObservationIgnored private let accountLookup: AccountLookup
    @ObservationIgnored private let connectsEngines: Bool
    @ObservationIgnored private let logger = Logger(subsystem: AppConfig.logSubsystem, category: "sync")
    @ObservationIgnored private var sync: StoreSync?
    @ObservationIgnored private var files: SyncFiles?
    @ObservationIgnored private var writer: LedgerWriter?
    @ObservationIgnored private var owned: DatabaseSync?
    @ObservationIgnored private var joined: DatabaseSync?
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var joining: FamilyID?
    @ObservationIgnored private var observingChanges: Task<Void, Never>?

    init(
        model: AppModel,
        defaults: UserDefaults = AppGroup.defaults,
        storeURL: URL = AppGroup.storeURL,
        syncRoot: URL = SyncFiles.defaultRoot,
        simulatedAccount: AccountLookup? = nil
    ) {
        self.model = model
        self.defaults = defaults
        stores = AccountStores(defaults: defaults, baseURL: storeURL)
        self.syncRoot = syncRoot
        accountLookup = simulatedAccount ?? .container(container)
        connectsEngines = simulatedAccount == nil
    }

    private func onStoreAvailabilityChange() {
        guard connectsEngines else { return }
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
        Task { await TimerCoordinator.shared.refresh() }
    }

    private var store: BabyLog { model.store }

    var checkingPreviousAccount: Bool { account == .checking && stores.account != nil }

    var canUseStore: Bool { !checkingPreviousAccount && account != .storeUnavailable }

    var isSyncing: Bool { running > 0 }

    var isSignedIn: Bool {
        if case .signedIn = account { return true }
        return false
    }

    func isFamilyOwner(of family: FamilyID) -> Bool {
        if let home = homes[family] { return home == .owned }
        if let ownerID = try? store.family(family)?.ownerID { return ownerID == store.currentMemberID }
        return true
    }
}


extension CloudSync {
    /// Starts syncing once. A second caller waits for the first account check, so a push that wakes the app
    /// before any view has appeared still finds the engines ready.
    func start() async {
        if refreshing == nil { begin() }
        while let check = refreshing {
            await check.value
            if refreshing == check { break }
        }
    }

    private func begin() {
        if connectsEngines {
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: .CKAccountChanged).map({ _ in () }) {
                    guard let self else { break }
                    accountChanged()
                }
            }
            ShareInbox.shared.handler = { [weak self] metadata in
                Task { await self?.accept(metadata) }
            }
        }
        checkAccount()
    }

    private var isSeeded: Bool { SampleSeeding.isSeeded(in: defaults) }

    func accountChanged() {
        guard !isSeeded else { return stopForSampleData() }
        signOut(to: .checking)
        if stores.account != nil {
            stores.isUnavailable = true
            onStoreAvailabilityChange()
        }
        checkAccount()
    }

    private func checkAccount() {
        refreshing?.cancel()
        refreshing = Task { await resolveAccount() }
    }

    private func resolveAccount() async {
        guard !isSeeded else { return stopForSampleData() }
        let status: CKAccountStatus
        do {
            status = try await accountLookup.status()
        } catch {
            logger.error("Could not check the iCloud account: \(error)")
            status = .couldNotDetermine
        }
        guard !Task.isCancelled else { return }
        switch status {
        case .available:
            do {
                let user = try await accountLookup.userRecordID()
                try Task.checkCancellation()
                try signIn(user)
            } catch {
                guard !Task.isCancelled else { return }
                logger.error("Could not open the iCloud log: \(error)")
                signOut(to: stores.account == nil ? .unavailable : .storeUnavailable)
            }
        case .noAccount:
            signOut(to: .signedOut)
        default:
            signOut(to: stores.isUnavailable ? .storeUnavailable : .unavailable)
        }
    }

    private func signIn(_ user: String) throws {
        guard !isSeeded else { return stopForSampleData() }
        guard account != .signedIn(user: user) else { return }
        stopEngines()

        let recovered = stores.isUnavailable
        try activateStore(for: user)

        let files = SyncFiles(directory: stores.syncDirectory(for: user, legacyRoot: syncRoot))
        let sync = StoreSync(store: store, ledger: try files.loadLedger(for: store))
        self.files = files
        self.sync = sync
        writer = LedgerWriter(files: files)
        shares = files.loadShares()
        homes = sync.ledger.homes
        if connectsEngines {
            owned = DatabaseSync(scope: .owned, database: container.privateCloudDatabase, sync: sync, files: files, host: self)
            joined = DatabaseSync(scope: .joined, database: container.sharedCloudDatabase, sync: sync, files: files, host: self)
        }
        account = .signedIn(user: user)
        let changes = store.changes()
        observingChanges = Task { [weak self] in
            for await change in changes {
                guard !Task.isCancelled else { break }
                self?.storeChanged(change)
            }
        }

        recordFamilyOwners()
        for family in model.families {
            upgradeDefaultMemberName(in: family.id)
        }
        reconcile()
        if connectsEngines { ShareInbox.shared.deliver() }
        if recovered { onStoreAvailabilityChange() }
    }

    func activateStore(for user: String) throws {
        if try stores.activate(user, in: store) {
            shares = [:]
            homes = [:]
            model.didSwitchAccounts()
        }
        model.reselectFamily()
    }

    func stopForSampleData() {
        signOut(to: .unavailable)
    }

    private func signOut(to state: Account) {
        stopEngines()
        account = state
        guard state != .checking else { return }
        let blocked = state == .storeUnavailable
        if blocked || stores.isUnavailable {
            stores.isUnavailable = blocked
            onStoreAvailabilityChange()
        }
    }

    private func stopEngines() {
        flushLedger()
        observingChanges?.cancel()
        observingChanges = nil
        joining = nil
        owned?.stop()
        joined?.stop()
        owned = nil
        joined = nil
        sync = nil
        files = nil
        writer = nil
        running = 0
        problem = nil
    }
}


extension CloudSync {
    func reconcile() {
        guard let sync else { return }
        do {
            let plan = try sync.reconcile()
            let pending = Set((plan.saves + plan.deletes).map { SyncProblemTracker.Key(family: $0.familyID, recordName: $0.recordName) })
            owned?.pruneFailures(keeping: pending)
            joined?.pruneFailures(keeping: pending)
            enqueue(plan)
        } catch {
            logger.error("Could not work out what to send: \(error)")
        }
    }

    /// On a cold launch the scene turns active while `start()` is still checking the account, so wait for it
    /// rather than find no engines and skip the fetch.
    func refresh() async {
        if refreshing != nil {
            if account == .storeUnavailable {
                accountChanged()
            } else if account == .unavailable {
                checkAccount()
            }
        }
        await start()
        reconcile()
        do {
            try await owned?.fetch()
            try await joined?.fetch()
        } catch {
            logger.notice("Could not fetch from iCloud: \(error)")
        }
    }

    /// Fetches what an iCloud push announced: the private database for Families this account owns, the shared
    /// one for Families it joined, or both when the push doesn't say. Returns whether anything arrived.
    func fetchPushed(_ scope: CKDatabase.Scope?) async throws -> Bool {
        await start()
        let databases: [DatabaseSync?] = switch scope {
        case .private: [owned]
        case .shared: [joined]
        case .public: []
        default: [owned, joined]
        }
        var arrived = false
        var failure: (any Error)?
        for database in databases.compactMap(\.self) {
            do {
                if try await database.fetch() { arrived = true }
            } catch {
                failure = error
            }
        }
        flushLedger()
        if let failure { throw failure }
        return arrived
    }

    /// Sends what's queued now. A widget, Live Activity, or notification action wakes the app only briefly,
    /// and the engine's own scheduled send could come after iOS suspends it.
    func flushPendingChanges() async {
        await start()
        guard isSignedIn else { return }
        reconcile()
        for database in [owned, joined].compactMap(\.self) where database.hasPendingChanges {
            do {
                try await database.send()
            } catch {
                logger.notice("Could not send to iCloud yet: \(error)")
            }
        }
        flushLedger()
    }

    private func storeChanged(_ change: StoreChange) {
        guard let sync else { return }
        do {
            let plan = try sync.plan(for: change)
            let scheduledDeletes = Set(plan.deletes)
            for ref in change.removed where !scheduledDeletes.contains(ref) {
                owned?.forget(ref)
                joined?.forget(ref)
            }
            enqueue(plan)
        } catch {
            logger.error("Could not plan a change for sending: \(error)")
        }
    }

    private func enqueue(_ plan: SyncPlan) {
        guard let sync, !plan.isEmpty else { return }
        for family in plan.newFamilies {
            owned?.save(zone: FamilyHome.owned.zoneID(for: family))
        }
        var changes: [DatabaseSync.Scope: [CKSyncEngine.PendingRecordZoneChange]] = [:]
        func add(_ ref: RecordRef, _ change: (CKRecord.ID) -> CKSyncEngine.PendingRecordZoneChange) {
            guard let home = sync.home(of: ref.familyID) else { return }
            let id = CKRecord.ID(recordName: ref.recordName, zoneID: home.zoneID(for: ref.familyID))
            changes[home == .owned ? .owned : .joined, default: []].append(change(id))
        }
        for ref in plan.saves { add(ref) { .saveRecord($0) } }
        for ref in plan.deletes { add(ref) { .deleteRecord($0) } }
        owned?.add(changes[.owned] ?? [])
        joined?.add(changes[.joined] ?? [])
        ledgerChanged()
    }

    func activity(began: Bool) {
        running = max(0, running + (began ? 1 : -1))
    }

    func problemsChanged() {
        problem = [owned?.problem, joined?.problem].compactMap(\.self).max()
    }

    func ledgerChanged() {
        guard let sync else { return }
        homes = sync.ledger.homes
        saving?.cancel()
        saving = Task { [writer] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await writer?.write(sync.ledger)
        }
    }

    func flushLedger() {
        guard let sync, let files else { return }
        saving?.cancel()
        files.save(sync.ledger)
    }

    func fetchFinished() {
        guard let sync else { return }
        do {
            try sync.dropPlaceholderFamilies()
            let current = store.currentMemberID
            for (family, home) in sync.ledger.homes where home != .owned {
                guard try store.family(family) != nil else { continue }
                let participant = shares[family]?.currentUserParticipant
                let keys = [current.rawValue, participant?.participantID].compactMap(\.self)
                if let existing = try store.member(current, in: family) {
                    let updated = try store.joinFamily(family, displayName: existing.displayName, participantKeys: keys)
                    if updated != existing { reconcile() }
                } else {
                    let role = try joiningRole(in: family)
                    try sync.addDefaultMember(Member(id: current, familyID: family, displayName: defaultName(in: family, role: role), role: role))
                    reconcile()
                }
            }
            var upgraded = false
            for family in sync.ledger.homes.keys where upgradeDefaultMemberName(in: family) {
                upgraded = true
            }
            if upgraded { reconcile() }
        } catch {
            logger.error("Could not tidy up after a fetch: \(error)")
        }
        recordFamilyOwners()
        Task {
            for (family, home) in homes where home == .owned && shares[family] != nil {
                guard self.sync === sync else { return }
                await reconcileShareRoles(for: family)
            }
        }
        if let joining, model.read(nil, { try store.family(joining) }) != nil {
            model.select(joining)
            self.joining = nil
        }
        model.reselectFamily()
    }

    func familyLost(_ family: FamilyID) {
        guard let sync else { return }
        do {
            try sync.removeFamily(family)
        } catch {
            logger.error("Could not remove Family \(family): \(error)")
        }
        owned?.forget(family)
        joined?.forget(family)
        remember(nil, for: family)
        ledgerChanged()
        model.reselectFamily()
    }

    /// The role a Parent picked when they invited this account, else the one the share gives it.
    private func joiningRole(in family: FamilyID) throws -> MemberRole {
        let participant = shares[family]?.currentUserParticipant
        let keys = [store.currentMemberID.rawValue, participant?.participantID].compactMap(\.self)
        if let role = try store.pendingRole(for: keys, in: family) { return role }
        return participant?.role == .administrator ? .parent : .caregiver
    }

    /// Fills in the Family owner of Families shared before roles existed, from the iCloud account that holds each one.
    private func recordFamilyOwners() {
        for (family, home) in homes {
            let owner = switch home {
            case .owned: store.currentMemberID
            case .joined(let owner): MemberID(rawValue: owner)
            }
            try? store.setFamilyOwner(owner, in: family)
        }
    }

    static var placeholderNames: Set<String> {
        [String(localized: "Parent"), String(localized: "Caregiver")]
    }

    private func defaultName(in family: FamilyID, role: MemberRole) -> String {
        resolvedName(in: family) ?? (role == .parent ? String(localized: "Parent") : String(localized: "Caregiver"))
    }

    private func resolvedName(in family: FamilyID) -> String? {
        if let name = shareParticipantShortName(for: family, in: shares[family]) { return name }
        for other in model.families where other.id != family {
            if let name = shareParticipantShortName(for: other.id, in: shares[other.id]) { return name }
        }
        let placeholders = Self.placeholderNames
        return model.families.lazy
            .compactMap { try? self.store.member(self.store.currentMemberID, in: $0.id)?.displayName }
            .first { !$0.isEmpty && !placeholders.contains($0) }
    }

    private func shareParticipantShortName(for family: FamilyID, in share: CKShare?) -> String? {
        let participant = share?.currentUserParticipant ?? (homes[family] == .owned ? share?.owner : nil)
        guard let components = participant?.userIdentity.nameComponents else { return nil }
        let name = PersonNameComponentsFormatter.localizedString(from: components, style: .short)
        return name.isEmpty ? nil : name
    }

    @discardableResult
    private func upgradeDefaultMemberName(in family: FamilyID) -> Bool {
        guard let sync, let name = resolvedName(in: family) else { return false }
        do {
            return try sync.replaceDefaultMemberName(name, for: store.currentMemberID, in: family, ifIn: Self.placeholderNames)
        } catch {
            logger.error("Could not update default Member name in \(family): \(error)")
            return false
        }
    }
}


extension CloudSync {
    struct FamilyMember: Identifiable, Equatable {
        enum Status: Equatable {
            case joined
            case invited
        }

        var id: String
        var name: String
        var role: MemberRole
        var isFamilyOwner: Bool
        var isCurrent: Bool
        var status: Status
        /// The iCloud participant this Member is on the Family's share. `nil` before the Family is shared.
        var participantID: String?
    }

    func remember(_ share: CKShare?, for family: FamilyID) {
        shares[family] = share
        files?.save(shares)
        if share != nil, upgradeDefaultMemberName(in: family) {
            reconcile()
        }
    }

    func members(of family: FamilyID) -> [FamilyMember] {
        let current = store.currentMemberID
        let known = model.read([]) { try store.members(in: family) }
        let ownerID = model.read(nil) { try store.family(family)?.ownerID }
        guard let share = shares[family] else {
            return known.map { member in
                FamilyMember(
                    id: member.id.rawValue,
                    name: member.displayName,
                    role: role(of: member.id, in: family),
                    isFamilyOwner: ownerID.map { $0 == member.id } ?? (member.id == current && isFamilyOwner(of: family)),
                    isCurrent: member.id == current,
                    status: .joined
                )
            }
            .sorted { ($0.isCurrent ? 0 : 1, $0.name) < ($1.isCurrent ? 0 : 1, $1.name) }
        }
        return share.participants.compactMap { participant -> FamilyMember? in
            guard participant.acceptanceStatus != .removed else { return nil }
            let id = memberID(of: participant, on: share)
            return FamilyMember(
                id: id,
                name: known.first { $0.id.rawValue == id }?.displayName ?? participant.displayName,
                role: role(of: participant, on: share, in: family),
                isFamilyOwner: participant.role == .owner,
                isCurrent: id == current.rawValue,
                status: participant.acceptanceStatus == .accepted ? .joined : .invited,
                participantID: participant.participantID
            )
        }
        .sorted { ($0.isCurrent ? 0 : 1, $0.name) < ($1.isCurrent ? 0 : 1, $1.name) }
    }

    private func role(of member: MemberID, in family: FamilyID) -> MemberRole {
        model.read(.parent) { try store.role(of: member, in: family) }
    }

    /// Someone who hasn't joined yet has no Member record, so their role is the one a Parent picked when inviting them.
    /// Without one, it's what the share lets them do.
    private func role(of participant: CKShare.Participant, on share: CKShare, in family: FamilyID) -> MemberRole {
        if participant.role == .owner { return .parent }
        let id = MemberID(rawValue: memberID(of: participant, on: share))
        if participant.acceptanceStatus == .accepted, model.read(nil, { try store.member(id, in: family) }) != nil {
            return role(of: id, in: family)
        }
        if let role = model.read(nil, { try store.pendingRole(for: participantKeys(of: participant, on: share), in: family) }) {
            return role
        }
        return participant.role == .administrator ? .parent : .caregiver
    }

    /// Every key a PendingRole for this participant may be stored under: its Member ID and its participant ID.
    private func participantKeys(of participant: CKShare.Participant, on share: CKShare) -> [String] {
        let id = memberID(of: participant, on: share)
        return id == participant.participantID ? [id] : [id, participant.participantID]
    }

    /// The Member a participant is. iCloud names this account's own participant with a placeholder, not its user record name.
    private func memberID(of participant: CKShare.Participant, on share: CKShare) -> String {
        let name = participant.userIdentity.userRecordID?.recordName
        if name == CKCurrentUserDefaultName || participant.participantID == share.currentUserParticipant?.participantID {
            return store.currentMemberID.rawValue
        }
        return name ?? participant.participantID
    }

    /// The database a Family's share lives in: this account's own for a Family it owns, the shared one for a Family it joined.
    private func database(for family: FamilyID) -> CKDatabase {
        switch homes[family] ?? .owned {
        case .owned: container.privateCloudDatabase
        case .joined: container.sharedCloudDatabase
        }
    }

    private func currentShare(for family: FamilyID) async throws -> CKShare? {
        guard let sync else { throw SharingError.signedOut }
        let id = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: (homes[family] ?? .owned).zoneID(for: family))
        let share: CKShare?
        do {
            share = try await database(for: family).record(for: id) as? CKShare
        } catch let error as CKError where error.code == .unknownItem {
            share = nil
        }
        guard self.sync === sync else { throw CancellationError() }
        return share
    }

    @discardableResult
    private func save(_ share: CKShare, for family: FamilyID) async throws -> CKShare {
        guard let sync else { throw SharingError.signedOut }
        let saved = try await database(for: family)
            .modifyRecords(saving: [share], deleting: []).saveResults[share.recordID]?.get() as? CKShare
        guard self.sync === sync else { throw CancellationError() }
        remember(saved ?? share, for: family)
        return saved ?? share
    }

    /// The share to hand the system share sheet. A Family this account owns gets one on first use, after the Family
    /// goes to iCloud, since a share can only cover a zone that exists. Parents who joined manage the owner's share,
    /// which iCloud lets them do as its administrators.
    func share(for family: Family) async throws -> CKShare {
        guard let sync, let owned else { throw SharingError.signedOut }
        guard try store.permissions(in: family.id).canManageMembers else { throw PermissionError.parentOnly }
        if case .joined = homes[family.id] {
            guard let share = try await currentShare(for: family.id) ?? shares[family.id] else { throw SharingError.cannotManageShare }
            remember(share, for: family.id)
            return share
        }
        let zone = FamilyHome.owned.zoneID(for: family.id)
        if sync.home(of: family.id) == nil {
            sync.claim(family.id)
            owned.save(zone: zone)
        }
        reconcile()
        try await owned.send()
        guard self.sync === sync else { throw CancellationError() }

        if let existing = try await currentShare(for: family.id) {
            remember(existing, for: family.id)
            return existing
        }
        let share = CKShare(recordZoneID: zone)
        share[CKShare.SystemFieldKey.title] = family.name
        share.publicPermission = .none
        return try await save(share, for: family.id)
    }

    /// Gives everyone the share sheet just invited the role their Parent picked: kept for when they join,
    /// and on the share, so a Parent can manage Members too.
    func finishInvitation(in family: FamilyID, beforeParticipantIDs: Set<String>, role: MemberRole) async {
        guard let sync else { return }
        do {
            guard let share = try await currentShare(for: family) else { return remember(nil, for: family) }
            var changed = false
            for participant in share.participants
            where !beforeParticipantIDs.contains(participant.participantID) && participant.role != .owner && participant.acceptanceStatus != .removed {
                let id = MemberID(rawValue: memberID(of: participant, on: share))
                if try store.member(id, in: family) != nil {
                    try store.setMemberRole(role, for: id, in: family)
                }
                for key in participantKeys(of: participant, on: share) {
                    try store.setPendingRole(role, for: key, in: family)
                }
                if participant.role != role.shareRole {
                    participant.role = role.shareRole
                    changed = true
                }
            }
            if changed {
                try await save(share, for: family)
            } else {
                remember(share, for: family)
            }
        } catch {
            guard self.sync === sync, !(error is CancellationError) else { return }
            logger.notice("Could not finish the invitation: \(error)")
            model.fail(error)
        }
    }

    /// Changes a Member's role here first, so it holds offline; the share catches up now or at the next refresh.
    func setRole(_ role: MemberRole, for member: FamilyMember, in family: FamilyID) async throws {
        let id = MemberID(rawValue: member.id)
        if model.read(nil, { try store.member(id, in: family) }) != nil {
            try store.setMemberRole(role, for: id, in: family)
        } else {
            for key in Set([member.id, member.participantID].compactMap(\.self)) {
                try store.setPendingRole(role, for: key, in: family)
            }
        }
        await reconcileShareRoles(for: family)
    }

    /// Makes each participant's role on the share match their role in the Family: Parents administer it, Caregivers don't.
    func reconcileShareRoles(for family: FamilyID) async {
        guard isSignedIn, let cached = shares[family], needsRoleChanges(cached, in: family) else { return }
        do {
            guard let share = try await currentShare(for: family) else { return remember(nil, for: family) }
            guard needsRoleChanges(share, in: family) else { return remember(share, for: family) }
            for participant in share.participants where participant.role != .owner && participant.acceptanceStatus != .removed {
                participant.role = role(of: participant, on: share, in: family).shareRole
            }
            try await save(share, for: family)
        } catch {
            // The store keeps the role, so the next refresh tries the share again.
            logger.notice("Could not update roles on the share: \(error)")
        }
    }

    private func needsRoleChanges(_ share: CKShare, in family: FamilyID) -> Bool {
        guard [.owner, .administrator].contains(share.currentUserParticipant?.role) else { return false }
        return share.participants.contains {
            $0.role != .owner && $0.acceptanceStatus != .removed && $0.role != role(of: $0, on: share, in: family).shareRole
        }
    }

    func refreshShare(for family: FamilyID) async {
        guard isSignedIn, homes[family] != nil else { return }
        do {
            remember(try await currentShare(for: family), for: family)
        } catch {
            logger.notice("Could not refresh the share: \(error)")
        }
        await reconcileShareRoles(for: family)
    }

    func remove(_ member: FamilyMember, from family: FamilyID) async throws {
        guard isSignedIn else { throw SharingError.signedOut }
        try store.validateRemoveMember(MemberID(rawValue: member.id), from: family)
        guard let share = try await currentShare(for: family) else { throw SharingError.cannotManageShare }
        for participant in share.participants where participant.role != .owner {
            if memberID(of: participant, on: share) == member.id || participant.participantID == member.participantID {
                share.removeParticipant(participant)
            }
        }
        try await save(share, for: family)
        for key in Set([member.id, member.participantID].compactMap(\.self)) {
            try store.removePendingRole(for: key, in: family)
        }
    }

    func deleteOrLeave(_ family: FamilyID) async {
        let home = homes[family]
        if let home, isSignedIn {
            let zone = home.zoneID(for: family)
            let database = home == .owned ? owned : joined
            database?.delete(zone: zone)
            familyLost(family)
            do {
                try await database?.send()
            } catch {
                // The delete stays queued in the engine and goes out when iCloud can be reached.
                logger.notice("Could not reach iCloud to delete or leave the Family yet: \(error)")
            }
        } else {
            model.attempt {
                try StoreSync(store: store).removeFamily(family)
            }
            model.reselectFamily()
        }
    }

    func accept(_ metadata: CKShare.Metadata) async {
        guard let joined else {
            ShareInbox.shared.keep(metadata)
            return
        }
        guard metadata.participantRole != .owner else { return }
        do {
            let share = try await container.accept(metadata)
            guard self.joined === joined else { return }
            let family = share.recordID.zoneID.familyID
            remember(share, for: family)
            joining = family
            try await joined.fetch()
        } catch {
            guard self.joined === joined, !(error is CancellationError) else { return }
            logger.error("Could not join the Family: \(error)")
            model.fail(error)
        }
    }
}

extension AccountStores {
    @discardableResult
    func activate(_ user: String, in store: BabyLog) throws -> Bool {
        let previous = account
        let original = originalAccount ?? user
        let switched = previous != nil && previous != user
        if activeAccount == nil {
            let former = store.currentMemberID
            let adopted = MemberID(rawValue: original)
            try store.adoptMemberID(adopted)
            copyPreferences(from: former, to: adopted)
            defaults.set(original, forKey: Self.originalAccountKey)
            MemberID.remember(store.currentMemberID, in: defaults)
        }
        if switched {
            isUnavailable = true
            store.rebind(to: try container(for: user), currentMemberID: MemberID(rawValue: user))
        }
        defaults.set(user, forKey: Self.activeAccountKey)
        MemberID.remember(store.currentMemberID, in: defaults)
        isUnavailable = false
        return switched
    }

    private func copyPreferences(from source: MemberID, to destination: MemberID) {
        UnitPreferences(defaults: defaults).copy(from: source, to: destination)
        QuickActionPreferences(defaults: defaults).copy(from: source, to: destination)
        WatchFavoritesPreferences(defaults: defaults).copy(from: source, to: destination)
    }
}

extension MemberRole {
    fileprivate var shareRole: CKShare.ParticipantRole {
        self == .parent ? .administrator : .privateUser
    }
}

extension CKShare.Participant {
    fileprivate var displayName: String {
        if let components = userIdentity.nameComponents {
            let name = PersonNameComponentsFormatter.localizedString(from: components, style: .default)
            if !name.isEmpty { return name }
        }
        let lookup = userIdentity.lookupInfo
        return lookup?.emailAddress ?? lookup?.phoneNumber ?? String(localized: "Member")
    }
}


extension View {
    func syncing(with sync: CloudSync) -> some View {
        modifier(SyncLifecycle(sync: sync))
    }
}

private struct SyncLifecycle: ViewModifier {
    let sync: CloudSync
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .environment(sync)
            .task { await sync.start() }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active: Task { await sync.refresh() }
                case .background: sync.flushLedger()
                default: break
                }
            }
    }
}
