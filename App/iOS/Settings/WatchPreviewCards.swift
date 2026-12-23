import BabylogCore
import BabylogWatchCore
import SwiftUI

/// A 1:1 46mm (208 × 248 pt) interactive preview of the Member's Watch Home screen inside a Series 11/12 graphite case.
struct WatchAppPreview: View {
    let state: WatchResolvedState
    let now: Date
    let categories: [CustomCategory]
    let medications: [Medication]
    var hasMultipleBabies: Bool = false
    @Binding var showingLog: Bool

    @State private var selectedLogAction: QuickAction?

    var body: some View {
        WatchDevice {
            if showingLog {
                WatchLogPreviewScreen(
                    state: state,
                    now: now,
                    categories: categories,
                    medications: medications,
                    initialAction: selectedLogAction,
                    onBackToHome: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            showingLog = false
                        }
                    }
                )
            } else {
                WatchHomePreviewScreen(
                    state: state,
                    now: now,
                    hasMultipleBabies: hasMultipleBabies,
                    onTapAction: { action in
                        selectedLogAction = action
                        withAnimation(.easeInOut(duration: 0.22)) {
                            showingLog = true
                        }
                    }
                )
            }
        }
        .onChange(of: showingLog) { _, isShowingLog in
            if !isShowingLog {
                selectedLogAction = nil
            }
        }
    }
}

private enum WatchScreen {
    static let width: CGFloat = 208
    static let height: CGFloat = 248
    static let bezelPadding: CGFloat = 6
    static let casePadding: CGFloat = 4
    static let crownProtrusion: CGFloat = 8
    static let displayRadius: CGFloat = 54
    static let bezelRadius: CGFloat = 60
    static let caseRadius: CGFloat = 64
}

struct WatchDevice<Content: View>: View {
    @ViewBuilder let content: Content

    private var caseWidth: CGFloat {
        WatchScreen.width + (WatchScreen.bezelPadding + WatchScreen.casePadding) * 2
    }

    private var caseHeight: CGFloat {
        WatchScreen.height + (WatchScreen.bezelPadding + WatchScreen.casePadding) * 2
    }

