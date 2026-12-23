import BabylogCore
import SwiftUI

enum OutfitEffect: CaseIterable, Sendable {
    case pondRipple, bottomsUp, bubbleTrail
    case sunshower, passingBreeze, shootingStar
    case onTheVine, ripen, ladybug
    case inTheBreeze, bloom, butterfly

    var duration: TimeInterval {
        switch self {
        case .pondRipple, .sunshower, .shootingStar: 2.4
        case .bottomsUp, .onTheVine: 2.6
        case .bubbleTrail, .ripen: 2.9
        case .passingBreeze, .inTheBreeze: 3.1
        case .bloom: 3.4
        case .ladybug: 3.9
        case .butterfly: 4.3
        }
    }

    func groupSize(for placement: OutfitPlacement) -> ClosedRange<Int> {
        if solo { return 1...1 }
        return placement == .fullPrint ? 2...3 : 2...2
    }

    var solo: Bool {
        switch self {
        case .ladybug, .butterfly, .shootingStar: true
        default: false
        }
    }
}

struct OutfitShuffle {
    let outfit: Outfit
    private var remaining: [OutfitEffect] = []
    private var previous: OutfitEffect?

    init(_ outfit: Outfit) {
        self.outfit = outfit
    }

    mutating func next(allowStar: Bool) -> OutfitEffect {
        if !allowStar { remaining.removeAll { $0 == .shootingStar } }
        if remaining.isEmpty {
            switch outfit {
            case .duck: remaining = [.pondRipple, .bottomsUp, .bubbleTrail]
            case .cloud: remaining = allowStar ? [.sunshower, .passingBreeze, .shootingStar] : [.sunshower, .passingBreeze]
            case .berry: remaining = [.onTheVine, .ripen, .ladybug]
            case .tulip: remaining = [.inTheBreeze, .bloom, .butterfly]
            }
            remaining.shuffle()
            if remaining.last == previous { remaining.swapAt(0, remaining.count - 1) }
        }
        let effect = remaining.removeLast()
        previous = effect
        return effect
    }
}

struct OutfitMotion {
    let outfit: Outfit
    let effect: OutfitEffect
    let start: Date
    let choices: [Int]
    let stagger: TimeInterval
    var isOpening = false

    var duration: TimeInterval { effect.duration + stagger * Double(choices.count - 1) }

    func progress(at date: Date, index: Int) -> Double {
        let elapsed = date.timeIntervalSince(start) - Double(index) * stagger
        return min(1, max(0, elapsed / effect.duration))
    }

    static func allowsStar(systemDark: Bool, appDark: Bool, at date: Date, overnight: OvernightWindow, calendar: Calendar) -> Bool {
        systemDark && appDark && overnight.contains(date, in: calendar)
            && overnight.contains(date.addingTimeInterval(OutfitEffect.shootingStar.duration), in: calendar)
    }
}

enum OutfitCadence: Equatable {
    case opening
    case waiting(earliest: Date, due: Date)

    static let idle: ClosedRange<TimeInterval> = 10...16

    mutating func update(phase: ScenePhase, eligible: Bool, at now: Date) {
        if phase == .background {
            self = .opening
        } else if phase == .active && !eligible {
            self = .waiting(earliest: now, due: now + .random(in: Self.idle))
        }
    }

    mutating func played(until end: Date, idleWait: TimeInterval) {
        self = .waiting(earliest: end + 6, due: end + idleWait)
    }

    mutating func touch(at now: Date) {
        guard case .waiting(let earliest, let due) = self else { return }
        let followUp = max(earliest, now + 2)
        if due <= now || followUp < due {
            self = .waiting(earliest: earliest, due: followUp)
        }
    }

    func delay(at now: Date) -> TimeInterval {
        switch self {
        case .opening: 0.8
        case .waiting(_, let due): due > now ? due.timeIntervalSince(now) : .random(in: Self.idle)
        }
    }
}

extension EnvironmentValues {
    @Entry var outfitStage: OutfitStage?
}

@MainActor
@Observable
final class OutfitStage {
    struct Playback {
        let motion: OutfitMotion
        let targets: [OutfitPrintLayout.Motif]
        let screens: [UUID]
    }

    private struct Screen {
        let id: UUID
        var layout: OutfitPrintLayout
    }

    @ObservationIgnored private var screens: [Screen] = []
    @ObservationIgnored private var printLayout: OutfitPrintLayout?
    @ObservationIgnored private var bodies: [CGRect] = []
    private(set) var playback: Playback?
    private(set) var waitingForSpace = true

    private var visible: [Screen] {
        guard let front = screens.last else { return [] }
        return front.layout.sharedCanvas ? screens.filter { $0.layout.sharedCanvas } : [front]
    }

    func show(_ id: UUID, layout: OutfitPrintLayout) {
        screens.removeAll { $0.id == id }
        screens.append(Screen(id: id, layout: layout))
        refresh()
    }

    func update(_ id: UUID, layout: OutfitPrintLayout) {
        guard let index = screens.firstIndex(where: { $0.id == id }) else { return }
        screens[index].layout = layout
        refresh()
    }

    func hide(_ id: UUID) {
        screens.removeAll { $0.id == id }
        refresh()
    }

