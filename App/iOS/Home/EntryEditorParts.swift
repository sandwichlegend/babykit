import BabylogCore
import SwiftUI

extension EnvironmentValues {
    /// The Kind's color, which tints the editor's labels, controls, and backdrop.
    @Entry var editorTint: Color = .accentColor
}


/// A LunIcons asset (`ui-*`, `glyph-*`) when named, otherwise an SF Symbol.
struct EditorIcon: View {
    let name: String
    let size: CGFloat

    init(_ name: String, size: CGFloat) {
        self.name = name
        self.size = size
    }

    var body: some View {
        if name.hasPrefix("ui-") || name.hasPrefix("glyph-") {
            AppIcon(name, size: size)
        } else {
            Image(systemName: name).font(.system(size: size * 0.9))
        }
    }
}

/// An icon and a one- or two-word label.
struct EditorLabel: View {
    @Environment(\.editorTint) private var tint
    let symbol: String
    let title: LocalizedStringKey

    var body: some View {
        HStack(spacing: 12) {
            EditorIcon(symbol, size: 20)
                .font(.body.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 28)
            Text(title)
        }
    }
}

/// A label on the left and its value on the right.
struct EditorRow<Value: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 8) {
            EditorLabel(symbol: symbol, title: title)
            Spacer(minLength: 8)
            value
        }
        .padding(.horizontal, EditorLayout.inset)
        .frame(minHeight: EditorLayout.rowHeight)
    }
}

/// How long ago, then the time as the clock shows it, on one line. Tapping "Now" or an unpicked default on a new
/// Entry offers recent times or the wheel; tapping a selected clock time opens the wheel directly.
struct TimeValue: View {
    @Environment(AppModel.self) private var model
    @Binding var date: Date
    var isDefault = false
    @State private var picking = false
    @State private var draft: Date?

    var body: some View {
        let now = model.store.now
        let ago = now.timeIntervalSince(date)
        let isNow = abs(ago) < 60
        control(showsSuggestions: isNow || isDefault, isNow: isNow, ago: ago, now: now)
            .accessibilityValue(Text(date.formatted(date: .omitted, time: .shortened)))
            // The wheel edits a draft and applies it on close, so a wheel passing now on its way doesn't clip the length.
            .sheet(isPresented: $picking, onDismiss: applyDraft) {
                TimeWheel(date: Binding { draft ?? date } set: { draft = $0 }, latest: now)
                    .padding()
                    .presentationDetents([.height(280)])
            }
    }

    @ViewBuilder
    private func control(showsSuggestions: Bool, isNow: Bool, ago: TimeInterval, now: Date) -> some View {
        let label = HStack(alignment: .firstTextBaseline, spacing: 6) {
            if ago >= 60 {
                Text(Self.ago(ago, date: date, now: now))
                    .font(.subheadline)
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
            }
            Text(isNow ? String(localized: "Now") : date.formatted(date: .omitted, time: .shortened))
                .fontWeight(.semibold)
                // Concrete label color so a wrapping Menu doesn't tint it with the Outfit's brand color.
                .foregroundStyle(Color(uiColor: .label))
        }
        .lineLimit(1)
        .editorValuePill()

        if showsSuggestions {
            Menu {
                Button("Now") { date = now }
                ForEach([5, 10, 15, 30], id: \.self) { minutes in
                    Button("\(minutes) min ago") {
                        date = now.addingTimeInterval(TimeInterval(-minutes * 60))
                    }
                }
                Divider()
                Button("Pick a time…", systemImage: "clock") { picking = true }
            } label: {
                label
            }
        } else {
            Button { picking = true } label: {
                label
            }
            .buttonStyle(TactileButtonStyle(pressedScale: 0.95, pressedOpacity: 0.72))
        }
    }

    private func applyDraft() {
        if let draft { date = draft }
        draft = nil
    }

    private static func ago(_ seconds: TimeInterval, date: Date, now: Date) -> String {
        let calendar = Calendar.current
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return String(localized: "Yesterday")
        }
        let length = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
        return String(localized: "\(length) ago")
    }
}

