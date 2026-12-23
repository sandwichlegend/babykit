import BabylogCore
import Foundation
import SwiftUI
import Testing
@testable import babylog

@Suite("Outfit motion")
struct OutfitMotionTests {
    @Test("Outfit motion defaults on for existing closets and keeps the device preference")
    func closet() throws {
        var closet = try #require(OutfitCloset(rawValue: #"{"preferences":{},"worn":{}}"#))
        #expect(closet.preferences.animateOutfits)
        closet.preferences.animateOutfits = false
        #expect(OutfitCloset(rawValue: closet.rawValue)?.preferences.animateOutfits == false)
    }

    @Test("Shooting stars require both dark appearances and the whole flight within the family’s local Overnight hours")
    func shootingStar() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let overnight = OvernightWindow(start: ClockTime(hour: 21), end: ClockTime(hour: 5))
        func eligible(_ hour: Int, _ minute: Int = 0, _ second: Int = 0, system: Bool = true, app: Bool = true) throws -> Bool {
            let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: hour, minute: minute, second: second)))
            return OutfitMotion.allowsStar(systemDark: system, appDark: app, at: date, overnight: overnight, calendar: calendar)
        }
        #expect(try eligible(21))
        #expect(try eligible(1))
        #expect(try !eligible(20, 59))
        #expect(try !eligible(4, 59, 59))
        #expect(try !eligible(5))
        #expect(try !eligible(12))
        #expect(try !eligible(23, system: false))
        #expect(try !eligible(23, app: false))
    }

    @Test("Daytime excludes a star even when the previous shuffle started at night")
    func daylight() {
        var shuffle = OutfitShuffle(.cloud)
        _ = shuffle.next(allowStar: true)
        let daytime = (0..<12).map { _ in shuffle.next(allowStar: false) }
        #expect(Set(daytime) == [.sunshower, .passingBreeze])
        #expect(zip(daytime, daytime.dropFirst()).allSatisfy { $0 != $1 })
    }

    @Test("Each outfit plays all three effects before repeating", arguments: Outfit.allCases)
    func rotation(outfit: Outfit) {
        var shuffle = OutfitShuffle(outfit)
        let effects = (0..<9).map { _ in shuffle.next(allowStar: true) }
        for start in [0, 3, 6] {
            #expect(Set(effects[start..<(start + 3)]).count == 3)
        }
        #expect(zip(effects, effects.dropFirst()).allSatisfy { $0 != $1 })
    }

    @Test("Full Print frames the child just like Gradient Print before repeating below the header", arguments: Outfit.allCases)
    func fullPrintHeader(outfit: Outfit) {
        let size = CGSize(width: 402, height: 874)
        let full = OutfitPrintLayout(size: size, outfit: outfit, placement: .fullPrint, scene: .home)
        let gradient = OutfitPrintLayout(size: size, outfit: outfit, placement: .gradientPrint, scene: .home)
        #expect(full.headers == gradient.headers)
        #expect(full.tileTop >= 110)
        let photo = CGRect(x: 179, y: 66, width: 44, height: 44)
        var shuffle = OutfitShuffle(outfit)
        for _ in 0..<3 {
            let effect = shuffle.next(allowStar: true)
            let event = OutfitMotion(outfit: outfit, effect: effect, start: .now, choices: [2, 0, 1], stagger: 0.2)
            #expect(full.targets(for: event).allSatisfy { !$0.body.intersects(photo) })
        }
    }

    @Test("The expanded child picker has clear space in the center of Home, including wide windows", arguments: Outfit.allCases)
    func expandedHeader(outfit: Outfit) {
        for width in [320, 375, 402, 440, 584, 744, 1024, 1366] {
            let size = CGSize(width: width, height: 768)
            let window = WindowLayout.resolve(width: size.width, height: size.height)
            let center = size.width / 2
            let picker = (center - 64)...(center + 64)
            let layout = OutfitPrintLayout(size: size, outfit: outfit, placement: .fullPrint, scene: .home, babyCount: 5, window: window)
            let effect: OutfitEffect = switch outfit {
            case .duck: .pondRipple
            case .cloud: .sunshower
            case .berry: .ripen
            case .tulip: .bloom
            }
            let event = OutfitMotion(outfit: outfit, effect: effect, start: .now, choices: [0, 0], stagger: 0.2)
            let targets = layout.targets(for: event)
            #expect(targets.count == 2)
            #expect(targets.allSatisfy { $0.isHeader && !picker.overlaps($0.body.minX...$0.body.maxX) })
        }
    }

    @Test("Wide prints frame the picker with the inner edges of the artwork", arguments: [585, 744, 768, 820, 834, 844, 974])
    func wideHeader(width: Int) {
        let size = CGSize(width: width, height: width == 844 ? 390 : 1194)
        let window = WindowLayout.resolve(width: size.width, height: size.height)
        let center = size.width / 2
        for placement in [OutfitPlacement.gradientPrint, .fullPrint] {
            let layout = OutfitPrintLayout(size: size, outfit: .duck, placement: placement, scene: .home, babyCount: 3, window: window)
            let left = layout.headers.last { $0.clip.midX < center }
            let right = layout.headers.first { $0.clip.midX > center }
            #expect(left?.leading == true)
            #expect(right?.leading == false)
        }
    }

    @Test("Growth only animates ducks above the chart, even when a row is partially visible")
    func growth() {
        let event = OutfitMotion(outfit: .duck, effect: .pondRipple, start: .now, choices: [1, 2, 0], stagger: 0.2)
        let layout = OutfitPrintLayout(size: CGSize(width: 320, height: 568), outfit: .duck, placement: .fullPrint, scene: .growth)
        let ducks = layout.targets(for: event)
        #expect(ducks.count == 2)
        #expect(ducks.allSatisfy { $0.body.maxY < layout.fadeHeight * 0.19 })
    }

    @Test("A window selects complete motifs consistently across phone, tablet and split sizes", arguments: Outfit.allCases)
    func layout(outfit: Outfit) {
        let windows = [
            (320, 568), (375, 667), (390, 844), (440, 956), (568, 320), (584, 320), (585, 375),
            (844, 390), (744, 1133), (768, 1024), (975, 375), (1024, 768), (1366, 1024)
        ]
        var shuffle = OutfitShuffle(outfit)
        for _ in 0..<3 {
            let effect = shuffle.next(allowStar: true)
            for (width, height) in windows {
                let size = CGSize(width: width, height: height)
                for print in [OutfitPlacement.gradientPrint, .fullPrint] {
                    let choices = [17, 8, 4].prefix(effect.groupSize(for: print).upperBound)
                    let event = OutfitMotion(outfit: outfit, effect: effect, start: .now, choices: Array(choices), stagger: 0.2)
                    let layout = OutfitPrintLayout(size: size, outfit: outfit, placement: print, scene: .data)
                    let targets = layout.targets(for: event)
                    #expect(targets.count == (effect.solo ? 1 : print == .fullPrint ? 3 : 2))
                    #expect(targets == layout.targets(for: event))
                    for (index, target) in targets.enumerated() {
                        #expect(CGRect(origin: .zero, size: size).contains(target.body))
                        #expect(target.frame.contains(target.body))
                        #expect(targets.prefix(index).allSatisfy { !$0.body.intersects(target.body) })
                        if print == .gradientPrint {
                            #expect(target.isHeader)
                            #expect(target.body.maxY <= layout.fadeHeight * 0.12)
                        }
                    }
                }
            }
        }
    }

    @Test("The opener follows a short settle even if the user touches the screen right away")
    func opener() {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        var cadence = OutfitCadence.opening
        cadence.touch(at: now)
        #expect(cadence.delay(at: now) == 0.8)

        cadence.played(until: now + 3, idleWait: 12)
        #expect(cadence.delay(at: now + 3) == 12)
    }

    @Test("Taps bring the next motion forward without cutting short the current one or its quiet period")
    func followUp() {
        let end = Date(timeIntervalSinceReferenceDate: 100)
        var cadence = OutfitCadence.opening
        cadence.played(until: end, idleWait: 16)
        cadence.touch(at: end - 1)
        cadence.touch(at: end + 1)
        #expect(cadence.delay(at: end) == 6)

        cadence.played(until: end, idleWait: 12)
        cadence.touch(at: end + 7)
        #expect(cadence.delay(at: end + 7) == 2)
        cadence.touch(at: end + 8)
        #expect(cadence.delay(at: end + 8) == 1)
    }

    @Test("Only a trip through the background gives an eligible print another opener")
    func foregroundReturn() {
        let now = Date(timeIntervalSinceReferenceDate: 100)
        var cadence = OutfitCadence.opening
        cadence.played(until: now, idleWait: 15)
        cadence.update(phase: .inactive, eligible: true, at: now + 1)
        cadence.update(phase: .active, eligible: true, at: now + 2)
        #expect(cadence.delay(at: now + 2) == 13)

        cadence.update(phase: .background, eligible: true, at: now + 3)
        cadence.update(phase: .active, eligible: true, at: now + 4)
        #expect(cadence.delay(at: now + 4) == 0.8)

        cadence.update(phase: .background, eligible: true, at: now + 5)
        cadence.update(phase: .active, eligible: false, at: now + 6)
        #expect((10...16).contains(cadence.delay(at: now + 6)))
    }

    @Test("The opener prefers the header while later Full Print effects can start on a tile", arguments: Outfit.allCases)
    func visibleLead(outfit: Outfit) {
        let layout = OutfitPrintLayout(
            size: CGSize(width: 402, height: 874), outfit: outfit, placement: .fullPrint, scene: .home, babyCount: 5
        )
        var shuffle = OutfitShuffle(outfit)
        for _ in 0..<3 {
            let effect = shuffle.next(allowStar: true)
            let opener = OutfitMotion(outfit: outfit, effect: effect, start: .now, choices: [2], stagger: 0.2, isOpening: true)
            #expect(layout.targets(for: opener).first?.isHeader == true)
            let later = OutfitMotion(outfit: outfit, effect: effect, start: .now, choices: [2], stagger: 0.2)
            #expect(layout.targets(for: later).first?.isHeader == false)
        }
    }

    @Test("Only a completely exposed motif between cards can lead or join an effect")
    func betweenCards() throws {
        let size = CGSize(width: 402, height: 874)
        var layout = OutfitPrintLayout(size: size, outfit: .berry, placement: .fullPrint, scene: .home)
        let solo = OutfitMotion(outfit: .berry, effect: .ladybug, start: .now, choices: [2], stagger: 0.2)
        let group = OutfitMotion(outfit: .berry, effect: .ripen, start: .now, choices: [5, 2, 1], stagger: 0.2)
        let opening = OutfitMotion(outfit: .berry, effect: .ripen, start: .now, choices: [0], stagger: 0.2, isOpening: true)
        let tile = try #require(layout.targets(for: solo).first)
        #expect(!tile.isHeader)
        layout.covered = [
            CGRect(x: 0, y: 0, width: size.width, height: tile.body.minY),
            CGRect(x: 0, y: tile.body.maxY, width: size.width, height: size.height - tile.body.maxY),
            CGRect(x: 0, y: tile.body.minY, width: tile.body.minX, height: tile.body.height),
            CGRect(x: tile.body.maxX, y: tile.body.minY, width: size.width - tile.body.maxX, height: tile.body.height),
        ]
        for event in [opening, solo, group] {
            #expect(layout.targets(for: event) == [tile])
        }
        layout.covered[0].size.height += 1
        for event in [opening, solo, group] {
            #expect(layout.targets(for: event).isEmpty)
        }
    }

    @MainActor
    @Test("Scrolling a card over the moving artwork stops playback instead of moving the effect elsewhere")
    func scrollOverMotion() throws {
        let stage = OutfitStage()
        let id = UUID()
        var layout = OutfitPrintLayout(size: CGSize(width: 402, height: 874), outfit: .duck, placement: .fullPrint, scene: .home)
        let event = OutfitMotion(outfit: .duck, effect: .pondRipple, start: .now, choices: [0], stagger: 0.2, isOpening: true)
        stage.show(id, layout: layout)
        #expect(stage.play(event))
        let initial = try #require(stage.playback?.targets.first)
        layout.covered = [CGRect(x: 0, y: 300, width: 402, height: 600)]
        stage.update(id, layout: layout)
        #expect(stage.playback?.targets == [initial])
        layout.covered = [CGRect(origin: .zero, size: layout.size)]
        stage.update(id, layout: layout)
        #expect(stage.playback == nil)
        #expect(!stage.play(event))
        #expect(stage.waitingForSpace)
        layout.covered = [CGRect(x: 0, y: -10, width: 402, height: 900)]
        stage.update(id, layout: layout)
        #expect(stage.waitingForSpace)
        layout.covered = [CGRect(x: 0, y: 0, width: 402, height: 300)]
        stage.update(id, layout: layout)
        #expect(!stage.waitingForSpace)
        #expect(stage.play(event))
        #expect(stage.playback?.targets.first?.body.minY ?? 0 >= 300)
    }

    @MainActor
    @Test("Split panes share the same exposed area and a sheet takes over until dismissed")
    func visibleScreens() {
        let stage = OutfitStage()
        let left = UUID(), right = UUID(), sheet = UUID()
        let size = CGSize(width: 1024, height: 768)
        var layout = OutfitPrintLayout(size: size, outfit: .duck, placement: .fullPrint, scene: .data, sharedCanvas: true)
        let event = OutfitMotion(outfit: .duck, effect: .bubbleTrail, start: .now, choices: [1, 3, 7], stagger: 0.2)
        layout.covered = [CGRect(x: 0, y: 0, width: 512, height: 768)]
        stage.show(left, layout: layout)
        layout.covered = [CGRect(x: 512, y: 0, width: 512, height: 768)]
        stage.show(right, layout: layout)
        #expect(!stage.play(event))
        layout.covered = []
        stage.update(right, layout: layout)
        #expect(stage.play(event))
        #expect(stage.playback?.targets.allSatisfy { $0.body.minX >= 512 } == true)
        stage.show(sheet, layout: OutfitPrintLayout(size: size, outfit: .duck, placement: .gradientPrint, scene: .settings))
        #expect(stage.playback == nil)
        #expect(stage.play(event))
        #expect(stage.playback?.screens == [sheet])
        stage.hide(sheet)
        #expect(stage.playback == nil)
        #expect(stage.play(event))
        #expect(stage.playback?.screens == [left, right])
    }
}