    private func refresh() {
        let front = visible
        var layout = front.last?.layout
        layout?.covered = []
        if layout != printLayout {
            printLayout = layout
            bodies = layout?.motifs.map(\.body) ?? []
            playback = nil
        }
        func exposed(_ body: CGRect) -> Bool {
            front.allSatisfy { $0.layout.isExposed(body) }
        }
        let blocked = !bodies.contains(where: exposed)
        if blocked != waitingForSpace { waitingForSpace = blocked }
        if let playback, playback.screens != front.map(\.id) || !playback.targets.allSatisfy({ exposed($0.body) }) {
            self.playback = nil
        }
    }

    var hasSpaceForSolo: Bool {
        guard let layout = printLayout else { return false }
        let front = visible
        return bodies.contains { body in
            layout.allowsSolo(at: body) && front.allSatisfy { $0.layout.isExposed(body) }
        }
    }

    func play(_ motion: OutfitMotion) -> Bool {
        guard var layout = printLayout else { return false }
        let front = visible
        layout.covered = front.flatMap { $0.layout.covered }
        let targets = layout.targets(for: motion)
        guard !targets.isEmpty else { return false }
        playback = Playback(motion: motion, targets: targets, screens: front.map(\.id))
        return true
    }

    func stop() {
        playback = nil
    }
}

struct OutfitMotionClock: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.calendar) private var calendar
    @State private var cadence = OutfitCadence.opening
    @State private var stage = OutfitStage()
    @State private var shuffle: OutfitShuffle?
    @State private var systemDark = false
    let surface: OutfitLook.Surface
    let enabled: Bool

    private struct Schedule: Equatable {
        let outfit: Outfit
        let placement: OutfitPlacement
        let dark: Bool
        let cadence: OutfitCadence
    }

    private var animatedPrint: Schedule? {
        guard enabled, !reduceMotion,
              case .outfit(let outfit, let placement, _, _) = surface, placement != .gradientColor else { return nil }
        return Schedule(outfit: outfit, placement: placement, dark: systemDark && scheme == .dark, cadence: cadence)
    }

    func body(content: Content) -> some View {
        let current = phase == .active && !stage.waitingForSpace ? animatedPrint : nil
        content
            .background {
                if current?.outfit == .cloud {
                    SystemAppearance(isDark: $systemDark).frame(width: 0, height: 0)
                }
            }
            .gesture(PaneTouchObserver {
                if current != nil { cadence.touch(at: model.store.now) }
            })
            .environment(\.outfitStage, stage)
            .onChange(of: phase, initial: true) { _, phase in
                cadence.update(phase: phase, eligible: animatedPrint != nil, at: model.store.now)
            }
            .task(id: current) {
                guard let current else {
                    stage.stop()
                    return
                }
                do {
                    if let motion = stage.playback?.motion, motion.outfit == current.outfit, motion.effect != .shootingStar || current.dark {
                        let end = motion.start + motion.duration
                        try await Task.sleep(for: .seconds(max(0, end.timeIntervalSince(model.store.now))))
                    }
                    stage.stop()
                    try await Task.sleep(for: .seconds(current.cadence.delay(at: model.store.now)))
                } catch { return }
                let now = model.store.now
                let allowStar = current.outfit == .cloud && OutfitMotion.allowsStar(
                    systemDark: systemDark, appDark: scheme == .dark, at: now,
                    overnight: model.familyOvernight, calendar: calendar
                )
                var deck = if let shuffle, shuffle.outfit == current.outfit { shuffle } else { OutfitShuffle(current.outfit) }
                var effect = deck.next(allowStar: allowStar)
                if effect.solo && !stage.hasSpaceForSolo {
                    effect = deck.next(allowStar: allowStar)
                }
                let count = current.cadence == .opening ? 1 : Int.random(in: effect.groupSize(for: current.placement))
                let event = OutfitMotion(
                    outfit: current.outfit, effect: effect, start: now,
                    choices: (0..<count).map { _ in Int.random(in: 0...Int.max) },
                    stagger: .random(in: 0.17...0.35), isOpening: current.cadence == .opening
                )
                guard stage.play(event) else { return }
                shuffle = deck
                cadence.played(until: now + event.duration, idleWait: .random(in: OutfitCadence.idle))
            }
    }
}

// The app can override its window's appearance. The scene still reports the system setting.
private struct SystemAppearance: UIViewRepresentable {
    @Binding var isDark: Bool

    func makeUIView(context: Context) -> Probe {
        Probe { isDark = $0 }
    }

    func updateUIView(_ uiView: Probe, context: Context) {}

    final class Probe: UIView {
        private let report: (Bool) -> Void
        private var registration: UITraitChangeRegistration?

        init(report: @escaping (Bool) -> Void) {
            self.report = report
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func willMove(toWindow newWindow: UIWindow?) {
            if let registration { window?.windowScene?.unregisterForTraitChanges(registration) }
            super.willMove(toWindow: newWindow)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            registration = scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (scene: UIWindowScene, _) in
                self?.report(scene.traitCollection.userInterfaceStyle == .dark)
            }
            Task { @MainActor [weak self] in self?.report(scene.traitCollection.userInterfaceStyle == .dark) }
        }
    }
}
