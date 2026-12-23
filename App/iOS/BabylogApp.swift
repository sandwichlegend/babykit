import BabylogCore
import SwiftUI

@main
struct BabylogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: AppModel
    @State private var sync: CloudSync
    @State private var watch: PhoneWatchSession
    @Environment(\.scenePhase) private var scenePhase

    init() {
        do {
            let seed = SampleSeeding.launchSeed
            if seed != nil { SampleSeeding.forgetPreferences() }
            let model = try AppModel(store: .shared)
            let sync = CloudSync(model: model)
            if let seed { SampleSeeding.plant(seed, model: model, sync: sync) }
            if model.launchStage == .intro, UserDefaults.standard.object(forKey: OutfitCloset.storageKey) == nil {
                var closet = OutfitCloset()
                closet.preferences.style = .standard
                UserDefaults.standard.set(closet.rawValue, forKey: OutfitCloset.storageKey)
            }
            _model = State(initialValue: model)
            _sync = State(initialValue: sync)
            let watch = PhoneWatchSession(
                model: model,
                account: { PhoneWatchSession.Account(sync.account, defaults: AppGroup.defaults) },
                ensureAccount: { await sync.start() }
            )
            watch.start()
            _watch = State(initialValue: watch)
            // A push can wake the app with no window, so it reaches sync here rather than through a view.
            RemotePushInbox.shared.handler = { scope in try await sync.fetchPushed(scope) }
            BackgroundSync.prepareHandler = {
                await sync.start()
                if !sync.canUseStore { throw CancellationError() }
            }
            BackgroundSync.flushHandler = { await sync.flushPendingChanges() }
        } catch {
            fatalError("babylog could not open its store: \(error)")
        }
        Task { await TimerCoordinator.shared.run() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .outfitEnvironment()
                .environment(model)
                .environment(watch)
                .environment(\.iconStyle, model.iconStyle)
                .syncing(with: sync)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await TimerCoordinator.shared.refresh() }
            }
        }
    }
}

extension PhoneWatchSession.Account {
    private static let cachedAccountKey = "watch.lastKnownAccountID"

    init(_ account: CloudSync.Account, defaults: UserDefaults) {
        switch account {
        case .signedIn(let user):
            defaults.set(user, forKey: Self.cachedAccountKey)
            self = .known(user)
        case .signedOut:
            defaults.removeObject(forKey: Self.cachedAccountKey)
            self = .known(nil)
        case .unavailable:
            self = .known(defaults.string(forKey: Self.cachedAccountKey))
        case .checking, .storeUnavailable:
            self = .unknown
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(CloudSync.self) private var sync
    @State private var links: [AppLink] = []

    var body: some View {
        Group {
            if sync.checkingPreviousAccount {
                ProgressView()
            } else if sync.account == .storeUnavailable {
                ContentUnavailableView {
                    Text("Couldn't open this account's log")
                } actions: {
                    Button("Try Again") { sync.accountChanged() }
                }
            } else if model.launchStage != .ready {
                OnboardingScreen()
            } else {
                ActiveLogView(links: $links)
                    .presentsEntryEditor()
                    .id(model.logID)
            }
        }
        .onOpenURL { url in
            if let seed = SampleSeeding.seed(in: url) {
                SampleSeeding.plant(seed, model: model, sync: sync)
            } else if let link = AppLink(url) {
                enqueue(link)
            }
        }
        .onAppear { AppLinkInbox.shared.handler = enqueue }
        .onChange(of: sync.account) { _, account in
            if account == .storeUnavailable { links.removeAll() }
        }
    }

    private func enqueue(_ link: AppLink) {
        if sync.account != .storeUnavailable { links.append(link) }
    }
}

private struct ActiveLogView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openEntryEditor) private var openEntryEditor
    @Binding var links: [AppLink]
    @State private var choosingNewEntry: BabyID?

    var body: some View {
        @Bindable var model = model
        Group {
            if let baby = model.currentBaby {
                MainTabView(baby: baby)
            } else {
                LogSetupScreen()
            }
        }
        .playsHaptics(model.hapticCue)
        .onChange(of: links, initial: true) { _, pending in
            guard !pending.isEmpty else { return }
            links.removeAll()
            pending.forEach(open)
        }
        .confirmationDialog("Add", isPresented: $choosingNewEntry.isPresent, titleVisibility: .hidden, presenting: choosingNewEntry) { babyID in
            let categories = model.customCategories
            let medications = model.medications
            ForEach(QuickAction.all(categories: categories, medications: medications), id: \.self) { action in
                if let label = QuickActionLabel(action, categories: categories, medications: medications) {
                    Button(label.title) { open(.newEntry(action, babyID)) }
                }
            }
        }
        .alert("Something went wrong", isPresented: $model.hasFailure, presenting: model.failure) { _ in
            Button("OK", role: .cancel) {}
        } message: { failure in
            Text(failure)
        }
    }

    private func open(_ link: AppLink) {
        switch link {
        case .newEntry(let action, let babyID):
            _ = model.attempt {
                guard let baby = try select(babyID) else { return }
                let payload = try model.store.newEntry(action, style: model.loggingStyle, for: baby.id)
                openEntryEditor(.logging(payload, for: baby.id))
            }
        case .editEntry(let entryID, let babyID):
            _ = model.attempt {
                guard let baby = try select(babyID) else { return }
                guard let entry = try model.store.entryToEdit(entryID, for: baby.id) else { return }
                openEntryEditor(.editing(entry))
            }
        case .chooseNewEntry(let babyID):
            _ = model.attempt {
                choosingNewEntry = try select(babyID)?.id
            }
        case .act(let kind, let babyID, let diaper):
            _ = model.attempt {
                guard let baby = try select(babyID) else { return }
                switch kind {
                case .breastfeed: try model.store.toggleTimer(.side, for: baby.id)
                case .pumping: try model.store.toggleTimer(.pumping, for: baby.id)
                case .sleep: try model.store.toggleTimer(.sleep, for: baby.id)
                case .diaper: try model.store.logDiaperChange(for: baby.id, contents: diaper)
                case .bottle: try model.store.logBottleFeed(for: baby.id)
                case .measurement, .custom, .dose, .note: return
                }
            }
        }
    }

    private func select(_ babyID: BabyID) throws -> Baby? {
        guard let baby = try model.store.baby(babyID) else { return nil }
        model.select(baby.familyID)
        model.select(baby.id)
        return baby
    }
}

private extension Optional {
    var isPresent: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}
