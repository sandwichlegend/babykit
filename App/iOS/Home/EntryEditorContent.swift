import BabylogCore
import SwiftUI

/// Everything the editor's content needs from `EntryEditorScreen`, which owns the Entry and stores its changes.
struct EntryEditorContext {
    var payload: Binding<EntryPayload>
    var notes: Binding<String>
    /// The stored Entry as the editor last saw it, or `nil` while logging a new one.
    var existing: Entry?
    var title: Text
    var liveSides: LiveSides?
    var continueSides: ContinueSides?
    var timing: Binding<NewEntryTiming>
    var lastStarted: Breast?
    /// Starts a new Breastfeed or Pumping session on a Side, from the picked start or from now.
    var startAt: (PumpingBreast, Date?) -> Void
    /// The start the Member picked before a new session's first Side, or `nil` for now.
    var liveStart: Binding<Date?>
    /// Auto-filled default start on a new Entry; cleared once the Member picks a time.
    var unpickedStart: Binding<Date?>
    /// Deletes the Entry and closes the editor, when the Member may.
    var delete: (() -> Void)?
    /// Starts a timer with no Sides (Sleep, timed Custom) and keeps the editor open on it.
    var startTimer: () -> Void
    /// Ends a running timer and keeps the editor open on it.
    var endTimer: () -> Void
    var category: CustomCategory?
    var babyID: BabyID

    var isNew: Bool { existing == nil }

    var kindTint: Color { category?.style.tint ?? payload.wrappedValue.kind.descriptor.tint }

    /// The running Side, if any.
    var runningSide: PumpingBreast? {
        guard let live = liveSides, let reading = live.reading else { return nil }
        return live.choices.first { reading.sideTime(for: $0).isRunning }
    }
}

/// What the editor hands a running or about-to-start Breastfeed or Pumping session so it shows big per-Side timers.
struct LiveSides {
    /// `nil` before the Member taps a Side on a new Entry, which shows every timer at 0:00.
    var reading: TimerReading?
    var choices: [PumpingBreast]
    var tint: Color
    var lastStarted: Breast?
    var tap: (PumpingBreast) -> Void
}

/// What the editor hands an ended timed Breastfeed or Pumping session so it offers to continue it on a Side.
struct ContinueSides {
    var choices: [PumpingBreast]
    /// Each Side's time before the break.
    var times: [PumpingBreast: TimeInterval]
    var tint: Color
    var tap: (PumpingBreast) -> Void
}

// MARK: - Title

/// The Kind's name between Discard and Done, with a pulsing Running pill while its timer runs.
struct EntryEditorTitle: View {
    let ctx: EntryEditorContext

    var body: some View {
        VStack(spacing: 3) {
            ctx.title.font(.headline)
            if !ctx.isNew, ctx.payload.wrappedValue.isRunning {
                RunningPill()
            }
        }
        // Toolbar items don't inherit the editor's environment.
        .environment(\.editorTint, ctx.kindTint)
    }
}

private struct RunningPill: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.editorTint) private var tint
    @State private var lit = false

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(tint)
                .frame(width: 7, height: 7)
                .shadow(color: tint.opacity(lit ? 0.65 : 0.15), radius: 3)
                .opacity(lit ? 1 : 0.35)
            Text("Running")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(colorScheme == .dark ? .white.opacity(0.92) : tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .glassEffect(.regular.tint(tint.opacity(colorScheme == .dark ? 0.34 : 0.16)), in: .capsule)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { lit = true }
        }
    }
}

// MARK: - Editor

