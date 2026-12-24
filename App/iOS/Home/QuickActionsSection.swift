import BabylogCore
import SwiftUI

struct QuickActionsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openEntryEditor) private var openEntryEditor
    @Environment(\.outfitLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.windowLayout) private var layout
    let baby: Baby
    let categories: [CustomCategory]
    let runningEntries: [Entry]
    let arrange: () -> Void

    @State private var conflict: TimerConflict?
    @State private var continuing: ContinuePresentation?
    @State private var gridWidth: CGFloat = 0

    private var compact: Bool { look.usesCompactActions(at: dynamicTypeSize) }

    private var isWide: Bool { layout.mode == .wideTabs }

    private var columnCount: Int {
        guard isWide else { return compact ? 4 : 2 }
        let spacing: CGFloat = compact ? 4 : 10
        let fitsEight = (gridWidth - 7 * spacing) / 8 >= 110 && !dynamicTypeSize.isAccessibilitySize
        return fitsEight ? 8 : 4
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: compact ? 4 : 10), count: columnCount)
    }

    var body: some View {
        if isWide {
            VStack(spacing: 10) {
                header
                ViewThatFits(in: .vertical) {
                    grid.fixedSize(horizontal: false, vertical: true)
                    ScrollView { grid }
                }
            }
            .timerConflictPrompt($conflict, for: baby.id, started: started)
        } else {
            Section {
                grid
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } header: {
                header
            }
            .listSectionMargins(.horizontal, 0)
            .timerConflictPrompt($conflict, for: baby.id, started: started)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Quick actions")
                .coversPrint()
                .font(.headline)
                .textCase(nil)
                .foregroundStyle(Color.primary)
            Spacer()
            Button("Edit", action: arrange)
                .coversPrint()
                .font(.subheadline.weight(.semibold))
                .textCase(nil)
        }
        .padding(.horizontal, 20)
    }

    private var grid: some View {
        let medications = model.medications
        let actions = model.quickActions.shown(categories: categories, medications: medications)
        let style = model.loggingStyle
        let nextSide = model.read(nil) { try model.store.nextSide(for: baby.id) }
        let stacksTiles = columnCount == 8 && !compact
        return VStack(spacing: 10) {
            if actions.isEmpty {
                Button(action: arrange) {
                    Label {
                        Text("Add Quick actions")
                    } icon: {
                        AppIcon("ui-plus", size: 22)
                    }
                }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .buttonStyle(.bordered)
                    .coversPrint()
            }

            LazyVGrid(columns: columns, spacing: compact ? 14 : 10) {
                ForEach(actions, id: \.self) { action in
                    tile(action, style: style, nextSide: nextSide, medications: medications)
                        .coversPrint()
                }
                allActions(medications: medications)
                    .coversPrint()
            }
            .environment(\.quickActionTilesStacked, stacksTiles)
            .id(QuickActionGridShape(compact: compact, columns: columnCount))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.quickActions")
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                gridWidth = width
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private func tile(_ action: QuickAction, style: LoggingStyle, nextSide: Breast?, medications: [Medication]) -> some View {
        if let label = QuickActionLabel(action, categories: categories, medications: medications) {
            let running = action.timerKind.flatMap { kind in runningEntries.first { $0.payload.timerKind == kind } }
            QuickActionTile(
                action: action,
                label: label,
                running: running,
                nextSide: action == .breastfeed ? nextSide : nil,
                latest: running == nil ? latestEntry(for: action) : nil,
                longPressName: longPressActionName(for: action, style: style, running: running, nextSide: nextSide, medications: medications),
                continuing: $continuing,
                onContinue: continueLast,
                onStartNew: { prompt in
                    model.attempt { try run(prompt.new, for: prompt.ended.payload.quickAction, zoomingFrom: .quickAction(action)) }
                },
                open: {
                    model.play(.tapped)
                    model.attempt { try start(.openEditor, for: action, anchor: .tile(action), zoomingFrom: .quickAction(action)) }
                },
                longPressed: { longPress(action) }
            )
            .entryEditorZoomSource(.quickAction(action), yieldsToTimerBar: true)
        }
    }

    private func allActions(medications: [Medication]) -> some View {
        AllActionsTile(
            actions: QuickAction.all(categories: categories, medications: medications),
            categories: categories,
            medications: medications
        ) { action in
            model.play(.tapped)
            model.attempt { try run(.openEditor, for: action, zoomingFrom: .allActions) }
        } newMedication: {
            model.play(.tapped)
            if let draft = model.read(nil, { try model.store.medicationDraft(in: model.familyID) }) {
                openEntryEditor(.newMedication(for: baby.id, draft: draft))
            }
        }
        .entryEditorZoomSource(.allActions, yieldsToTimerBar: true)
    }

    private func latestEntry(for action: QuickAction) -> Entry? {
        switch action {
        case .breastfeed, .pumping, .bottle, .diaper, .sleep:
            return model.read(nil) { try model.store.latestEntry(for: baby.id, kind: action.kind) }
        case .dose(let id):
            return model.read(nil) { try model.store.lastDose(of: id, for: baby.id) }
        case .measurement, .note, .custom:
            return nil
        }
    }

    private func longPress(_ action: QuickAction) {
        model.attempt {
            let log = try model.store.longPress(action, style: model.loggingStyle, for: baby.id)
            try start(log, for: action, anchor: .tile(action), zoomingFrom: .quickAction(action))
            if log == .openEditor { model.play(.longPressed) }
        }
    }

    /// Runs a tap or long-press, first asking to continue the last session of its kind when it ended moments ago.
    private func start(_ log: QuickLog, for action: QuickAction, anchor: ContinuePresentation.Anchor, zoomingFrom source: EntryEditorZoomID) throws {
        if let prompt = log.continuePrompt(for: try model.store.continuableEntry(action, for: baby.id)) {
            continuing = ContinuePresentation(anchor: anchor, prompt: prompt)
        } else {
            try run(log, for: action, zoomingFrom: source)
        }
    }

    /// Continues on the chosen Side, or opens the ended session's editor so the Member picks one there.
    private func continueLast(_ prompt: ContinuePrompt) {
        let action = prompt.ended.payload.quickAction
        guard let side = prompt.side else {
            openEntryEditor(.editing(prompt.ended), zoomingFrom: .quickAction(action))
            return
        }
        model.attempt {
            switch try model.continueTimer(prompt.ended.id, on: side) {
            case .started(let entry): started(entry)
            case .conflict(let conflict): self.conflict = conflict
            }
        }
    }

    private func run(_ log: QuickLog, for action: QuickAction, zoomingFrom source: EntryEditorZoomID) throws {
        switch log {
        case .startTimer(let payload):
            switch try model.startTimer(payload, for: baby.id) {
            case .started(let entry): started(entry)
            case .conflict(let conflict): self.conflict = conflict
            }
        case .log(let payload):
            try model.store.log(payload, for: baby.id)
            model.play(.logged)
        case .switchSide(let id, let side):
            try model.store.switchSide(id, to: side)
            model.play(.sideSwitched)
        case .openEditor: openEntryEditor(.logging(try model.store.newEntry(action, style: model.loggingStyle, for: baby.id), for: baby.id), zoomingFrom: source)
        }
    }

    private func longPressActionName(
        for action: QuickAction,
        style: LoggingStyle,
        running: Entry?,
        nextSide: Breast?,
        medications: [Medication]
    ) -> Text? {
        let startsTimer = running != nil || LoggingStyle.Kind(action, categories: categories).map { style[$0] == .timer } == true
        switch action {
        case .measurement, .note:
            return nil
        case .dose(let id):
            guard let medication = medications.first(where: { $0.id == id }),
                  case .log(let amount)? = model.read(nil, { try model.store.doseQuickLog(id, for: baby.id) })
            else { return nil }
            return Text("Log \(medication.unit.formatted(amount)) now")
        case .breastfeed:
            let side = (nextSide ?? .left).title
            return startsTimer ? Text("Start timer on \(Text(side))") : Text("Log \(Text(side)) now")
        case .pumping:
            let side = PumpingBreast.both.title
            return startsTimer ? Text("Start timer on \(Text(side))") : Text("Log \(Text(side)) now")
        case .sleep:
            return Text("Start timer")
        case .bottle, .diaper:
            return Text("Log now")
        case .custom(let id):
            guard let category = categories.first(where: { $0.id == id }) else { return nil }
            if category.mode == .timed, startsTimer {
                return Text("Start timer")
            }
            return Text("Log now")
        }
    }

    private func started(_ timer: Entry) {
        if model.opensEditorOnTimerStart { openEntryEditor(.editing(timer), zoomingFrom: .timer(timer.id)) }
    }
}

private struct QuickActionGridShape: Hashable {
    let compact: Bool
    let columns: Int
}

extension EnvironmentValues {
    @Entry fileprivate var quickActionTilesStacked = false
}

private struct ContinuePresentation {
    enum Anchor: Equatable {
        case tile(QuickAction)
    }

    let anchor: Anchor
    let prompt: ContinuePrompt
}

private struct QuickActionTile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.outfitLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.quickActionTilesStacked) private var stacked
    @ScaledMetric(relativeTo: .caption) private var diaperGlyphSize: CGFloat = 13
    let action: QuickAction
    let label: QuickActionLabel
    let running: Entry?
    let nextSide: Breast?
    let latest: Entry?
    let longPressName: Text?
    @Binding var continuing: ContinuePresentation?
    let onContinue: (ContinuePrompt) -> Void
    let onStartNew: (ContinuePrompt) -> Void
    let open: () -> Void
    let longPressed: () -> Void

    @State private var suppressTapForCurrentPress = false

    private var lastActivity: Date? {
        action == .sleep ? latest?.payload.endedAt : latest?.startedAt
    }

    private var diaperContents: DiaperContents? {
        if case .diaper(let diaper) = latest?.payload { diaper.contents } else { nil }
    }

    var body: some View {
        TimelineView(.periodic(from: running?.startedAt ?? lastActivity ?? model.store.now, by: running != nil ? 1 : 60)) { _ in
            tile(now: model.store.now)
        }
    }

    private func tile(now: Date) -> some View {
        let subtitle = status(now: now)
        return Button {
            if suppressTapForCurrentPress {
                suppressTapForCurrentPress = false
            } else {
                open()
            }
        } label: {
            if look.usesCompactActions(at: dynamicTypeSize) {
                CompactQuickAction(tint: label.tint, isRunning: running != nil, title: running == nil ? compactTitle : subtitle ?? Text(label.title)) {
                    KindIcon(asset: label.iconAsset, symbol: label.symbol, tint: label.tint, size: 31)
                }
            } else {
                QuickActionTileLayout {
                    KindIcon(asset: label.iconAsset, symbol: label.symbol, tint: label.tint, size: 32, badge: true)
                    VStack(alignment: stacked ? .center : .leading, spacing: 1) {
                        Text(label.title)
                            .quickActionTileTitle()
                        if let subtitle {
                            HStack(spacing: 3) {
                                subtitle
                                if let diaperContents {
                                    DiaperGlyph(state: .init(diaperContents))
                                        .frame(width: diaperGlyphSize, height: diaperGlyphSize)
                                }
                            }
                            .font(running != nil ? .caption.monospacedDigit() : .caption)
                            .foregroundStyle(running != nil ? label.tint : Color.primary.opacity(0.72))
                            .lineLimit(2)
                        }
                    }
                }
            }
        }
        .buttonStyle(
            QuickActionTileButtonStyle(
                tint: label.tint,
                isRunning: running != nil,
                onPressBegan: { suppressTapForCurrentPress = false }
            )
        )
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    suppressTapForCurrentPress = true
                    longPressed()
                }
        )
        .continueDialog(for: .tile(action), presenting: $continuing, onContinue: onContinue, onStartNew: onStartNew)
        .accessibilityLabel(label.title)
        .accessibilityValue(accessibilityStatus(subtitle))
        .accessibilityHint(Text("Opens the editor"))
        .accessibilityActions {
            if let longPressName {
                Button(action: longPressed) { longPressName }
            }
        }
    }

    private var compactTitle: Text {
        switch action {
        case .diaper: Text("Diaper")
        case .measurement: Text("Measure")
        default: Text(label.title)
        }
    }

    private func accessibilityStatus(_ subtitle: Text?) -> Text {
        guard let subtitle else { return Text("") }
        guard let diaperContents else { return subtitle }
        return Text("\(subtitle) (\(Text(diaperContents.title)))")
    }

    private func status(now: Date) -> Text? {
        if let running {
            let elapsed = TimerReading(running.payload)?.elapsed(at: now) ?? now.timeIntervalSince(running.startedAt)
            if action == .sleep { return Text("Asleep \(elapsed.timerText)") }
            if case .custom = action { return Text("Running \(elapsed.timerText)") }
            return Text(elapsed.timerText)
        }
        guard let latest, let lastActivity else {
            return nextSide.map { Text("Next: \(Text($0.title))") }
        }
        if case .dose = latest.payload {
            return LastGivenText.text(latest, by: model.name(of: latest.loggedBy), now: now)
        }
        let elapsed = now.timeIntervalSince(lastActivity)
        let units: Set<Duration.UnitsFormatStyle.Unit> = now < WidgetClock.dayBoundary(since: lastActivity) ? [.hours, .minutes] : [.days, .hours]
        let duration = Text(
            Duration.seconds(max(0, elapsed)),
            format: .units(allowed: units, width: .narrow, fractionalPart: .hide(rounded: .down))
        )
        if action == .sleep {
            return elapsed < 60 ? Text("Just woke up") : Text("Woke \(duration) ago")
        }
        let ago = elapsed < 60 ? Text("Just now") : Text("\(duration) ago")
        if let nextSide {
            let side = Text(nextSide.initial).accessibilityLabel(Text(nextSide.title))
            return Text("\(ago) (Next \(side))")
        }
        return ago
    }
}