/// A length in hours and minutes. Tapping it opens the Clock app's timer wheel.
struct LengthValue: View {
    @Binding var seconds: TimeInterval
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            Text(EntryEditorContent.length(seconds))
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .editorValuePill()
        }
        .buttonStyle(TactileButtonStyle(pressedScale: 0.95, pressedOpacity: 0.72))
        .accessibilityLabel(Text("Length"))
        .accessibilityValue(Text(EntryEditorContent.length(seconds)))
        .sheet(isPresented: $picking) {
            VStack(spacing: 8) {
                Text("Length").font(.headline).padding(.top, 16)
                LengthWheel(seconds: $seconds)
            }
            .presentationDetents([.height(300)])
        }
    }
}

/// The hours-and-minutes wheel from the Clock app's timer.
/// Date and time wheels, none after `latest`. Stands in for SwiftUI's DatePicker, which the lint keeps out.
struct TimeWheel: UIViewRepresentable {
    @Binding var date: Date
    let latest: Date

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .dateAndTime
        picker.preferredDatePickerStyle = .wheels
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.date = $date
        picker.maximumDate = latest
        if picker.date != date { picker.date = date }
    }

    func makeCoordinator() -> Coordinator { Coordinator(date: $date) }

    final class Coordinator: NSObject {
        var date: Binding<Date>
        init(date: Binding<Date>) { self.date = date }
        @objc func changed(_ picker: UIDatePicker) { date.wrappedValue = picker.date }
    }
}

struct LengthWheel: UIViewRepresentable {
    @Binding var seconds: TimeInterval

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .countDownTimer
        picker.preferredDatePickerStyle = .wheels
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        picker.countDownDuration = max(60, seconds)
        DispatchQueue.main.async { picker.countDownDuration = max(60, seconds) }
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.seconds = $seconds
        let wanted = max(60, (seconds / 60).rounded(.down) * 60)
        if picker.countDownDuration != wanted { picker.countDownDuration = wanted }
    }

    func makeCoordinator() -> Coordinator { Coordinator(seconds: $seconds) }

    final class Coordinator: NSObject {
        var seconds: Binding<TimeInterval>
        init(seconds: Binding<TimeInterval>) { self.seconds = seconds }
        @objc func changed(_ picker: UIDatePicker) { seconds.wrappedValue = picker.countDownDuration }
    }
}

/// Swipe a card left to show Delete; tap it, or swipe all the way, to remove the card.
struct SwipeToDelete: ViewModifier {
    let enabled: Bool
    let label: Text
    let delete: () -> Void
    @State private var offset: CGFloat = 0
    @State private var dragStart: CGFloat = 0
    private let reveal: CGFloat = 88

    func body(content: Content) -> some View {
        if enabled {
            ZStack(alignment: .trailing) {
                Button(role: .destructive) { remove() } label: {
                    VStack(spacing: 4) {
                        EditorIcon("ui-trash", size: 20)
                        Text("Delete").font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: max(reveal, -offset))
                    .frame(maxHeight: .infinity)
                    .background(.red, in: .rect(cornerRadius: EditorLayout.radius))
                }
                .buttonStyle(.plain)
                .opacity(offset < 0 ? 1 : 0)
                .accessibilityHidden(true)
                content
                    .offset(x: offset)
                    .gesture(
                        HorizontalSwipePanGesture(
                            isEnabled: true,
                            isOpen: offset < 0,
                            onBegan: { dragStart = offset },
                            onChanged: { offset = min(0, dragStart + $0) },
                            onEnded: { velocity in
                                if offset < -220 || (offset < -reveal * 0.9 && velocity < -1400) {
                                    remove()
                                } else {
                                    let opens = offset < -reveal / 2 || (velocity < -450 && offset < -16)
                                    withAnimation(.snappy) { offset = opens ? -reveal : 0 }
                                }
                            }
                        )
                    )
            }
            .accessibilityAction(named: label) { remove() }
        } else {
            content
        }
    }

    private func remove() {
        withAnimation(.snappy) {
            offset = 0
            delete()
        }
    }
}

extension View {
    func swipeToDelete(enabled: Bool, label: Text, delete: @escaping () -> Void) -> some View {
        modifier(SwipeToDelete(enabled: enabled, label: label, delete: delete))
    }
}

/// A Side choice with an arrow, so a Side reads without its word.
protocol ArrowSide: TitledSideChoice {
    var arrowIcon: String { get }
}

extension Breast: ArrowSide {
    var arrowIcon: String { PumpingBreast(self).arrowIcon }
}

extension PumpingBreast: ArrowSide {}

extension PumpingBreast {
    /// Which way the Side points, so it reads without the word.
    var arrowIcon: String {
        switch self {
        case .left: "ui-arrow-left-circle"
        case .right: "ui-arrow-right-circle"
        case .both: "ui-venn-diagram"
        }
    }
}

