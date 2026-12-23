import BabylogCore
import SwiftUI
import XCTest
@testable import babylog

/// Renders the marketing site's iPhone and iPad screens in every Outfit and mode.
/// `site/scripts/screenshots.sh` copies this into `App/SnapshotTests` for one run, so it never joins the snapshot suite.
@MainActor
final class SiteScreenshots: XCTestCase {
    private static let phone = CGSize(width: 402, height: 874)
    private static let pad = CGSize(width: 1194, height: 834)
    private static let looks: [(name: String, outfit: Outfit?)] =
        [("standard", nil)] + Outfit.allCases.map { ($0.rawValue, $0) }

    func testHome() throws {
        let fixture = try Fixture()
        try shoot("iphone-home", fixture) { shell(fixture.baby, showing: .home) }
    }

    func testChapters() throws {
        let fixture = try Fixture()
        fixture.model.homeChapterAnchor = .sleep
        try shoot("iphone-chapters", fixture) { shell(fixture.baby, showing: .home) }
    }

    func testGrowth() throws {
        let fixture = try Fixture()
        try shoot("iphone-growth", fixture) { shell(fixture.baby, showing: .growth) }
    }

    func testBreastfeed() throws {
        let fixture = try Fixture()
        let entry = try fixture.latest(.breastfeed) { $0.payload.endedAt != $0.payload.startedAt }
        try shoot("iphone-breastfeed", fixture) { EntryEditorScreen(editing: entry) }
    }

    func testDose() throws {
        let fixture = try Fixture()
        let entry = try fixture.latest(.dose)
        try shoot("iphone-dose", fixture) { EntryEditorScreen(editing: entry) }
    }

    /// Sample data can't sign in to iCloud, so the Family is large enough to push the iCloud row off the screen.
    func testFamily() throws {
        let fixture = try Fixture()
        let family = fixture.baby.familyID
        let birth = Fixture.calendar.date(byAdding: .year, value: -2, to: Fixture.now)!
        _ = try fixture.store.addBaby(to: family, name: "Wren", birthDate: birth, sex: .female)
        for name in ["Grandma", "Grandpa", "Maya"] {
            try fixture.store.saveMember(Member(id: MemberID(rawValue: name), familyID: family, displayName: name, role: .caregiver))
        }
        try shoot("iphone-family", fixture) { NavigationStack { FamilySettingsScreen() } }
    }

    func testGoals() throws {
        let fixture = try Fixture()
        let baby = try newborn(in: fixture)
        try logMorning(in: fixture)
        let bottle = bottlePlan(for: baby)
        let diapers = GoalPresets.newbornDiaperChart(familyID: baby.familyID, babyID: baby.id, now: Fixture.now.addingTimeInterval(-150))
        _ = try fixture.store.addGoals([bottle] + diapers + [pumpingRange(for: baby)])
        try shoot("iphone-goals", fixture) { shell(baby, showing: .data) }
        try shoot("iphone-goal-plan", fixture) {
            NavigationStack { GoalDetailScreen(destination: .single(bottle.id), baby: baby) }
        }
        try shoot("iphone-goal-diaper", fixture) {
            NavigationStack {
                GoalDetailScreen(destination: .newbornDiaperPair(wetID: diapers[0].id, dirtyID: diapers[1].id), baby: baby)
            }
        }
    }

    func testPad() throws {
        let fixture = try Fixture()
        let baby = fixture.baby
        let diapers = Goal(
            familyID: baby.familyID, babyID: baby.id, subject: .diaper(.any), metric: .totalCount,
            schedule: .steady(window: .calendarDay, revisions: [GoalTargetRevision(effectiveDay: CalendarDay(Fixture.now, in: Fixture.calendar), comparison: .atLeast(8))]),
            createdAt: Fixture.now.addingTimeInterval(-60)
        )
        _ = try fixture.store.addGoals([
            diapers,
            GoalPresets.dailyMilkAverage(familyID: baby.familyID, babyID: baby.id, now: Fixture.now, calendar: Fixture.calendar),
        ])
        for (screen, tab) in [("home", AppSection.home), ("data", .data), ("growth", .growth)] {
            try shoot("ipad-\(screen)", fixture, size: Self.pad, scale: 2) { shell(baby, showing: tab) }
        }
    }