private struct QuickActionTileLayout<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.quickActionTilesStacked) private var centered
    @ViewBuilder let content: Content

    var body: some View {
        let stacked = centered || dynamicTypeSize >= .xxxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: centered ? .center : .leading, spacing: centered ? 8 : 6))
            : AnyLayout(HStackLayout(spacing: 6))
        layout {
            content
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .padding(.horizontal, centered ? 4 : 8)
        .padding(.vertical, stacked ? 10 : 8)
        .frame(maxWidth: .infinity, minHeight: centered ? 90 : 62, maxHeight: .infinity, alignment: centered ? .center : .leading)
    }
}

private extension View {
    func quickActionTileTitle() -> some View {
        self
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .lineLimit(2)
    }
}

struct QuickActionTileButtonStyle: ButtonStyle {
    let tint: Color
    let isRunning: Bool
    let onPressBegan: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .quickActionPad(
                tint: tint,
                isRunning: isRunning,
                isPressed: configuration.isPressed
            )
            .contentShape(.rect(cornerRadius: 16))
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { onPressBegan() }
            }
    }
}

private struct AllActionsTile: View {
    @Environment(\.iconStyle) private var iconStyle
    @Environment(\.outfitLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let actions: [QuickAction]
    let categories: [CustomCategory]
    let medications: [Medication]
    let open: (QuickAction) -> Void
    let newMedication: () -> Void

    var body: some View {
        if look.usesCompactActions(at: dynamicTypeSize) {
            // Menu expands its label's glass to the full hit area. Keep the compact action outside it.
            CompactQuickAction(tint: .secondary, isRunning: false, title: Text("All actions")) {
                AppIcon("ui-grid", size: 28)
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
            .overlay {
                menu {
                    Color.clear.contentShape(.rect)
                }
                .accessibilityLabel("All actions")
            }
        } else {
            menu {
                QuickActionTileLayout {
                    AppIcon("ui-grid", size: 26)
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                    Text("All actions")
                        .quickActionTileTitle()
                }
                .quickActionPad(tint: .secondary)
                .contentShape(.rect(cornerRadius: 16))
            }
        }
    }

    private func menu<LabelContent: View>(@ViewBuilder label: () -> LabelContent) -> some View {
        Menu {
            Section {
                buttons(actions.filter { $0.kind != .dose })
            }
            Section {
                buttons(actions.filter { $0.kind == .dose })
                Button(action: newMedication) {
                    Label("New Medication", image: iconStyle.assetName(for: "ui-plus"))
                }
            }
        } label: {
            label()
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.968, pressedOpacity: 0.92))
        .accessibilityHint(Text("Shows every kind you can log"))
    }

    private func buttons(_ actions: [QuickAction]) -> some View {
        ForEach(actions, id: \.self) { action in
            if let label = QuickActionLabel(action, categories: categories, medications: medications) {
                Button {
                    open(action)
                } label: {
                    if let asset = label.iconAsset {
                        Label(label.title, image: iconStyle.assetName(for: asset))
                    } else {
                        Label(label.title, systemImage: iconStyle.symbolName(for: label.symbol))
                    }
                }
            }
        }
    }
}

extension ContinuePrompt {
    private var isPumping: Bool { ended.kind == .pumping }