extension View {
    /// A slow swell while something runs. Custom icons can't take `symbolEffect`.
    @ViewBuilder
    func breathing(_ active: Bool) -> some View {
        if active {
            phaseAnimator([false, true]) { view, big in
                view.scaleEffect(big ? 1.08 : 0.94).opacity(big ? 1 : 0.75)
            } animation: { _ in .easeInOut(duration: 1.1) }
        } else {
            self
        }
    }
}

/// The Kind's glyph in a round glass, glowing while its timer runs.
struct GlyphMedallion<Glyph: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.editorTint) private var tint
    let active: Bool
    @ViewBuilder var glyph: Glyph

    var body: some View {
        glyph
            .foregroundStyle(tint)
            .frame(width: 56, height: 56)
            .background {
                if active {
                    Circle()
                        .fill(tint.opacity(colorScheme == .dark ? 0.28 : 0.18))
                        .blur(radius: 14)
                        .scaleEffect(1.25)
                }
            }
            .glassEffect(
                .regular.tint(tint.opacity(colorScheme == .dark ? (active ? 0.30 : 0.14) : (active ? 0.16 : 0.08))),
                in: .circle
            )
            .anchorPreference(key: TimerGlyphBounds.self, value: .bounds) { $0 }
    }
}

/// A Side's arrow over its name and time, with play or pause in the inner top corner. Before the timer starts there's
/// no play icon, and the Side fed last carries a Last session tab.
struct SideButton: View {
    @Environment(\.editorTint) private var tint
    let side: PumpingBreast
    let time: TimerReading.SideTime?
    let running: Bool
    var continues = false
    var idle = false
    let glass: Namespace.ID
    var lastSession = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                VStack(spacing: 6) {
                    EditorIcon(side.arrowIcon, size: 38).breathing(running)
                    words
                }
                .padding(.vertical, 20)
                .padding(.horizontal, 30)
                .frame(maxWidth: .infinity)
                .overlay(alignment: side == .right ? .topLeading : .topTrailing) {
                    if !idle {
                        EditorIcon(running ? "ui-pause" : continues ? "ui-rotate-cw" : "ui-play", size: 16)
                            .padding(16)
                    }
                }
                .foregroundStyle(running ? Color.white : tint)
                .contentShape(.rect(cornerRadius: 30))
                .glassEffect(.editor(tint, on: running), in: .rect(cornerRadius: 30))
                .glassEffectID(side, in: glass)
                if lastSession {
                    Text("Last session")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 24)
                        .glassEffect(.regular, in: .capsule)
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .top)))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(continues ? Text("Continue on \(Text(side.title))") : running ? Text("Pause \(Text(side.title))") : Text("Play \(Text(side.title))"))
        .accessibilityHint(lastSession ? Text("Last session") : Text(verbatim: ""))
    }

    /// The Side's name over its time.
    private var words: some View {
        VStack(spacing: 0) {
            Text(side.title).font(.headline)
            if let time {
                StoreSideTimeText(time: time)
                    .font(.subheadline.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(0.85)
                    .contentTransition(.numericText())
            }
        }
    }
}

/// One wide button for a timer with no Sides.
struct MainButton: View {
    @Environment(\.editorTint) private var tint
    let symbol: String
    let title: LocalizedStringKey
    let filled: Bool
    var pulses = false
    /// Names its glass so it morphs in place between states; two in one card need different IDs.
    var id = "main"
    let glass: Namespace.ID
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                EditorIcon(symbol, size: 18)
                    .breathing(pulses)
            }
            .contentTransition(.identity)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(filled ? Color.white : tint)
            .contentShape(.capsule)
            .glassEffect(.editor(tint, on: filled), in: .capsule)
            .glassEffectID(id, in: glass)
        }
        .buttonStyle(.plain)
    }
}

