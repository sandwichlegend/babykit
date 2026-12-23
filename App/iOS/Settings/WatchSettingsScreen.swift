import BabylogCore
import BabylogWatchCore
import SwiftUI

/// Which activities the Member's Watch shows on Home and which it shows when scrolling, above a live 1:1 preview.
struct WatchSettingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(PhoneWatchSession.self) private var session: PhoneWatchSession?
    @State private var showingLog = false

    var body: some View {
        let baby = model.currentBaby
        let favorites = model.watchFavoriteItems(for: baby?.id)
        let categories = model.customCategories
        let medications = model.medications
        let now = model.store.now
        let homeChoices = model.watchHomeChoices
        let previewState = WatchPreviewFixtures.makePreviewState(
            favorites: favorites,
            units: model.unitSystem,
            loggingStyle: model.loggingStyle,
            mode: .noTimer,
            now: now,
            babyName: baby?.name ?? String(localized: "Baby"),
            categories: categories,
            homeChoices: homeChoices,
            medications: medications
        )

        Form {
            Section {
                VStack(spacing: 20) {
                    WatchAppPreview(
                        state: previewState,
                        now: now,
                        categories: categories,
                        medications: medications,
                        hasMultipleBabies: model.babies.count > 1,
                        showingLog: $showingLog
                    )
                    .accessibilityHint("Sample data")

                    Picker("Watch screen", selection: $showingLog) {
                        Text("Home").tag(false)
                        Text("When scrolling").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("watchSettings.screen")
                }
                .padding(.vertical, 6)
                .listRowInsets(EdgeInsets())
                .coversPrint()
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            OutfitRows {
                if showingLog {
                    activities(
                        title: "Scroll down from Home to log these",
                        note: "They follow this order. The rest stay in All actions.",
                        shown: favorites.map(\.action),
                        hidden: model.addableWatchFavorites,
                        add: model.addWatchFavorite,
                        remove: model.removeWatchFavorite,
                        move: model.moveWatchFavorite,
                        key: \.storageKey,
                        label: actionLabel
                    )
                } else {
                    activities(
                        title: "Home shows up to four at a time",
                        note: "Check as many as you like. Activities logged in the last day come first, in this order.",
                        shown: homeChoices,
                        hidden: model.addableWatchHomeChoices,
                        // Home with nothing to show would be a blank screen.
                        keepsLast: true,
                        add: model.addWatchHomeChoice,
                        remove: model.removeWatchHomeChoice,
                        move: model.moveWatchHomeChoice,
                        key: \.storageKey,
                        label: choiceLabel
                    )
                }
                if let problem {
                    Section {
                        LabeledContent {
                            Text(problem)
                        } label: {
                            Label("Apple Watch", systemImage: "applewatch")
                        }
                    }
                }
            }
        }
        .outfitList(.settings)
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Watch")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// One checklist: what the Watch shows, in order, then what it doesn't.
    private func activities<Item: Hashable, RowLabel: View>(
        title: LocalizedStringKey,
        note: LocalizedStringKey,
        shown: [Item],
        hidden: [Item],
        keepsLast: Bool = false,
        add: @escaping (Item) -> Void,
        remove: @escaping (Item) -> Void,
        move: @escaping (Item, Item?) -> Void,
        key: KeyPath<Item, String>,
        label: @escaping (Item) -> RowLabel
    ) -> some View {
        Section {
            ForEach(shown, id: \.self) { item in
                row(label(item), key: item[keyPath: key], isShown: true) { remove(item) }
                    .disabled(keepsLast && shown.count == 1)
            }
            .onMove { from, to in
                guard let index = from.first else { return }
                move(shown[index], to < shown.count ? shown[to] : nil)
            }
            ForEach(hidden, id: \.self) { item in
                row(label(item), key: item[keyPath: key], isShown: false) { add(item) }
            }
        } header: {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                Text(note)
                    .font(.footnote)
                    .fontWeight(.regular)
            }
            .textCase(nil)
        }
    }

    private func row(_ label: some View, key: String, isShown: Bool, toggle: @escaping () -> Void) -> some View {
        Button {
            withAnimation { toggle() }
        } label: {
            HStack(spacing: 16) {
                Image(systemName: isShown ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isShown ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .accessibilityHidden(true)
                label
                    .foregroundStyle(Color.primary)
            }
        }
        .accessibilityAddTraits(isShown ? .isSelected : [])
        .accessibilityIdentifier("watchSettings.activity.\(key)")
    }

    @ViewBuilder private func choiceLabel(_ choice: WatchHomeChoice) -> some View {
        switch choice {
        case .lastFeed:
            Label {
                Text("Last feed")
            } icon: {
                KindIcon(asset: "glyph-feeds", symbol: "fork.knife", tint: EntryKind.breastfeed.style.tint, size: 20)
            }
        case .action(let action): actionLabel(action)
        }
    }

    private func actionLabel(_ action: QuickAction) -> some View {
        QuickActionLabel(action, categories: model.customCategories, medications: model.medications)?.row
    }

    private var problem: LocalizedStringKey? {
        guard let session, session.isPaired else { return "Not paired" }
        return session.isWatchAppInstalled ? nil : "App not installed"
    }
}