    var title: LocalizedStringResource {
        isPumping ? "Continue the last Pumping?" : "Continue the last feed?"
    }

    var continueTitle: LocalizedStringResource {
        isPumping ? "Continue Last Pumping" : "Continue Last Feed"
    }

    var newTitle: LocalizedStringResource {
        isPumping ? "New Pumping" : "New Feed"
    }
}

extension View {
    fileprivate func continueDialog(
        for anchor: ContinuePresentation.Anchor,
        presenting: Binding<ContinuePresentation?>,
        onContinue: @escaping (ContinuePrompt) -> Void,
        onStartNew: @escaping (ContinuePrompt) -> Void
    ) -> some View {
        let prompt = presenting.wrappedValue?.anchor == anchor ? presenting.wrappedValue?.prompt : nil
        return confirmationDialog(
            prompt?.title ?? "",
            isPresented: Binding { prompt != nil } set: { if !$0, presenting.wrappedValue?.anchor == anchor { presenting.wrappedValue = nil } },
            titleVisibility: .visible,
            presenting: prompt
        ) { prompt in
            Button(prompt.continueTitle) { onContinue(prompt) }
            Button(prompt.newTitle) { onStartNew(prompt) }
            Button("Cancel", role: .cancel) {}
        } message: { prompt in
            if let end = prompt.ended.payload.endedAt {
                Text("It ended at \(Text(end, style: .time)).")
            }
        }
    }
}

struct QuickActionLabel {
    let title: String
    let symbol: String
    let iconAsset: String?
    let tint: Color