/// Equal-width choices, every option in view.
struct Chips<Option: Hashable, Title: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.editorTint) private var tint
    let options: [Option]
    let selection: Option?
    var tall = false
    /// Sits straight on the editor's color field rather than inside a glass panel, so each chip is glass.
    var onField = false
    @ViewBuilder let title: (Option) -> Title
    let pick: (Option) -> Void

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    let isOn = option == selection
                    let button = Button { pick(option) } label: {
                        chip(title(option), isOn: isOn)
                    }
                    Group {
                        // Interactive glass answers a touch itself; the tactile squeeze is for the flat chips.
                        if onField { button.buttonStyle(.plain) } else { button.buttonStyle(TactileButtonStyle()) }
                    }
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    @ViewBuilder
    private func chip(_ label: Title, isOn: Bool) -> some View {
        let styled = label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: tall ? 64 : 44)
            .foregroundStyle(isOn ? Color.white : tint)
        if onField {
            styled.editorTile(isOn: isOn, cornerRadius: 20)
        } else {
            styled.background(isOn ? tint : tint.opacity(colorScheme == .dark ? 0.2 : 0.1), in: .capsule)
        }
    }
}

/// Left, Both, and Right as equal chips, each arrow on its own outer edge.
struct SideChips: View {
    @Environment(\.editorTint) private var tint
    let selection: PumpingBreast
    let pick: (PumpingBreast) -> Void
    @Namespace private var chips

    var body: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 8) {
                ForEach([PumpingBreast.left, .both, .right], id: \.self) { side in
                    let isOn = side == selection
                    Button { withAnimation(.bouncy) { pick(side) } } label: {
                        HStack(spacing: 6) {
                            if side != .right { EditorIcon(side.arrowIcon, size: 16) }
                            Text(side.title)
                            if side == .right { EditorIcon(side.arrowIcon, size: 16) }
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(isOn ? Color.white : tint)
                        .contentShape(.capsule)
                        .glassEffect(.editor(tint, on: isOn), in: .capsule)
                        // The picked chip's tinted glass carries one ID, so a new pick flows across rather than blinking.
                        .glassEffectID(isOn ? "picked" : String(describing: side), in: chips)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }
}

/// Sides in the order they were fed. Tapping adds a Side to the end or takes it out.
struct OrderedSides<Choice: TitledSideChoice>: View {
    @Environment(\.editorTint) private var tint
    let choices: [Choice]
    let picked: [Choice]
    let set: ([Choice]) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(choices, id: \.self) { choice in
                let position = picked.firstIndex(of: choice)
                Button {
                    withAnimation(.snappy) {
                        if let position, picked.count > 1 {
                            var copy = picked; copy.remove(at: position); set(copy)
                        } else if position == nil {
                            set(picked + [choice])
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(choice.title)
                        if let position {
                            Text(verbatim: "\(position + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(tint)
                                .frame(width: 18, height: 18)
                                .background(.white, in: .circle)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .foregroundStyle(position != nil ? Color.white : tint)
                    .background(position != nil ? tint : tint.opacity(0.1), in: .capsule)
                }
                .buttonStyle(TactileButtonStyle())
                .accessibilityLabel(Text(choice.title))
                .accessibilityValue(position.map { Text("Side \($0 + 1)") } ?? Text(verbatim: ""))
                .accessibilityAddTraits(position != nil ? .isSelected : [])
            }
        }
    }
}

/// A Diaper change content: its glyph over its name.
struct DiaperChip: View {
    let state: DiaperGlyph.State
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                DiaperGlyph(state: state, monochrome: isOn ? .white : nil)
                    .frame(width: 32, height: 32)
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isOn ? Color.white : .primary)
            .frame(maxWidth: .infinity, minHeight: 84)
            .editorTile(isOn: isOn, cornerRadius: 22)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A number with − and + on either side. Typing works too.
struct AmountCard: View {
    @Environment(\.editorTint) private var tint
    let title: LocalizedStringKey?
    @Binding var value: Double?
    let unit: String
    let step: Double
    let fractionDigits: Int
    /// Leaves out the card, for two amounts in one card.
    var bare = false
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private static let numberFont = Font.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit()

    var body: some View {
        let content = VStack(spacing: 6) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                stepButton("ui-minus", label: "Less") { nudge(-step) }
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    // Sizes the field to its text plus room for the centered caret, which a fixed-size field clips.
                    Text(verbatim: text.isEmpty ? "0" : text)
                        .font(Self.numberFont)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .opacity(0)
                        .accessibilityHidden(true)
                        .overlay {
                            TextField("0", text: $text)
                                .keyboardType(.decimalPad)
                                .font(Self.numberFont)
                                .multilineTextAlignment(.center)
                                .tint(tint)
                                .focused($isFocused)
                        }
                    Text(verbatim: unit)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
                .onTapGesture { isFocused = true }
                stepButton("ui-plus", label: "More") { nudge(step) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, bare ? 6 : 14)
        .onAppear { text = format(value) }
        .onChange(of: isFocused) { _, focused in
            guard focused, !text.isEmpty else { return }
            // Use the responder chain instead of TextField(_:text:selection:), which hides the caret on empty fields.
            let untouched = text
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                if isFocused, text == untouched {
                    UIApplication.shared.sendAction(#selector(UIResponderStandardEditActions.selectAll(_:)), to: nil, from: nil, for: nil)
                }
            }
        }
        .onChange(of: text) {
            if text != format(value) { value = parse(text) }
        }
        // A change from elsewhere, such as 16 oz rolling into a pound or a synced edit. Typing that already reads as
        // this value, such as "4,", stays as typed.
        .onChange(of: value) {
            if format(parse(text)) != format(value) { text = format(value) }
        }

        if bare { content } else { content.glassPanel() }
    }

    private func stepButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            EditorIcon(symbol, size: 22)
                .frame(width: 48, height: 48)
                .foregroundStyle(tint)
                .background(tint.opacity(0.12), in: .circle)
        }
        .buttonStyle(TactileButtonStyle())
        .accessibilityLabel(Text(label))
        .sensoryFeedback(.increase, trigger: value)
    }

    private func nudge(_ delta: Double) {
        let next = Self.stepped(from: value, by: delta, fractionDigits: fractionDigits)
        value = next
        text = format(next)
    }

    private func parse(_ text: String) -> Double? {
        Self.parse(text)
    }

    private func format(_ value: Double?) -> String {
        Self.format(value, fractionDigits: fractionDigits)
    }

    static func stepped(from value: Double?, by delta: Double, fractionDigits: Int) -> Double {
        let scale = pow(10, Double(fractionDigits))
        return max(0, ((value ?? 0) + delta) * scale).rounded() / scale
    }

    static func parse(_ text: String, locale: Locale = .autoupdatingCurrent) -> Double? {
        try? Double(text, format: .number.locale(locale))
    }

    /// Zero shows as the "0" placeholder, so typing into a field nobody filled in, such as ounces after pounds, starts
    /// fresh instead of next to a 0.
    static func format(_ value: Double?, fractionDigits: Int, locale: Locale = .autoupdatingCurrent) -> String {
        guard let value, value != 0 else { return "" }
        return value.formatted(.number.locale(locale).precision(.fractionLength(0...fractionDigits)).grouping(.never))
    }
}

struct VerticalIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 4) {
            configuration.icon.font(.title3)
            configuration.title
        }
    }
}

