import BabylogCore
import SnapshotTesting
import SwiftUI
import XCTest
@testable import babylog

@MainActor
struct Fixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()
    static let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 17, hour: 7, minute: 5))!
    static let you = MemberID(rawValue: "sample-member-alex")

    let model: AppModel
    let sync: CloudSync
    let baby: Baby

    init(_ seed: SampleSeed = .week, logListStyle: LogListStyle = .comfortable) throws {
        let defaults = UserDefaults(suiteName: "snapshots")!
        defaults.removePersistentDomain(forName: "snapshots")
        let store = BabyLog(container: try BabyLog.inMemoryContainer(), clock: FakeClock(now: Self.now), currentMemberID: Self.you)
        let family = try store.replaceAll(with: .sample(seed, now: Self.now, calendar: Self.calendar, member: Self.you))
        model = try AppModel(store: store, defaults: defaults, backend: StubIntelligenceBackend(mode: .ineligible))
        model.select(family)
        baby = try XCTUnwrap(try store.babies(in: family).first)
        model.select(baby.id)
        model.logListStyle = logListStyle
        sync = CloudSync(model: model, defaults: defaults)
        sync.stopForSampleData()
        try model.insights.load(for: baby, unitSystem: model.unitSystem, calendar: Self.calendar)
    }

    var store: BabyLog { model.store }

    func latest(_ kind: EntryKind, where matches: (Entry) -> Bool = { _ in true }) throws -> Entry {
        let entries = try store.entries(for: baby.id, from: Self.now.addingTimeInterval(-8 * 86400), to: Self.now)
        return try XCTUnwrap(entries.filter { $0.kind == kind && matches($0) }.max { ($0.startedAt, $0.id.rawValue) < ($1.startedAt, $1.id.rawValue) })
    }

    func host(_ view: some View) -> some View {
        view
            .presentsEntryEditor()
            .environment(WindowState())
            .environment(sync)
            .environment(model)
            .environment(\.iconStyle, model.iconStyle)
            .environment(\.locale, Locale(identifier: "en_US"))
            .environment(\.timeZone, Self.calendar.timeZone)
            .environment(\.calendar, Self.calendar)
    }
}

enum Height {
    case screen
    case tall(CGFloat)
}

private let variants: [(name: String, style: UIUserInterfaceStyle, size: UIContentSizeCategory)] = [
    ("light-default", .light, .large),
    ("dark-xxxl", .dark, .extraExtraExtraLarge),
]

@MainActor
func assertScreen(
    _ fixture: Fixture,
    height: Height = .screen,
    windowSize: CGSize? = nil,
    sideRailInset: CGFloat = 0,
    file: StaticString = #filePath,
    testName: String = #function,
    line: UInt = #line,
    _ view: () -> some View
) {
    for variant in variants {
        let image = render(
            fixture.host(view()),
            style: variant.style,
            size: variant.size,
            height: height,
            windowSize: windowSize,
            sideRailInset: sideRailInset
        )
        assertSnapshot(
            of: image,
            as: .image(precision: 0.998, perceptualPrecision: 0.98),
            named: variant.name,
            file: file,
            testName: testName,
            line: line
        )
    }
}

// A vertical TextField can change its line breaks on its second UIKit update.
// Trigger that update before capture even when the simulator already has the requested traits.
@MainActor
@Observable
private final class RenderPass {
    var settled = false
}

private struct SettledHost<Content: View>: View {
    let pass: RenderPass
    let content: Content

    var body: some View {
        content.autocorrectionDisabled(!pass.settled)
    }
}

@MainActor
private func render(
    _ view: some View,
    style: UIUserInterfaceStyle,
    size: UIContentSizeCategory,
    height: Height,
    windowSize: CGSize?,
    sideRailInset: CGFloat
) -> UIImage {
    UIView.setAnimationsEnabled(false)
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
    let screen = scene.screen.bounds.size
    let window = UIWindow(windowScene: scene)
    switch (windowSize, height) {
    case (let windowSize?, _): window.frame = CGRect(origin: .zero, size: windowSize)
    case (nil, .screen): window.frame = CGRect(origin: .zero, size: screen)
    case (nil, .tall(let points)): window.frame = CGRect(x: 0, y: 0, width: screen.width, height: points)
    }
    window.overrideUserInterfaceStyle = style
    let pass = RenderPass()
    let host = UIHostingController(rootView: SettledHost(pass: pass, content: view))
    host.traitOverrides.preferredContentSizeCategory = size
    host.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: sideRailInset)
    window.rootViewController = host
    window.isHidden = false
    for tick in 0..<6 {
        if tick == 1 { pass.settled = true }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        window.layoutIfNeeded()
    }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    format.preferredRange = .standard
    let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
    }
    window.endEditing(true)
    window.rootViewController = nil
    window.isHidden = true
    return image
}