    private func shell(_ baby: Baby, showing tab: AppSection) -> some View {
        MainTabView(baby: baby, initialNavigation: NavigationState(selectedTab: tab, splitDetail: tab == .growth ? .growth : .data))
    }

    private func newborn(in fixture: Fixture) throws -> Baby {
        let birth = Fixture.calendar.date(byAdding: .day, value: -4, to: Fixture.calendar.startOfDay(for: Fixture.now))!
        return try fixture.store.updateBaby(fixture.baby.id) { $0.birthDate = birth }
    }

    private func logMorning(in fixture: Fixture) throws {
        for offset in [-7200.0, -900.0] {
            let feed = BottleFeed(at: Fixture.now.addingTimeInterval(offset), amount: Volume(2, .fluidOunces), contents: .breastMilk)
            try fixture.store.log(.bottle(feed), for: fixture.baby.id)
        }
        let pump = PumpingSession(.moment(at: Fixture.now.addingTimeInterval(-3600), sides: [.both]), amounts: [.both: Volume(6, .fluidOunces)])
        try fixture.store.log(.pumping(pump), for: fixture.baby.id)
        try fixture.store.logDiaperChange(for: fixture.baby.id, contents: .both, at: Fixture.now.addingTimeInterval(-1800))
    }

    private func bottlePlan(for baby: Baby) -> Goal {
        let start = CalendarDay(Fixture.now, in: Fixture.calendar).adding(days: -1, in: Fixture.calendar)
        return Goal(
            familyID: baby.familyID, babyID: baby.id, name: "Bottle ramp-down", subject: .bottle(.any), metric: .totalVolume,
            schedule: .custom(start: start, targets: [11, 10, 9, 8, 8].map { .atMost(Volume($0, .fluidOunces).milliliters) }),
            createdAt: Fixture.now.addingTimeInterval(-180)
        )
    }

    private func pumpingRange(for baby: Baby) -> Goal {
        let target = GoalTargetRevision(effectiveDay: CalendarDay(Fixture.now, in: Fixture.calendar), comparison: .range(
            min: Volume(4, .fluidOunces).milliliters, max: Volume(8, .fluidOunces).milliliters
        ))
        return Goal(
            familyID: baby.familyID, babyID: baby.id, name: "Pumping range", subject: .pumping, metric: .totalVolume,
            schedule: .steady(window: .calendarDay, revisions: [target]), createdAt: Fixture.now.addingTimeInterval(-120)
        )
    }

    private func shoot(_ name: String, _ fixture: Fixture, size: CGSize = phone, scale: CGFloat = 3, _ view: () -> some View) throws {
        let folder = URL(filePath: try XCTUnwrap(ProcessInfo.processInfo.environment["SITE_SHOTS"]))
        for look in Self.looks {
            for (mode, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
                let surface: OutfitLook = look.outfit.map {
                    OutfitLook(surface: .outfit($0, placement: .gradientPrint, material: .system, tint: .matchOutfit))
                } ?? OutfitLook(surface: .standard)
                let image = render(fixture.host(view().environment(\.outfitLook, surface)), style: style, size: size, scale: scale)
                try XCTUnwrap(image.pngData()).write(to: folder.appending(path: "\(name)-\(look.name).\(mode).png"))
            }
        }
    }

    private func render(_ view: some View, style: UIUserInterfaceStyle, size: CGSize, scale: CGFloat) -> UIImage {
        UIView.setAnimationsEnabled(false)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = style
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        for _ in 0..<8 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            window.layoutIfNeeded()
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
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
}