extension LabelStyle where Self == VerticalIconLabelStyle {
    static var verticalIcon: VerticalIconLabelStyle { .init() }
}

// MARK: - Surfaces

/// The editor's field metrics.
enum EditorLayout {
    static let radius: CGFloat = 26
    /// The gap between fields.
    static let spacing: CGFloat = 15
    /// A field's inner margin, which rows and their dividers line up on.
    static let inset: CGFloat = 17
    static let rowHeight: CGFloat = 56
}

extension View {
    /// A glass panel holding flat controls, so no glass sits on glass.
    func glassPanel() -> some View {
        glassEffect(.regular, in: .rect(cornerRadius: EditorLayout.radius, style: .continuous))
    }

    /// A choice that sits straight on the backdrop, such as a Diaper contents or Measurement tile.
    func editorTile(isOn: Bool, cornerRadius: CGFloat) -> some View {
        modifier(EditorTile(isOn: isOn, cornerRadius: cornerRadius))
    }

    /// A tappable time or length, in ink on a quiet gray, like a system date pill.
    func editorValuePill() -> some View {
        modifier(EditorValuePill())
    }

    /// The timer area: no panel, its glass controls share one container so they morph between idle, running, and ended.
    func glassHero() -> some View {
        GlassEffectContainer(spacing: 0) { self }
    }
}

/// Off, a tile is clear glass. On, it fills with the Kind's color.
private struct EditorTile: ViewModifier {
    @Environment(\.editorTint) private var tint
    let isOn: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .contentShape(shape)
            .glassEffect(.editor(tint, on: isOn), in: shape)
    }
}

private struct EditorValuePill: ViewModifier {

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 10, style: .continuous))
    }
}

extension Glass {
    /// Clear glass with a tinted label when off, tinted glass with a white label when on. Both answer a touch.
    static func editor(_ tint: Color, on: Bool) -> Glass {
        on ? .regular.tint(tint).interactive() : .regular.interactive()
    }
}