struct EntryEditorContent: View {
    @Environment(EntryEditorPresentation.self) private var presentation: EntryEditorPresentation?
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.editorTint) private var tint
    let ctx: EntryEditorContext
    @FocusState private var noteFocused: Bool
    @Namespace private var glass

    private var payload: EntryPayload { ctx.payload.wrappedValue }
    private var now: Date { model.store.now }
    private var isLive: Bool { payload.isRunning }

    var body: some View {
        ScrollView {
            VStack(spacing: EditorLayout.spacing) {
                if showsModePicker {
                    modePicker.transition(.move(edge: .top).combined(with: .opacity))
                }
                switch payload {
                case .breastfeed(let breastfeed): breastfeedBody(breastfeed)
                case .pumping(let pumping): pumpingBody(pumping)
                case .bottle(let bottle): bottleBody(bottle)
                case .diaper(let diaper): diaperBody(diaper)
                case .sleep(let sleep): sleepBody(sleep)
                case .measurement(let measurement): measurementBody(measurement)
                case .custom(let custom): customBody(custom)
                case .dose(let dose): doseBody(dose)
                case .note(let note): noteBody(note)
                }
                if case .note = payload {} else { notesCard }
                footer
            }
            .coversPrint()
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y <= -geometry.contentInsets.top + 1
        } action: { _, atTop in
            presentation?.timerSheet?.atTop = atTop
        }
        .scrollDismissesKeyboard(.interactively)
        .outfitBackground(.editor)
    }

    /// Who logged it, the latest edit (which opens its history), and a way to delete it, under a saved Entry.
    @ViewBuilder
    private var footer: some View {
        if let existing = ctx.existing {
            VStack(spacing: 4) {
                Text("Logged by \(model.name(of: existing.loggedBy))")
                if let latest = model.read(nil, { try model.store.editHistory(for: existing.id).first }) {
                    NavigationLink {
                        EntryEditHistoryScreen(entryID: existing.id)
                    } label: {
                        HStack(spacing: 2) {
                            Text("Edited by \(model.editor(of: latest)) · \(model.editedTime(latest))")
                            Image(systemName: "chevron.forward").font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(tint)
                        .frame(minHeight: 32)
                    }
                    .accessibilityIdentifier("editor.editHistory")
                } else if existing.lastEditedBy != existing.loggedBy {
                    Text("Last edited by \(model.name(of: existing.lastEditedBy))")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
        }
        if let delete = ctx.delete {
            Button(role: .destructive, action: delete) {
                Text("Delete Entry")
                    .font(.body.weight(.medium))
                    .foregroundStyle(deleteColor)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(.capsule)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
        }
    }

    private var deleteColor: Color {
        colorScheme == .dark ? Color(rgb: 0xFFADAD) : Color(rgb: 0xB01E28)
    }

    /// A start, a length, and an end, each editable, by the rules in `DateInterval+Editing`. Nothing ends in the future.
    @ViewBuilder
    private func intervalRows(
        start: Date, end: Date,
        startTitle: LocalizedStringKey = "Started", startIcon: String = "ui-play",
        endTitle: LocalizedStringKey = "Ended", endIcon: String = "ui-stop",
        apply: @escaping (DateInterval) -> Void
    ) -> some View {
        let times = DateInterval(start: start, end: max(start, end))
        EditorRow(symbol: startIcon, title: startTitle) {
            timePill(for: Binding { start } set: { apply(times.starting(at: $0, endingBy: now)) })
                .accessibilityIdentifier("editor.start")
        }
        EditorRow(symbol: "ui-hourglass", title: "Length") {
            LengthValue(seconds: Binding { times.duration } set: { apply(times.lasting($0, endingBy: now)) })
                .accessibilityIdentifier("editor.length")
        }
        EditorRow(symbol: endIcon, title: endTitle) {
            timePill(for: Binding { end } set: { apply(times.ending(at: $0, endingBy: now)) })
                .accessibilityIdentifier("editor.end")
        }
    }

    // MARK: Timer or Already done

    private var showsModePicker: Bool {
        ctx.isNew && payload.timings(category: ctx.category).contains(.startTimer)
    }

    /// Now or Earlier. Now starts a timer unless the Member checks Skip timer.
    private var modePicker: some View {
        let timing = ctx.timing
        return Picker("When", selection: Binding { timing.wrappedValue == .logEarlier } set: { earlier in
            timing.wrappedValue = earlier ? .logEarlier : .startTimer
        }) {
            Text("Now").tag(false)
            Text("Earlier").tag(true)
        }
        .pickerStyle(.segmented)
        .controlSize(.large)
        .frame(maxWidth: 248)
        .padding(.bottom, 4)
    }

    private var showsSkipTimer: Bool {
        let timings = payload.timings(category: ctx.category)
        return ctx.isNew && ctx.timing.wrappedValue != .logEarlier && timings.contains(.startTimer) && timings.contains(.logNow)
    }

    /// Logs a new Entry now as a Moment instead of starting a timer. Sits with the Started or Time row it changes.
    @ViewBuilder
    private var skipTimerRow: some View {
        if showsSkipTimer {
            let timing = ctx.timing
            let skipped = timing.wrappedValue == .logNow
            Button {
                withAnimation(.snappy) { timing.wrappedValue = skipped ? .startTimer : .logNow }
            } label: {
                EditorRow(symbol: "ui-hourglass", title: "Skip timer") {
                    Image(systemName: skipped ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(skipped ? tint : Color(uiColor: .tertiaryLabel))
                        .contentTransition(.symbolEffect(.replace))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Skip timer"))
            .accessibilityValue(skipped ? Text("On") : Text("Off"))
            .accessibilityAddTraits(.isToggle)
        }
    }

    // MARK: Shared pieces

    private var notesCard: some View {
        TextField("Notes", text: ctx.notes, axis: .vertical)
            .accessibilityIdentifier("field.notes")
            .lineLimit(3...8)
            .padding(EditorLayout.inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Group(subviews: content()) { rows in
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { HomeCardDivider().padding(.leading, EditorLayout.inset + 40) }
                    row
                }
            }
        }
        .glassPanel()
    }

    private var liveStart: Binding<Date> {
        Binding {
            ctx.liveStart.wrappedValue ?? now
        } set: {
            ctx.liveStart.wrappedValue = abs(now.timeIntervalSince($0)) < 60 ? nil : $0
        }
    }

    private func timePill(for binding: Binding<Date>) -> TimeValue {
        let isDefault = ctx.unpickedStart.wrappedValue == binding.wrappedValue
        return TimeValue(
            date: Binding {
                binding.wrappedValue
            } set: { picked in
                if ctx.unpickedStart.wrappedValue == binding.wrappedValue {
                    ctx.unpickedStart.wrappedValue = nil
                }
                binding.wrappedValue = picked
            },
            isDefault: isDefault
        )
    }

    private func bigTime(_ time: TimerReading.SideTime) -> some View {
        StoreSideTimeText(time: time)
            .font(.system(size: 48, weight: .semibold, design: .rounded).monospacedDigit())
            .contentTransition(.numericText())
    }

    /// A timer that hasn't started: a quiet gray that still reads on the Kind's color.
    private var idleTimeColor: Color {
        colorScheme == .dark ? .white.opacity(0.45) : .primary.opacity(0.32)
    }

    private static let zero = TimerReading.SideTime(finished: 0, runningStart: nil)

    /// When a timer starts, the Started card fades out fast, then the Side cards fade in, so their rows never overlap.
    private static let leaves = AnyTransition.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.12)))
    private static let arrives = AnyTransition.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.25).delay(0.15)), removal: .opacity)

    private func hint(_ text: LocalizedStringKey, icon: String? = nil) -> some View {
        HStack(spacing: 6) {
            if let icon { EditorIcon(icon, size: 16) }
            Text(text)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }

    // MARK: Breastfeed

    @ViewBuilder
    private func breastfeedBody(_ breastfeed: Breastfeed) -> some View {
        let set: (SideTiming<Breast>) -> Void = { var copy = breastfeed; copy.timing = $0; ctx.payload.wrappedValue = .breastfeed(copy) }
        switch breastfeed.timing {
        case .timed(let timer):
            if isLive || !ctx.isNew { sideTimerCard(choices: [.left, .right]) }
            if ctx.isNew, isLive {
                card {
                    EditorRow(symbol: "ui-clock", title: "Started") { TimeValue(date: liveStart).accessibilityIdentifier("editor.start") }
                    skipTimerRow
                }
                .transition(Self.leaves)
            } else {
                sideCards(timer, choices: [Breast.left, .right]) { set(.timed($0)) }
                    .transition(Self.arrives)
            }
        case .moment(let at, let sides):
            card {
                EditorRow(symbol: "ui-arrow-left-right", title: "Sides") {
                    OrderedSides(choices: [Breast.left, .right], picked: sides) { set(.moment(at: at, sides: $0)) }
                }
                EditorRow(symbol: "ui-clock", title: "Time") {
                    timePill(for: Binding { at } set: { set(.moment(at: $0, sides: sides)) })
                        .accessibilityIdentifier("editor.time")
                }
                skipTimerRow
            }
        }
    }

    /// The ticking total over a big button per Side. Tapping a Side starts, switches to, pauses, or continues it.
    @ViewBuilder
    private func sideTimerCard(choices: [PumpingBreast]) -> some View {
        VStack(spacing: 14) {
            let animating = ctx.liveSides?.reading != nil
            GlyphMedallion(active: animating) {
                BreastfeedingGlyph(size: 34, animating: animating)
            }
            // One clock and one row of buttons for every state, so starting a timer morphs them in place.
            let live = ctx.liveSides
            let reading = live?.reading
            let ended = live == nil ? ctx.continueSides : nil
            if live != nil || ended != nil {
                let idle = live != nil && reading == nil
                let times: (PumpingBreast) -> TimerReading.SideTime? = { side in
                    if let reading { return reading.sideTime(for: side) }
                    if let ended { return TimerReading.SideTime(finished: ended.times[side] ?? 0, runningStart: nil) }
                    return nil
                }
                let total = reading?.total ?? ended.map { TimerReading.SideTime(finished: $0.times.values.reduce(0, +), runningStart: nil) } ?? Self.zero
                bigTime(total).foregroundStyle(idle ? AnyShapeStyle(idleTimeColor) : AnyShapeStyle(.primary))
                HStack(alignment: .top, spacing: 10) {
                    ForEach(choices, id: \.self) { side in
                        let time = times(side)
                        SideButton(
                            side: side, time: time, running: time?.isRunning ?? false,
                            continues: ended != nil, idle: idle, glass: glass,
                            lastSession: idle && ctx.lastStarted.map { PumpingBreast($0) } == side
                        ) {
                            if let ended { ended.tap(side) } else if reading != nil, let live { live.tap(side) } else { ctx.startAt(side, ctx.liveStart.wrappedValue) }
                        }
                    }
                }
                if reading != nil {
                    hint("Tap the other side to switch.", icon: "ui-arrow-left-right")
                        .transition(.opacity)
                } else if ended != nil {
                    hint("Tap a side to continue. The break won’t count.")
                }
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .glassHero()
    }

    // MARK: Pumping

    @ViewBuilder
    private func pumpingBody(_ pumping: PumpingSession) -> some View {
        let set: (SideTiming<PumpingBreast>) -> Void = { var copy = pumping; copy.timing = $0; ctx.payload.wrappedValue = .pumping(copy) }
        let side = ctx.runningSide ?? pumping.timing.breasts.last ?? .left
        switch pumping.timing {
        case .timed(let timer):
            if isLive || !ctx.isNew {
                pumpingTimerCard(side: side) { picked in
                    set(.timed(SideTimer(sides: [Side(breast: picked, start: timer.sides.first?.start ?? now)])))
                }
            }
            if ctx.isNew, isLive {
                card {
                    EditorRow(symbol: "ui-clock", title: "Started") { TimeValue(date: liveStart).accessibilityIdentifier("editor.start") }
                    skipTimerRow
                }
                .transition(Self.leaves)
            } else {
                sideCards(timer, choices: [PumpingBreast.left, .both, .right]) { set(.timed($0)) }
                    .transition(Self.arrives)
            }
            if !isLive { pumpingAmount(pumping) }
        case .moment(let at, let sides):
            card {
                EditorRow(symbol: "ui-arrow-left-right", title: "Sides") {
                    OrderedSides(choices: [PumpingBreast.left, .both, .right], picked: sides) { set(.moment(at: at, sides: $0)) }
                }
                EditorRow(symbol: "ui-clock", title: "Time") {
                    timePill(for: Binding { at } set: { set(.moment(at: $0, sides: sides)) })
                        .accessibilityIdentifier("editor.time")
                }
                skipTimerRow
            }
            pumpingAmount(pumping)
        }
    }

    private func pumpingTimerCard(side: PumpingBreast, pickSide: @escaping (PumpingBreast) -> Void) -> some View {
        VStack(spacing: 14) {
            let animating = ctx.liveSides?.reading != nil
            GlyphMedallion(active: animating) {
                PumpingGlyph(size: 34, animating: animating)
            }
            // One clock and one button for every state, so starting a timer morphs them in place.
            let live = ctx.liveSides
            let reading = live?.reading
            let ended = live == nil ? ctx.continueSides : nil
            if live != nil || ended != nil {
                let idle = live != nil && reading == nil
                let running = reading != nil
                let total = reading?.total ?? ended.map { TimerReading.SideTime(finished: $0.times.values.reduce(0, +), runningStart: nil) } ?? Self.zero
                bigTime(total).foregroundStyle(idle ? AnyShapeStyle(idleTimeColor) : AnyShapeStyle(.primary))
                if let live {
                    SideChips(selection: side) { picked in
                        guard picked != side else { return }
                        if reading != nil { live.tap(picked) } else { pickSide(picked) }
                    }
                    .transition(.opacity)
                }
                let title: LocalizedStringKey = ended != nil ? "Continue" : idle ? "Start" : "Pause"
                MainButton(
                    symbol: ended != nil ? "ui-rotate-cw" : running ? "ui-pause" : "ui-play",
                    title: title,
                    filled: running,
                    pulses: running,
                    glass: glass
                ) {
                    if let ended { ended.tap(side) } else if reading != nil, let live { live.tap(side) } else { ctx.startAt(side, ctx.liveStart.wrappedValue) }
                }
                .accessibilityLabel(ended != nil ? Text("Continue on \(Text(side.title))") : Text(title))
                if ended != nil {
                    hint("Continue starts a new Side. The break won’t count.")
                }
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .glassHero()
    }

    /// One amount per Side pumped. A session on a single Side, or one with no Sides yet, shows one amount.
    @ViewBuilder
    private func pumpingAmount(_ pumping: PumpingSession) -> some View {
        let unit = model.unitSystem.volume
        let used = Set(pumping.timing.breasts).union(pumping.amounts.keys)
        let sides = [PumpingBreast.left, .both, .right].filter(used.contains)
        let step = unit.fractionDigits > 0 ? 0.5 : 10.0
        let amount: (PumpingBreast) -> Binding<Double?> = { breast in
            Binding { pumping.amounts[breast]?.value(in: unit) } set: { value in
                var copy = pumping
                copy.amounts[breast] = value.map { Volume($0, unit) }
                ctx.payload.wrappedValue = .pumping(copy)
            }
        }
        if sides.count > 1 {
            VStack(spacing: 4) {
                ForEach(sides, id: \.self) { breast in
                    AmountCard(title: LocalizedStringKey(String(localized: breast.title)), value: amount(breast), unit: unit.symbol, step: step, fractionDigits: unit.fractionDigits, bare: true)
                }
            }
            .padding(.vertical, 8)
            .glassPanel()
        } else {
            AmountCard(title: "Amount", value: amount(sides.first ?? .both), unit: unit.symbol, step: step, fractionDigits: unit.fractionDigits)
                .accessibilityIdentifier("field.amount")
        }
    }

    // MARK: Bottle

    @ViewBuilder
    private func bottleBody(_ bottle: BottleFeed) -> some View {
        let unit = model.unitSystem.volume
        let update: (BottleFeed) -> Void = { ctx.payload.wrappedValue = .bottle($0) }
        AmountCard(
            title: "Amount",
            value: Binding { bottle.amount?.value(in: unit) } set: { var copy = bottle; copy.amount = $0.map { Volume($0, unit) }; update(copy) },
            unit: unit.symbol, step: unit.fractionDigits > 0 ? 0.5 : 10, fractionDigits: unit.fractionDigits
        )
        .accessibilityIdentifier("field.amount")
        card {
            VStack(alignment: .leading, spacing: 15) {
                EditorLabel(symbol: "ui-droplet", title: "Milk")
                Chips(options: BottleContents.allCases, selection: bottle.contents) { Text($0.title) } pick: {
                    var copy = bottle; copy.contents = $0; update(copy)
                }
            }
            .padding(EditorLayout.inset)
        }
        card {
            EditorRow(symbol: "ui-hourglass", title: "Start and end times") {
                Toggle("Start and end times", isOn: Binding { bottle.start != nil } set: { timed in
                    var copy = bottle
                    if timed {
                        let start = copy.at.addingTimeInterval(-15 * 60)
                        copy.end = copy.at
                        copy.start = start
                        copy.at = start
                        if ctx.isNew { ctx.unpickedStart.wrappedValue = start }
                    } else {
                        copy.start = nil
                        copy.end = nil
                    }
                    withAnimation { update(copy) }
                })
                .labelsHidden()
                .tint(Color?.none)
            }
            if let start = bottle.start {
                intervalRows(start: start, end: bottle.end ?? start) { times in
                    var copy = bottle; copy.start = times.start; copy.at = times.start; copy.end = times.end; update(copy)
                }
            } else {
                EditorRow(symbol: "ui-clock", title: "Time") {
                    timePill(for: Binding { bottle.at } set: { var copy = bottle; copy.at = $0; update(copy) })
                        .accessibilityIdentifier("editor.time")
                }
            }
        }
    }

    // MARK: Diaper

    @ViewBuilder
    private func diaperBody(_ diaper: DiaperChange) -> some View {
        let update: (DiaperChange) -> Void = { ctx.payload.wrappedValue = .diaper($0) }
        GlassEffectContainer {
        HStack(spacing: 8) {
            ForEach(DiaperContents.allCases, id: \.self) { contents in
                DiaperChip(state: .init(contents), title: String(localized: contents.title), isOn: diaper.contents == contents) {
                    var copy = diaper; copy.contents = contents; update(copy)
                }
            }
        }
        }
        card {
            EditorRow(symbol: "ui-clock", title: "Time") {
                timePill(for: Binding { diaper.at } set: { var copy = diaper; copy.at = $0; update(copy) })
                    .accessibilityIdentifier("editor.time")
            }
        }
    }

    // MARK: Sleep

    @ViewBuilder
    private func sleepBody(_ sleep: Sleep) -> some View {
        let update: (Sleep) -> Void = { ctx.payload.wrappedValue = .sleep($0) }
        if isLive {
            intervalTimerCard(start: sleep.start, startTitle: "Start sleep", stopSymbol: "ui-sun-horizon", stopTitle: "Wake up")
                .transition(Self.leaves)
        }
        card {
            if let end = sleep.end {
                intervalRows(start: sleep.start, end: end, startTitle: "Fell asleep", startIcon: "ui-moon", endTitle: "Woke up", endIcon: "ui-sun-horizon") { times in
                    var copy = sleep; copy.start = times.start; copy.end = times.end; update(copy)
                }
            } else {
                EditorRow(symbol: "ui-moon", title: "Fell asleep") {
                    timePill(for: Binding { sleep.start } set: { var copy = sleep; copy.start = min($0, now); update(copy) })
                        .accessibilityIdentifier("editor.start")
                }
            }
            EditorRow(symbol: "ui-tag", title: "Counts as") {
                Text(sleep.period(overnight: model.familyOvernight).title).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        card {
            VStack(alignment: .leading, spacing: 15) {
                EditorLabel(symbol: "ui-crib", title: "Where")
                Chips(options: SleepLocation.allCases, selection: sleep.location) { Text($0.title) } pick: { location in
                    var copy = sleep; copy.location = sleep.location == location ? nil : location; update(copy)
                }
            }
            .padding(EditorLayout.inset)
        }
    }

    /// The card for a timer with no Sides: Start, then the running time with a way to stop it.
    @ViewBuilder
    private func intervalTimerCard(start: Date, startTitle: LocalizedStringKey, stopSymbol: String, stopTitle: LocalizedStringKey) -> some View {
        VStack(spacing: 14) {
            // One glyph, clock, and button for both states, so starting the timer morphs them in place.
            let idle = ctx.isNew
            GlyphMedallion(active: !idle) {
                if payload.kind == .sleep {
                    SleepingGlyph(size: 34, animating: !idle)
                } else {
                    let style = ctx.category?.style ?? payload.kind.style
                    KindIcon(asset: style.iconAsset, symbol: style.symbol, size: 34)
                }
            }
            bigTime(idle ? Self.zero : TimerReading.SideTime(finished: 0, runningStart: start))
                .foregroundStyle(idle ? AnyShapeStyle(idleTimeColor) : AnyShapeStyle(.primary))
            MainButton(symbol: idle ? "ui-play" : stopSymbol, title: idle ? startTitle : stopTitle, filled: !idle, glass: glass) {
                if idle { ctx.startTimer() } else { ctx.endTimer() }
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .glassHero()
    }

    // MARK: Measurement

    @ViewBuilder
    private func measurementBody(_ measurement: BabyMeasurement) -> some View {
        let update: (BabyMeasurement) -> Void = { ctx.payload.wrappedValue = .measurement($0) }
        Chips(options: MeasurementKind.allCases, selection: measurement.kind, tall: true, onField: true) { kind in
            Label {
                Text(kind.shortTitle)
            } icon: {
                EditorIcon(Self.symbol(for: kind), size: 26)
            }
            .labelStyle(.verticalIcon)
        } pick: { kind in
            guard kind != measurement.kind else { return }
            var copy = measurement; copy.kind = kind; copy.value = 0; update(copy)
        }
        switch model.unitSystem.entryFormat(for: measurement.kind) {
        case .single(let unit):
            AmountCard(
                title: LocalizedStringKey(String(localized: measurement.kind.title)),
                value: Binding {
                    measurement.value > 0 ? unit.value(fromMetric: measurement.value) : nil
                } set: { var copy = measurement; copy.value = $0.map(unit.metric(from:)) ?? 0; update(copy) },
                unit: unit.symbol, step: unit.fractionDigits > 0 ? 0.1 : 1, fractionDigits: unit.fractionDigits
            )
            .accessibilityIdentifier("field.amount")
            .id(measurement.kind)
        case .poundsOunces:
            let weight = measurement.value > 0 ? PoundsOunces(kilograms: measurement.value) : nil
            VStack(spacing: 4) {
                AmountCard(
                    title: "Weight",
                    value: Binding { weight.map { Double($0.pounds) } } set: { pounds in
                        var copy = measurement
                        copy.value = PoundsOunces(pounds: Int(min(max(pounds ?? 0, 0), 100)), ounces: weight?.ounces ?? 0).kilograms
                        update(copy)
                    },
                    unit: DisplayUnit.pounds.symbol, step: 1, fractionDigits: 0, bare: true
                )
                .accessibilityIdentifier("field.pounds")
                AmountCard(
                    title: nil,
                    value: Binding { weight.map(\.ounces) } set: { ounces in
                        var copy = measurement
                        copy.value = PoundsOunces(pounds: weight?.pounds ?? 0, ounces: max(ounces ?? 0, 0)).kilograms
                        update(copy)
                    },
                    unit: String(localized: "oz", comment: "Unit symbol for ounces"), step: 0.5,
                    fractionDigits: PoundsOunces.ounceFractionDigits, bare: true
                )
                .accessibilityIdentifier("field.ounces")
            }
            .padding(.vertical, 8)
            .glassPanel()
        }
        card {
            EditorRow(symbol: "ui-clock", title: "Time") {
                timePill(for: Binding { measurement.at } set: { var copy = measurement; copy.at = $0; update(copy) })
                    .accessibilityIdentifier("editor.time")
            }
        }
    }

    private static func symbol(for kind: MeasurementKind) -> String {
        switch kind {
        case .weight: "ui-weight"
        case .height: "ui-ruler"
        case .headCircumference: "ui-tape-measure"
        }
    }

    // MARK: Custom

    @ViewBuilder
    private func customBody(_ custom: CustomEntry) -> some View {
        let update: (CustomEntry) -> Void = { ctx.payload.wrappedValue = .custom($0) }
        if ctx.category?.mode == .timed, isLive {
            intervalTimerCard(start: custom.timing.start, startTitle: "Start", stopSymbol: "ui-stop", stopTitle: "Stop")
                .transition(Self.leaves)
        }
        if let category = ctx.category, category.tracksNumber {
            AmountCard(
                title: "Number",
                value: Binding { custom.value } set: { var copy = custom; copy.value = $0; update(copy) },
                unit: category.unit ?? "", step: 1, fractionDigits: CustomCategory.fractionDigits
            )
            .accessibilityIdentifier("field.amount")
        }
        card {
            switch custom.timing {
            case .moment(let at):
                EditorRow(symbol: "ui-clock", title: "Time") {
                    timePill(for: Binding { at } set: { var copy = custom; copy.timing = .moment(at: $0); update(copy) })
                        .accessibilityIdentifier("editor.time")
                }
            case .timed(let start, let end):
                if !ctx.isNew {
                    EditorRow(symbol: "ui-rotate-cw", title: "Still going") {
                        Toggle("Still going", isOn: Binding { end == nil } set: { going in
                            var copy = custom; copy.timing = .timed(start: start, end: going ? nil : max(start, now)); update(copy)
                        })
                        .labelsHidden()
                        .tint(Color?.none)
                    }
                }
                if let end {
                    intervalRows(start: start, end: end) { times in
                        var copy = custom; copy.timing = .timed(start: times.start, end: times.end); update(copy)
                    }
                } else {
                    EditorRow(symbol: "ui-play", title: "Started") {
                        timePill(for: Binding { start } set: { var copy = custom; copy.timing = .timed(start: min($0, now), end: nil); update(copy) })
                            .accessibilityIdentifier("editor.start")
                    }
                }
            }
            skipTimerRow
        }
    }

    // MARK: Dose

    @ViewBuilder
    private func doseBody(_ dose: Dose) -> some View {
        let update: (Dose) -> Void = { ctx.payload.wrappedValue = .dose($0) }
        let medication = model.medication(dose.medicationID)
        AmountCard(
            title: "Amount",
            value: Binding { dose.amount } set: { var copy = dose; copy.amount = $0; update(copy) },
            unit: medication.map { dose.amount.map($0.unit.name(for:)) ?? $0.unit.label } ?? "",
            step: 0.5, fractionDigits: 2
        )
        .accessibilityIdentifier("field.amount")
        .id(dose.medicationID)
        card {
            EditorRow(symbol: medication?.unit.iconAsset ?? "glyph-medicine", title: "Medication") {
                if let medication, medication.isArchived {
                    Text(medication.name).fontWeight(.semibold).foregroundStyle(.secondary)
                } else {
                Menu {
                    ForEach(model.medications.filter { !$0.isArchived }) { choice in
                        Button(choice.name) {
                            var copy = dose
                            copy.medicationID = choice.id
                            if ctx.isNew {
                                copy.amount = model.read(nil) { try model.store.defaultDose(of: choice.id, for: ctx.babyID) }
                            }
                            update(copy)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(medication?.name ?? "")
                        EditorIcon("ui-chevron-up-down", size: 14)
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(tint)
                }
                }
            }
            if ctx.isNew, let last = model.read(nil, { try model.store.lastDose(of: dose.medicationID, for: ctx.babyID) }) {
                EditorRow(symbol: "ui-history", title: "Last given") {
                    LastGivenText(dose: last).foregroundStyle(.secondary)
                }
            }
            EditorRow(symbol: "ui-clock", title: "Time") {
                timePill(for: Binding { dose.at } set: { var copy = dose; copy.at = $0; update(copy) })
                    .accessibilityIdentifier("editor.time")
            }
        }
        if let medication, !medication.isArchived {
            defaultDoseBanner(medication: medication, babyID: ctx.babyID, typed: dose.amount)
        }
    }

    /// Nudges toward a Default dose for this Baby, or offers to save the typed amount as one.
    @ViewBuilder
    private func defaultDoseBanner(medication: Medication, babyID: BabyID, typed: Double?) -> some View {
        let defaultDose = model.read(nil) { try model.store.defaultDose(of: medication.id, for: babyID) }
        let babyName = model.read(nil) { try model.store.baby(babyID) }?.name ?? ""
        switch DefaultDoseBanner(typed: typed, defaultDose: defaultDose, unit: medication.unit, babyName: babyName) {
        case .setDefault(let babyName):
            HStack(alignment: .top, spacing: 12) {
                EditorIcon("ui-info", size: 20).foregroundStyle(tint).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Set a Default dose for \(babyName)").fontWeight(.semibold)
                    Text("Type an amount to save it. A long-press on \(medication.name) then logs it straight away.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(EditorLayout.inset)
            .glassPanel()
        case .saveAsDefault(let amount, let unit, let babyName):
            Button {
                model.attempt { try model.store.setDefaultDose(amount, of: medication.id, for: babyID) }
            } label: {
                HStack(spacing: 12) {
                    EditorIcon("ui-check-circle", size: 20).frame(width: 28)
                    Text("Save \(unit.formatted(amount)) as \(babyName)’s Default dose").fontWeight(.semibold)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(tint)
                .padding(EditorLayout.inset)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(tint.opacity(0.12)).interactive(), in: .rect(cornerRadius: EditorLayout.radius))
        case nil:
            EmptyView()
        }
    }

    // MARK: Note

    @ViewBuilder
    private func noteBody(_ note: Note) -> some View {
        TextField("Write a note", text: ctx.notes, axis: .vertical)
            .accessibilityIdentifier("field.note")
            .lineLimit(6...16)
            .focused($noteFocused)
            .padding(EditorLayout.inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
            .onAppear { if ctx.isNew { noteFocused = true } }
        card {
            EditorRow(symbol: "ui-clock", title: "Time") {
                timePill(for: Binding { note.at } set: { ctx.payload.wrappedValue = .note(Note(at: $0)) })
                    .accessibilityIdentifier("editor.time")
            }
        }
    }

    // MARK: Sides

    /// Each Side in its own card with its start and length, editable. An ended session can add Sides,
    /// and swiping a Side's card away removes it.
    @ViewBuilder
    private func sideCards<Choice: ArrowSide>(_ timer: SideTimer<Choice>, choices: [Choice], set: @escaping (SideTimer<Choice>) -> Void) -> some View {
        let ended = timer.endedAt != nil
        let update: (Int, Side<Choice>) -> Void = { index, side in
            var copy = timer
            copy.sides[index] = side
            if index == copy.sides.count - 1, ended, let end = side.end { copy.endedAt = end }
            set(copy)
        }
        if !isLive {
            card {
                EditorRow(symbol: "ui-hourglass", title: "Total") {
                    Text(Self.length(timer.elapsed(at: now))).fontWeight(.semibold)
                }
            }
        }
        ForEach(Array(timer.sides.enumerated()), id: \.offset) { index, side in
            card {
                EditorRow(symbol: side.breast.arrowIcon, title: "Side \(index + 1)") {
                    Menu {
                        ForEach(choices, id: \.self) { choice in
                            Button(String(localized: choice.title)) { var copy = side; copy.breast = choice; update(index, copy) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(side.breast.title)
                            EditorIcon("ui-chevron-up-down", size: 14)
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(tint)
                    }
                    .accessibilityLabel(Text("Side \(index + 1)"))
                    .accessibilityValue(Text(side.breast.title))
                }
                EditorRow(symbol: "ui-clock", title: "Started") {
                    timePill(for: Binding { side.start } set: { picked in
                        var copy = side
                        if let end = side.end {
                            let next = DateInterval(start: side.start, end: max(side.start, end)).starting(at: picked, endingBy: now)
                            copy.start = next.start
                            copy.end = next.end
                        } else {
                            copy.start = min(picked, now)
                        }
                        update(index, copy)
                    })
                    .accessibilityIdentifier("editor.start")
                }
                if let end = side.end {
                    let times = DateInterval(start: side.start, end: max(side.start, end))
                    EditorRow(symbol: "ui-hourglass", title: "Length") {
                        LengthValue(seconds: Binding { times.duration } set: {
                            let next = times.lasting($0, endingBy: now)
                            var copy = side; copy.start = next.start; copy.end = next.end; update(index, copy)
                        })
                        .accessibilityIdentifier("editor.length")
                    }
                } else {
                    EditorRow(symbol: "ui-hourglass", title: "Length") {
                        Text("Running").fontWeight(.semibold).foregroundStyle(tint)
                    }
                }
            }
            .swipeToDelete(enabled: ended && timer.sides.count > 1, label: Text("Remove Side \(index + 1)")) {
                var copy = timer
                copy.sides.remove(at: index)
                if let end = copy.sides.last?.end { copy.endedAt = end }
                set(copy)
            }
        }
        if ended, let last = timer.sides.last, let start = last.end {
            Button {
                // No room before now: move the earlier Sides back so the new one gets 10 minutes.
                let shift = max(0, start.addingTimeInterval(10 * 60).timeIntervalSince(now))
                var copy = timer
                for index in copy.sides.indices {
                    copy.sides[index].start -= shift
                    copy.sides[index].end = copy.sides[index].end.map { $0 - shift }
                }
                let newStart = start - shift
                let end = min(newStart.addingTimeInterval(10 * 60), now)
                copy.sides.append(Side(breast: choices.first { $0 != last.breast } ?? last.breast, start: newStart, end: end))
                copy.endedAt = end
                withAnimation { set(copy) }
            } label: {
                EditorLabel(symbol: "ui-plus", title: "Add Side")
                    .foregroundStyle(tint)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    // MARK: Formatting

    static func length(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
    }
}