    init?(_ action: QuickAction, categories: [CustomCategory], medications: [Medication]) {
        switch action {
        case .custom(let id):
            guard let category = categories.first(where: { $0.id == id }) else { return nil }
            let style = category.style
            title = category.name
            symbol = style.symbol
            iconAsset = style.iconAsset
            tint = style.tint
        case .dose(let id):
            guard let medication = medications.first(where: { $0.id == id }) else { return nil }
            let style = medication.style
            title = medication.name
            symbol = style.symbol
            iconAsset = style.iconAsset
            tint = style.tint
        default:
            let descriptor = action.kind.descriptor
            title = String(localized: descriptor.title)
            symbol = descriptor.symbol
            iconAsset = descriptor.iconAsset
            tint = descriptor.tint
        }
    }
}

extension QuickActionLabel {
    var row: some View {
        Label {
            Text(title)
        } icon: {
            KindIcon(asset: iconAsset, symbol: symbol, tint: tint, size: 20)
        }
    }
}

struct QuickActionsEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showsActionsSettings = false

    var body: some View {
        let categories = model.customCategories
        let medications = model.medications
        let arrangement = model.quickActions
        let shown = arrangement.shown(categories: categories, medications: medications)
        NavigationStack {
            List {
                OutfitRows {
                    Section {
                        ForEach(shown, id: \.self) { action in
                            row(action, categories: categories, medications: medications)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button("Hide", role: .destructive) {
                                        withAnimation {
                                            model.quickActions.remove(action)
                                        }
                                    }
                                }
                        }
                        .onMove { from, to in
                            guard let index = from.first else { return }
                            model.quickActions.move(shown[index], before: to < shown.count ? shown[to] : nil)
                        }
                        .onDelete { offsets in
                            withAnimation {
                                for index in offsets {
                                    model.quickActions.remove(shown[index])
                                }
                            }
                        }
                    } header: {
                        Text("On the Home Screen")
                    } footer: {
                        Text("Only you see this arrangement, and only on this iPhone.")
                    }
                    let addable = arrangement.addable(categories: categories, medications: medications)
                    if !addable.isEmpty {
                        Section("More Quick actions") {
                            ForEach(addable, id: \.self) { action in
                                Button {
                                    withAnimation {
                                        model.quickActions.add(action)
                                    }
                                } label: {
                                    HStack(spacing: 16) {
                                        AppIcon("ui-plus-circle", size: 27)
                                            .foregroundStyle(.green)
                                            .accessibilityHidden(true)
                                        row(action, categories: categories, medications: medications)
                                    }
                                }
                                .tint(.primary)
                                .accessibilityHint(Text("Adds it to the Home Screen"))
                            }
                        }
                    }
                    Section {
                        Button {
                            showsActionsSettings = true
                        } label: {
                            HStack {
                                Text("Logging style and timers")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .tint(.primary)
                    } footer: {
                        Text("Timer or Moment for each kind lives in Settings → Actions.")
                    }
                }
            }
            .outfitList(.settings)
            .environment(\.editMode, .constant(.active))
            .navigationDestination(isPresented: $showsActionsSettings) {
                ActionsSettingsScreen()
            }
            .navigationTitle("Quick actions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ action: QuickAction, categories: [CustomCategory], medications: [Medication]) -> some View {
        QuickActionLabel(action, categories: categories, medications: medications)?.row
    }
}