    var body: some View {
        ZStack {
            content
                .frame(width: WatchScreen.width, height: WatchScreen.height)
                .background(.black)
                .clipShape(.rect(cornerRadius: WatchScreen.displayRadius, style: .continuous))
                .padding(WatchScreen.bezelPadding)
                .background(.black, in: .rect(cornerRadius: WatchScreen.bezelRadius, style: .continuous))
                .padding(WatchScreen.casePadding)
                .background(caseMaterial, in: .rect(cornerRadius: WatchScreen.caseRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: WatchScreen.caseRadius, style: .continuous)
                        .strokeBorder(topEdgeHighlight, lineWidth: 1)
                }
                .overlay(alignment: .topTrailing) {
                    ZStack(alignment: .topTrailing) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(crownGradient)
                            .frame(width: 10, height: 40)
                            .overlay {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                            }
                            .offset(x: WatchScreen.crownProtrusion, y: 63)

                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(sideButtonGradient)
                            .frame(width: 4, height: 44)
                            .offset(x: 2.5, y: 151)
                    }
                    .accessibilityHidden(true)
                }
                .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
        }
        .frame(width: caseWidth + WatchScreen.crownProtrusion * 2, height: caseHeight)
        .dynamicTypeSize(.large)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }

    private var caseMaterial: LinearGradient {
        LinearGradient(
            colors: [
                Color(white: 0.22),
                Color(white: 0.11),
                Color(white: 0.08),
                Color(white: 0.15),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var topEdgeHighlight: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.32), location: 0),
                .init(color: .white.opacity(0.10), location: 0.28),
                .init(color: .white.opacity(0.04), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var crownGradient: LinearGradient {
        LinearGradient(
            colors: [Color(white: 0.34), Color(white: 0.16), Color(white: 0.28), Color(white: 0.12)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var sideButtonGradient: LinearGradient {
        LinearGradient(
            colors: [Color(white: 0.28), Color(white: 0.14)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private struct WatchPreviewBackdrop: View {
    let tint: Color

    var body: some View {
        ZStack {
            Color.black
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: tint.opacity(0.04), location: 0.44),
                    .init(color: tint.opacity(0.14), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [tint.opacity(0.16), .clear],
                center: .bottom,
                startRadius: 4,
                endRadius: 160
            )
        }
    }
}

private struct WatchPreviewTopBar: View {
    let babyName: String
    let hasMultipleBabies: Bool
    let now: Date
    var onBack: (() -> Void)? = nil

    var body: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 4) {
                if let onBack {
                    Button(action: onBack) {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white.opacity(0.75))
                            Text(verbatim: babyName)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(verbatim: babyName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if hasMultipleBabies {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 15)
            .padding(.top, 18)

            HStack {
                Spacer(minLength: 0)
                Text(now, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                    .font(.system(size: 16, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
            }
            .padding(.trailing, 15)
            .padding(.top, 18)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct WatchHomePreviewScreen: View {
    let state: WatchResolvedState
    let now: Date
    let hasMultipleBabies: Bool
    let onTapAction: (QuickAction) -> Void

    var body: some View {
        ZStack {
            WatchHomeWash()
            if let baby = state.selectedBaby, let family = state.family {
                let items = state.homeSummaryItems(for: baby.id, now: now)
                WatchHomePatterns(
                    days: state.timeline(for: baby.id, now: now),
                    shown: items.reduce(into: []) { $0.formUnion($1.actions) },
                    nowHour: Calendar.current.clockHours(now),
                    size: CGSize(width: WatchScreen.width, height: WatchScreen.height)
                )
                WatchHomePage(items: items, family: family, now: now, scale: 1) { onTapAction($0.action) }
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("watchSettings.previewActivity")
            }
            WatchPreviewTopBar(babyName: state.selectedBaby?.name ?? String(localized: "Baby"), hasMultipleBabies: hasMultipleBabies, now: now)
        }
        .frame(width: WatchScreen.width, height: WatchScreen.height)
    }
}

private enum WatchLogPreviewPage: Hashable {
    case action(QuickAction)
    case allActions
}

private struct WatchLogPreviewScreen: View {
    let state: WatchResolvedState
    let now: Date
    let categories: [CustomCategory]
    let medications: [Medication]
    let initialAction: QuickAction?
    let onBackToHome: () -> Void

    @State private var scrollPosition = ScrollPosition(idType: WatchLogPreviewPage.self)
    @State private var isScrolling = false

    private var favorites: [WatchFavoriteItem] {
        guard let baby = state.selectedBaby, let family = state.family else { return [] }
        return family.favorites(for: baby.id)
    }

    private var pages: [WatchLogPreviewPage] {
        favorites.map { .action($0.action) } + [.allActions]
    }

    private var activePage: WatchLogPreviewPage {
        if let current = scrollPosition.viewID(type: WatchLogPreviewPage.self), pages.contains(current) {
            return current
        }
        return pages.first ?? .allActions
    }

    private var activeTint: Color {
        switch activePage {
        case .action(let action):
            actionStyle(for: action, categories: categories, medications: medications).tint
        case .allActions:
            .teal
        }
    }

    var body: some View {
        let rowHeight: CGFloat = 99
        let gap: CGFloat = 6
        let margin = (WatchScreen.height - rowHeight) / 2

        ZStack {
            WatchPreviewBackdrop(tint: activeTint)
                .animation(.easeInOut(duration: 0.22), value: activePage)

            ScrollView(.vertical) {
                LazyVStack(spacing: gap) {
                    ForEach(pages, id: \.self) { page in
                        pageRow(page)
                            .frame(width: WatchScreen.width, height: rowHeight)
                            .scrollTransition(.interactive.threshold(.centered), axis: .vertical) { view, phase in
                                let distance = min(1, abs(phase.value))
                                return view
                                    .opacity(1 - distance * 0.64)
                                    .scaleEffect(1 - distance * 0.14)
                            }
                            .opacity(page == activePage || isScrolling ? 1 : 0)
                            .animation(.easeOut(duration: isScrolling ? 0.08 : 0.16), value: isScrolling)
                            .id(page)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.vertical, margin, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByFew, anchor: .center))
            .scrollPosition($scrollPosition, anchor: .center)
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _, newPhase in
                let moving = newPhase != .idle
                if isScrolling != moving {
                    isScrolling = moving
                }
            }

            WatchPreviewTopBar(
                babyName: state.selectedBaby?.name ?? String(localized: "Baby"),
                hasMultipleBabies: false,
                now: now,
                onBack: onBackToHome
            )

            VStack {
                Spacer(minLength: 0)
                if !isScrolling {
                    bottomControl(for: activePage)
                        .padding(.bottom, 16)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.14), value: isScrolling)
            .allowsHitTesting(false)
        }
        .frame(width: WatchScreen.width, height: WatchScreen.height)
        .onAppear {
            syncInitialPosition()
        }
        .onChange(of: initialAction) { _, _ in
            syncInitialPosition()
        }
        .onChange(of: pages) { _, _ in
            if !pages.contains(activePage), let first = pages.first {
                scrollPosition.scrollTo(id: first, anchor: .center)
            }
        }
    }

    private func syncInitialPosition() {
        let target: WatchLogPreviewPage =
            if let initialAction, pages.contains(.action(initialAction)) {
                .action(initialAction)
            } else {
                pages.first ?? .allActions
            }
        scrollPosition.scrollTo(id: target, anchor: .center)
    }

    @ViewBuilder
    private func pageRow(_ page: WatchLogPreviewPage) -> some View {
        switch page {
        case .action(let action):
            if let item = favorites.first(where: { $0.action == action }),
                let baby = state.selectedBaby,
                let family = state.family
            {
                let style = actionStyle(for: action, categories: categories, medications: medications)
                let title = actionTitle(for: action, categories: categories, medications: medications)
                let subtitle = subtitle(for: item, baby: baby, family: family)
                VStack(spacing: 3) {
                    KindIcon(asset: style.iconAsset, symbol: style.symbol, tint: style.tint, size: 44)
                    Text(verbatim: title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let subtitle {
                        Text(verbatim: subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.60))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else {
                        Text(" ")
                            .font(.system(size: 13))
                            .hidden()
                    }
                }
                .padding(.horizontal, 14)
            }
        case .allActions:
            VStack(spacing: 4) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.teal)
                Text("All actions")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                Text("Tap to browse")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.60))
            }
        }
    }

    @ViewBuilder
    private func bottomControl(for page: WatchLogPreviewPage) -> some View {
        switch page {
        case .action(let action):
            let style = actionStyle(for: action, categories: categories, medications: medications)
            switch action {
            case .breastfeed:
                let suggested = state.selectedBaby?.suggestedBreastSide ?? .right
                HStack(spacing: 0) {
                    sideCapsule(.left, isSuggested: suggested == .left, tint: style.tint)
                    Spacer(minLength: 8)
                    sideCapsule(.right, isSuggested: suggested == .right, tint: style.tint)
                }
                .padding(.horizontal, 14)
            case .pumping:
                let isMoment = state.family?.loggingStyle[.pumping] == .moment
                circleActionButton(symbol: isMoment ? "plus" : "play.fill", tint: style.tint, darkGlyph: false)
            case .sleep:
                circleActionButton(symbol: "play.fill", tint: style.tint, darkGlyph: false)
            case .custom(let id):
                let isTimed = state.family?.category(id)?.mode == .timed && state.family?.loggingStyle[.custom(id)] == .timer
                circleActionButton(symbol: isTimed ? "play.fill" : "plus", tint: style.tint, darkGlyph: false)
            case .bottle, .diaper:
                circleActionButton(symbol: "plus", tint: style.tint, darkGlyph: true)
            case .dose, .measurement, .note:
                circleActionButton(symbol: "plus", tint: style.tint, darkGlyph: false)
            }
        case .allActions:
            EmptyView()
        }
    }

    private func sideCapsule(_ side: Breast, isSuggested: Bool, tint: Color) -> some View {
        Text(side.title)
            .font(.system(size: 13, weight: isSuggested ? .bold : .semibold))
            .foregroundStyle(.white)
            .frame(width: 76, height: 38)
            .glassEffect(isSuggested ? .regular.tint(tint) : .regular, in: .capsule)
    }

    private func circleActionButton(symbol: String, tint: Color, darkGlyph: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: symbol == "plus" ? 20 : 17, weight: .bold))
            .foregroundStyle(darkGlyph ? .black : .white)
            .frame(width: 46, height: 46)
            .glassEffect(.regular.tint(tint), in: .circle)
    }

    private func subtitle(for item: WatchFavoriteItem, baby: WatchBaby, family: WatchFamilyState) -> String? {
        switch item.action {
        case .breastfeed:
            return String(localized: "Next: \(baby.suggestedBreastSide.title)")
        case .pumping:
            return family.loggingStyle[.pumping] == .moment ? String(localized: "Log Both") : String(localized: "Both")
        case .bottle:
            return item.previewDetail
        case .dose:
            guard let amount = item.previewDetail else { return nil }
            return "\(baby.name) · \(amount)"
        case .diaper, .sleep, .custom, .measurement, .note:
            return nil
        }
    }
}

private func actionStyle(for action: QuickAction, categories: [CustomCategory], medications: [Medication]) -> KindStyle {
    switch action {
    case .custom(let id):
        if let category = categories.first(where: { $0.id == id }) {
            return KindStyle(
                title: "\(category.name)",
                symbol: category.symbol,
                iconAsset: category.iconAsset,
                tint: EntryKind.custom.style.tint
            )
        }
        return EntryKind.custom.style
    case .dose(let id):
        if let medication = medications.first(where: { $0.id == id }) {
            return medication.style
        }
        return EntryKind.dose.style
    default:
        return action.kind.style
    }
}

private func actionTitle(for action: QuickAction, categories: [CustomCategory], medications: [Medication]) -> String {
    switch action {
    case .custom, .dose:
        QuickActionLabel(action, categories: categories, medications: medications)?.title
            ?? String(localized: action.kind.style.watchTitle)
    default:
        String(localized: action.kind.style.watchTitle)
    }
}
