import SwiftUI

/// The LunIcons sleep glyph (crescent moon + Z), rebuilt from its 24-unit paths so it can move.
///
/// While `animating`, the moon breathes and rocks a little and Z's rise one after another out of the
/// crescent's hollow, each growing into the glyph's own Z before it fades. With `animating` off it draws the asset's
/// exact frame. Tint comes from the environment's foreground style.
struct SleepingGlyph: View {
    var size: CGFloat = 44
    /// `false` draws a static frame identical to the LunIcons glyph.
    var animating: Bool = true

    @Environment(\.iconStyle) private var iconStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // One timeline, paused while still, so starting or stopping keeps the same view instead of swapping it.
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 / 15 : nil, paused: !animating)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            SleepGlyphFrame(size: size, solid: iconStyle == .solid, pose: !animating ? .still : reduceMotion ? .pulse(time: time) : .asleep(time: time))
        }
    }
}

/// One frame of the sleep glyph, drawn in the asset's 24-unit space scaled to `size`.
struct SleepGlyphFrame: View {
    enum Pose {
        /// The asset's own frame.
        case still
        /// Reduce Motion: nothing moves, the Z's opacity swells and dims.
        case pulse(time: TimeInterval)
        /// The full loop.
        case asleep(time: TimeInterval)
    }

    var size: CGFloat
    var solid: Bool
    var pose: Pose

    var body: some View {
        Canvas { context, canvasSize in
            let unit = min(canvasSize.width, canvasSize.height) / SleepGlyphGeometry.viewBox
            let toCanvas = CGAffineTransform(scaleX: unit, y: unit)
            let stroke = StrokeStyle(lineWidth: SleepGlyphGeometry.lineWidth * unit, lineCap: .round, lineJoin: .round)

            let moon = SleepGlyphGeometry.moon.applying(moonTransform.concatenating(toCanvas))
            if solid { context.fill(moon, with: .foreground) }
            context.stroke(moon, with: .foreground, style: stroke)

            for letter in letters {
                var layer = context
                layer.opacity = letter.opacity
                var letterStroke = stroke
                letterStroke.lineWidth *= letter.scale
                layer.stroke(
                    SleepGlyphGeometry.letter.applying(letter.transform.concatenating(toCanvas)),
                    with: .foreground,
                    style: letterStroke
                )
            }
        }
        .frame(width: size, height: size)
    }

    // MARK: Moon

    /// A slow breath: the moon swells about 2% and rocks ±3° around its own centre.
    private var moonTransform: CGAffineTransform {
        guard case .asleep(let time) = pose else { return .identity }
        let breath = sin(2 * .pi * time / SleepGlyphGeometry.breathPeriod)
        let rock = sin(2 * .pi * time / SleepGlyphGeometry.breathPeriod - .pi / 3)
        let centre = SleepGlyphGeometry.moonCentre
        let scale = 1 + 0.02 * breath
        return CGAffineTransform(translationX: -centre.x, y: -centre.y)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(rotationAngle: 3 * .pi / 180 * rock))
            .concatenating(CGAffineTransform(translationX: centre.x, y: centre.y))
    }

    // MARK: Z's

    private struct Letter {
        var transform: CGAffineTransform
        var scale: CGFloat
        var opacity: Double
    }

    private var letters: [Letter] {
        switch pose {
        case .still:
            return [Letter(transform: .identity, scale: 1, opacity: 1)]
        case .pulse(let time):
            let wave = 0.5 + 0.5 * cos(2 * .pi * time / SleepGlyphGeometry.pulsePeriod)
            return [Letter(transform: .identity, scale: 1, opacity: 0.45 + 0.55 * wave)]
        case .asleep(let time):
            return (0..<SleepGlyphGeometry.letterCount).map { index in
                let offset = Double(index) / Double(SleepGlyphGeometry.letterCount)
                let life = (time / SleepGlyphGeometry.letterLife + offset).truncatingRemainder(dividingBy: 1)
                return risingLetter(life: life)
            }
        }
    }

    /// One Z's life, 0...1: it fades in small inside the crescent's hollow, rises and grows into the
    /// glyph's own Z, rests there a moment, then lifts away and fades. The next Z is half a life
    /// behind, so it is still small and low while this one is at full size.
    private func risingLetter(life: Double) -> Letter {
        let travel = smoothstep(0.12, 0.58, life)
        let lift = smoothstep(0.58, 0.9, life)
        let scale = SleepGlyphGeometry.letterStartScale + (1 - SleepGlyphGeometry.letterStartScale) * travel
        let from = SleepGlyphGeometry.letterStart
        let to = SleepGlyphGeometry.letterCentre
        let x = from.x + (to.x - from.x) * travel + 0.4 * lift
        let y = from.y + (to.y - from.y) * travel - 0.9 * lift
        let fadeIn = smoothstep(0, 0.16, life)
        let fadeOut = 1 - smoothstep(0.64, 0.84, life)
        let centre = SleepGlyphGeometry.letterCentre
        let transform = CGAffineTransform(translationX: -centre.x, y: -centre.y)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: x, y: y))
        return Letter(transform: transform, scale: scale, opacity: fadeIn * fadeOut)
    }

    private func smoothstep(_ lower: Double, _ upper: Double, _ value: Double) -> Double {
        let t = min(max((value - lower) / (upper - lower), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// The glyph's paths in its 24×24 viewBox, from `glyph-sleep-outline.svg`. The solid glyph is the
/// same moon filled as well as stroked, with the same stroked Z.
private enum SleepGlyphGeometry {
    static let viewBox: CGFloat = 24
    static let lineWidth: CGFloat = 2

    /// Centre of the moon's outer arc (radius 8); the moon breathes around it.
    static let moonCentre = CGPoint(x: 11, y: 13)
    /// Centre of the Z's 4×4 box.
    static let letterCentre = CGPoint(x: 18, y: 5)
    /// Where a rising Z is born: inside the crescent's hollow, clear of the moon's stroke.
    static let letterStart = CGPoint(x: 13.6, y: 10.4)
    static let letterStartScale: CGFloat = 0.4

    static let letterCount = 2
    /// Seconds one Z takes to rise and fade; the second follows half a life behind.
    static let letterLife: TimeInterval = 6
    static let breathPeriod: TimeInterval = 6
    static let pulsePeriod: TimeInterval = 4

    /// `M18.88 14.38 A8 8 0 1 1 9.62 5.12 A7 7 0 0 0 18.88 14.38 Z`
    static let moon: Path = {
        let lowerTip = CGPoint(x: 18.88, y: 14.38)
        let upperTip = CGPoint(x: 9.62, y: 5.12)
        let hollowCentre = CGPoint(x: 16, y: 8)
        var path = Path()
        path.move(to: lowerTip)
        // SVG sweep-flag 1 is increasing angle in y-down space, which SwiftUI calls `clockwise: false`.
        path.addArc(
            center: moonCentre, radius: 8,
            startAngle: angle(from: moonCentre, to: lowerTip),
            endAngle: angle(from: moonCentre, to: upperTip),
            clockwise: false
        )
        path.addArc(
            center: hollowCentre, radius: 7,
            startAngle: angle(from: hollowCentre, to: upperTip),
            endAngle: angle(from: hollowCentre, to: lowerTip),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }()

    /// `M16 3 H20 L16 7 H20`
    static let letter: Path = {
        var path = Path()
        path.move(to: CGPoint(x: 16, y: 3))
        path.addLine(to: CGPoint(x: 20, y: 3))
        path.addLine(to: CGPoint(x: 16, y: 7))
        path.addLine(to: CGPoint(x: 20, y: 7))
        return path
    }()

    private static func angle(from centre: CGPoint, to point: CGPoint) -> Angle {
        .radians(atan2(point.y - centre.y, point.x - centre.x))
    }
}

// MARK: - Pumping

/// Our pumping glyph (flange, tube, bottle), rebuilt from its 24-unit primitives so it can move.
///
/// While `animating`, the flange draws in and lets go about once a second, a drop falls into the
/// bottle on each draw, and the level line climbs, fades at the top and starts again from the
/// bottom. With `animating` off it draws the asset's exact frame. Tint comes from the environment's
/// foreground style.
struct PumpingGlyph: View {
    var size: CGFloat = 44
    /// `false` draws a static frame identical to the asset.
    var animating: Bool = true

    @Environment(\.iconStyle) private var iconStyle

    var body: some View {
        GlyphLoop(animating: animating) { pose in
            PumpGlyphFrame(size: size, solid: iconStyle == .solid, pose: pose)
        }
    }
}

/// One frame of the pumping glyph, drawn in the asset's 24-unit space scaled to `size`.
struct PumpGlyphFrame: View {
    var size: CGFloat
    var solid: Bool
    var pose: GlyphPose

    var body: some View {
        Canvas { context, canvasSize in
            let unit = min(canvasSize.width, canvasSize.height) / PumpGlyphGeometry.viewBox
            let toCanvas = CGAffineTransform(scaleX: unit, y: unit)
            let stroke = StrokeStyle(lineWidth: PumpGlyphGeometry.lineWidth * unit, lineCap: .round, lineJoin: .round)
            let flange = PumpGlyphGeometry.flange.applying(flangeTransform.concatenating(toCanvas))
            let tube = PumpGlyphGeometry.tube.applying(toCanvas)
            let bottle = PumpGlyphGeometry.bottle.applying(toCanvas)
            let milk = self.milk

            // A layer, so the solid glyph's milk can be cut out of the filled bottle.
            context.drawLayer { layer in
                if solid {
                    layer.fill(flange, with: .foreground)
                    layer.fill(bottle, with: .foreground)
                }
                layer.stroke(tube, with: .foreground, style: stroke)
                layer.stroke(flange, with: .foreground, style: stroke)
                layer.stroke(bottle, with: .foreground, style: stroke)

                var ink = layer
                if solid { ink.blendMode = .destinationOut }
                let shading: GraphicsContext.Shading = solid ? .color(.black) : .foreground

                var level = ink
                level.opacity = milk.levelOpacity
                let rise = CGAffineTransform(translationX: 0, y: milk.levelY - PumpGlyphGeometry.levelRest)
                level.stroke(PumpGlyphGeometry.level.applying(rise.concatenating(toCanvas)), with: shading, style: stroke)

                if milk.dropOpacity > 0 {
                    var drop = ink
                    drop.opacity = milk.dropOpacity
                    let radius = PumpGlyphGeometry.dropRadius
                    let dot = CGRect(
                        x: PumpGlyphGeometry.dropX - radius, y: milk.dropY - radius,
                        width: radius * 2, height: radius * 2
                    )
                    drop.fill(Path(ellipseIn: dot).applying(toCanvas), with: shading)
                }
            }
        }
        .frame(width: size, height: size)
    }

    // MARK: Flange

    /// Suction: the horn draws in about 4% toward its neck, quickly, then lets go slowly.
    private var flangeTransform: CGAffineTransform {
        guard case .moving(let time) = pose else { return .identity }
        let beat = (time / PumpGlyphGeometry.beatPeriod).truncatingRemainder(dividingBy: 1)
        let draw = glyphSmoothstep(0, 0.3, beat) * (1 - glyphSmoothstep(0.3, 1, beat))
        let scale = 1 - PumpGlyphGeometry.drawDepth * draw
        let neck = PumpGlyphGeometry.neck
        return CGAffineTransform(translationX: -neck.x, y: -neck.y)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: neck.x, y: neck.y))
    }

    // MARK: Milk

    private struct Milk {
        var levelY: CGFloat = PumpGlyphGeometry.levelRest
        var levelOpacity: Double = 1
        var dropY: CGFloat = 0
        var dropOpacity: Double = 0
    }

    private var milk: Milk {
        switch pose {
        case .still:
            return Milk()
        case .pulse(let time):
            let wave = 0.5 + 0.5 * cos(2 * .pi * time / PumpGlyphGeometry.pulsePeriod)
            return Milk(levelOpacity: 0.45 + 0.55 * wave)
        case .moving(let time):
            // The level climbs through one fill, fading in at the bottom and out at the top.
            let fill = (time / PumpGlyphGeometry.fillPeriod).truncatingRemainder(dividingBy: 1)
            let climb = glyphSmoothstep(0.04, 0.9, fill)
            let levelY = PumpGlyphGeometry.levelLow + (PumpGlyphGeometry.levelHigh - PumpGlyphGeometry.levelLow) * climb
            let levelOpacity = glyphSmoothstep(0, 0.08, fill) * (1 - glyphSmoothstep(0.9, 1, fill))

            // One drop a beat: it lets go as the flange finishes its draw and falls onto the level
            // line. It goes faint once the bottle is too full to show it.
            let beat = (time / PumpGlyphGeometry.beatPeriod).truncatingRemainder(dividingBy: 1)
            let fall = glyphSmoothstep(0.3, 0.8, beat)
            let from = PumpGlyphGeometry.dropStart
            let to = levelY - PumpGlyphGeometry.lineWidth / 2
            let room = glyphSmoothstep(0.9, 1.6, to - from)
            let dropOpacity = glyphSmoothstep(0.2, 0.34, beat) * (1 - glyphSmoothstep(0.66, 0.8, beat)) * room * levelOpacity
            return Milk(
                levelY: levelY,
                levelOpacity: levelOpacity,
                dropY: from + (to - from) * fall * fall,
                dropOpacity: dropOpacity
            )
        }
    }
}

/// The glyph's primitives in its 24×24 viewBox, from `glyph-pumping-outline.svg`. The solid glyph
/// is the same flange and bottle filled as well as stroked, with the level line cut out.
private enum PumpGlyphGeometry {
    static let viewBox: CGFloat = 24
    static let lineWidth: CGFloat = 2

    static let flange = GlyphPath.parse("M16 11H8L3 9L7 3L9.9 6.9A3 3 0 0 1 15 9V11")
    static let tube = GlyphPath.parse("M14 7h3a4 4 0 0 1 4 4v5")
    static let bottle = Path(roundedRect: CGRect(x: 7, y: 13, width: 10, height: 8), cornerRadius: 3, style: .circular)
    static let level = GlyphPath.parse("M11 17H13")

    /// Where the flange meets the bottle; the horn draws in toward it.
    static let neck = CGPoint(x: 15, y: 11)
    static let drawDepth: CGFloat = 0.04
    /// Seconds per suction beat, and per drop.
    static let beatPeriod: TimeInterval = 1.2
    /// Seconds for the level to climb the bottle: six beats, so every fill starts on a beat.
    static let fillPeriod: TimeInterval = 7.2
    static let pulsePeriod: TimeInterval = 4

    /// The asset's level line, and how far the moving one travels either side of it.
    static let levelRest: CGFloat = 17
    static let levelLow: CGFloat = 18.4
    static let levelHigh: CGFloat = 15.8

    static let dropX: CGFloat = 12
    static let dropStart: CGFloat = 14.7
    static let dropRadius: CGFloat = 0.6
}

// MARK: - Breastfeeding

/// Our breastfeed glyph (parent cradling a baby), rebuilt from its 24-unit paths so it can move.
///
/// While `animating`, parent and baby sway together on a slow breath, the baby nestles along the
/// crook of the arm as the parent's head leans in, and now and then a small heart drifts up from
/// between them. With `animating` off it draws the asset's exact frame. Tint comes from the
/// environment's foreground style.
struct BreastfeedingGlyph: View {
    var size: CGFloat = 44
    /// `false` draws a static frame identical to the asset.
    var animating: Bool = true

    @Environment(\.iconStyle) private var iconStyle

    var body: some View {
        GlyphLoop(animating: animating) { pose in
            BreastfeedGlyphFrame(size: size, solid: iconStyle == .solid, pose: pose)
        }
    }
}

/// One frame of the breastfeed glyph, drawn in the asset's 24-unit space scaled to `size`.
struct BreastfeedGlyphFrame: View {
    var size: CGFloat
    var solid: Bool
    var pose: GlyphPose

    var body: some View {
        Canvas { context, canvasSize in
            let unit = min(canvasSize.width, canvasSize.height) / BreastfeedGlyphGeometry.viewBox
            let toCanvas = CGAffineTransform(scaleX: unit, y: unit)
            let stroke = StrokeStyle(
                lineWidth: BreastfeedGlyphGeometry.lineWidth * unit, lineCap: .round, lineJoin: .round
            )
            let motion = self.motion
            let head = motion.head.concatenating(toCanvas)
            let body = motion.body.concatenating(toCanvas)
            let baby = motion.baby.concatenating(toCanvas)

            var babyLayer = context
            babyLayer.opacity = motion.babyOpacity
            if solid {
                context.fill(BreastfeedGlyphGeometry.solidHead.applying(head), with: .foreground)
                context.fill(BreastfeedGlyphGeometry.solidBody.applying(body), with: .foreground)
                babyLayer.fill(BreastfeedGlyphGeometry.solidBaby.applying(baby), with: .foreground)
            } else {
                context.stroke(BreastfeedGlyphGeometry.head.applying(head), with: .foreground, style: stroke)
                context.stroke(BreastfeedGlyphGeometry.body.applying(body), with: .foreground, style: stroke)
                babyLayer.stroke(BreastfeedGlyphGeometry.baby.applying(baby), with: .foreground, style: stroke)
            }

            if let heart = motion.heart {
                // Its own layer, so the fill and its soft edge fade as one shape.
                var faded = context
                faded.opacity = heart.opacity
                faded.drawLayer { layer in
                    let path = BreastfeedGlyphGeometry.heart.applying(heart.transform.concatenating(toCanvas))
                    var edge = stroke
                    edge.lineWidth = BreastfeedGlyphGeometry.heartEdgeWidth * unit * heart.scale
                    layer.fill(path, with: .foreground)
                    layer.stroke(path, with: .foreground, style: edge)
                }
            }
        }
        .frame(width: size, height: size)
    }

    private struct Heart {
        var transform: CGAffineTransform
        var scale: CGFloat
        var opacity: Double
    }

    private struct Motion {
        var head: CGAffineTransform = .identity
        var body: CGAffineTransform = .identity
        var baby: CGAffineTransform = .identity
        var babyOpacity: Double = 1
        var heart: Heart?
    }

    private var motion: Motion {
        switch pose {
        case .still:
            return Motion()
        case .pulse(let time):
            let wave = 0.5 + 0.5 * cos(2 * .pi * time / BreastfeedGlyphGeometry.pulsePeriod)
            return Motion(babyOpacity: 0.5 + 0.5 * wave)
        case .moving(let time):
            let phase = 2 * .pi * time / BreastfeedGlyphGeometry.breathPeriod
            // Both sway from where the parent sits; the baby's nestle and the head's lean trail it.
            let sway = Self.rotation(BreastfeedGlyphGeometry.swayDegrees * sin(phase), about: BreastfeedGlyphGeometry.seat)
            let nestle = sin(phase - .pi / 3)
            let lean = Self.rotation(BreastfeedGlyphGeometry.leanDegrees * nestle, about: BreastfeedGlyphGeometry.neck)
            let cradle = Self.rotation(
                -BreastfeedGlyphGeometry.nestleDegrees * nestle, about: BreastfeedGlyphGeometry.cradleCentre
            )
            return Motion(
                head: lean.concatenating(sway),
                body: sway,
                baby: cradle.concatenating(sway),
                heart: heart(time: time)
            )
        }
    }

    /// One heart's life, 0...1: it fades in small above the baby, drifts up between the two heads as
    /// it grows, then lifts away and fades. The second half of each life is empty.
    private func heart(time: TimeInterval) -> Heart? {
        let life = (time / BreastfeedGlyphGeometry.heartLife).truncatingRemainder(dividingBy: 1)
        let opacity = glyphSmoothstep(0.02, 0.14, life) * (1 - glyphSmoothstep(0.36, 0.52, life))
        guard opacity > 0 else { return nil }
        let travel = glyphSmoothstep(0.02, 0.34, life)
        let lift = glyphSmoothstep(0.34, 0.54, life)
        let scale = BreastfeedGlyphGeometry.heartStartScale + (1 - BreastfeedGlyphGeometry.heartStartScale) * travel
        let from = BreastfeedGlyphGeometry.heartStart
        let to = BreastfeedGlyphGeometry.heartRest
        let transform = CGAffineTransform(scaleX: scale, y: scale)
            .concatenating(CGAffineTransform(
                translationX: from.x + (to.x - from.x) * travel + 0.3 * lift,
                y: from.y + (to.y - from.y) * travel - 0.8 * lift
            ))
        return Heart(transform: transform, scale: scale, opacity: opacity)
    }

    private static func rotation(_ degrees: CGFloat, about centre: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: -centre.x, y: -centre.y)
            .concatenating(CGAffineTransform(rotationAngle: degrees * .pi / 180))
            .concatenating(CGAffineTransform(translationX: centre.x, y: centre.y))
    }
}

/// The glyph's paths in its 24×24 viewBox. The outline ones are the stroked primitives of
/// `glyph-breastfeed-outline.svg`; the solid ones are the three filled shapes of
/// `glyph-breastfeed.svg`, which are not the outline's primitives filled in.
private enum BreastfeedGlyphGeometry {
    static let viewBox: CGFloat = 24
    static let lineWidth: CGFloat = 2

    static let head = Path(ellipseIn: CGRect(x: 5, y: 3, width: 6, height: 6))
    static let body = GlyphPath.parse("M6.48 13.24A5 5 0 0 0 3 18A3 3 0 0 0 6 21H13A8 8 0 0 0 20.14 16.61")
    static let baby: Path = {
        var path = Path(ellipseIn: CGRect(x: 14.75, y: 8.95, width: 4.5, height: 4.5))
        path.addPath(GlyphPath.parse(
            "M14.8 10.73A3 3 0 0 0 11.62 11.94L10.8 13.13A2.6 2.6 0 0 0 14.02 16.97L15.33 16.37A3 3 0 0 0 17.08 13.45"
        ))
        return path
    }()

    static let solidHead = Path(ellipseIn: CGRect(x: 4, y: 2, width: 8, height: 8))
    static let solidBody = GlyphPath.parse(
        "M6 22C3.79 22 2 20.21 2 18C2 15.86 3.14 13.88 4.99 12.81C6.15 12.13 7.49 11.88 8.78 12.05"
            + "C9.19 12.1 9.35 12.57 9.19 12.95C8.56 14.36 8.77 16.03 9.79 17.25"
            + "C10.98 18.66 12.96 19.11 14.64 18.34L15.96 17.74C16.58 17.45 17.12 17.04 17.54 16.53"
            + "C18.12 15.9 19.1 15.83 19.76 16.38C20.43 16.93 20.56 17.9 20.05 18.6"
            + "C18.34 20.75 15.75 22 13 22L6 22Z"
    )
    static let solidBaby = GlyphPath.parse(
        "M13.76 10.91C13.91 9.25 15.3 7.95 17 7.95C18.79 7.95 20.25 9.41 20.25 11.2"
            + "C20.25 12.99 18.79 14.45 17 14.45C16.9 14.45 16.81 14.45 16.72 14.44"
            + "C16.49 15.18 15.96 15.81 15.23 16.14L13.92 16.74C12.96 17.19 11.82 16.93 11.13 16.12"
            + "C10.45 15.31 10.4 14.14 11 13.27L11.82 12.08C12.28 11.41 12.99 11 13.76 10.91Z"
    )

    /// Seconds per breath: one sway there and back.
    static let breathPeriod: TimeInterval = 5
    static let pulsePeriod: TimeInterval = 4

    /// Where the parent sits; both sway around it.
    static let seat = CGPoint(x: 8, y: 21)
    static let swayDegrees: CGFloat = 2
    /// The parent's head leans toward the baby from here.
    static let neck = CGPoint(x: 8, y: 11)
    static let leanDegrees: CGFloat = 3
    /// Centre of the forearm's arc (radius 8); the baby nestles by turning around it, along the arm.
    static let cradleCentre = CGPoint(x: 13, y: 13)
    static let nestleDegrees: CGFloat = 5

    /// A heart about 3 units wide, centred on the origin.
    static let heart = GlyphPath.parse("M0 1.5C-2.4 -0.1 -1.4 -1.9 0 -0.7C1.4 -1.9 2.4 -0.1 0 1.5Z")
    /// A thin stroke over the fill, to round the heart's point and cleft. Both icon styles fill it:
    /// at this size an outlined heart closes up.
    static let heartEdgeWidth: CGFloat = 0.7
    /// Seconds between hearts: two breaths. Each is on screen for about half of that.
    static let heartLife: TimeInterval = 10
    static let heartStart = CGPoint(x: 14.6, y: 6.2)
    static let heartRest = CGPoint(x: 16.6, y: 4)
    static let heartStartScale: CGFloat = 0.5
}

// MARK: - Shared

/// What a glyph's frame shows at one instant.
enum GlyphPose {
    /// The asset's own frame.
    case still
    /// Reduce Motion: nothing moves, one part's opacity swells and dims.
    case pulse(time: TimeInterval)
    /// The full loop.
    case moving(time: TimeInterval)
}

/// Picks a glyph's pose: still, the Reduce Motion pulse, or the full loop on a timeline.
private struct GlyphLoop<Frame: View>: View {
    var animating: Bool
    @ViewBuilder var frame: (GlyphPose) -> Frame

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // One timeline, paused while still, so starting or stopping keeps the same view instead of swapping it.
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 / 15 : nil, paused: !animating)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            frame(!animating ? .still : reduceMotion ? .pulse(time: time) : .moving(time: time))
        }
    }
}

private func glyphSmoothstep(_ lower: Double, _ upper: Double, _ value: Double) -> Double {
    let t = min(max((value - lower) / (upper - lower), 0), 1)
    return t * t * (3 - 2 * t)
}

/// Builds a `Path` from SVG path data, so a glyph's paths can be pasted straight from its asset.
/// Handles what our glyphs use: M, L, H, V, C, Z and circular A arcs, absolute or relative.
private enum GlyphPath {
    static func parse(_ data: String) -> Path {
        var path = Path()
        var current = CGPoint.zero
        var start = CGPoint.zero
        for (command, values) in commands(in: data) {
            let relative = command.isLowercase
            let origin = relative ? current : .zero
            func point(_ index: Int) -> CGPoint {
                CGPoint(x: origin.x + values[index], y: origin.y + values[index + 1])
            }
            switch command.uppercased() {
            case "M":
                current = point(0)
                start = current
                path.move(to: current)
            case "L":
                current = point(0)
                path.addLine(to: current)
            case "H":
                current.x = (relative ? current.x : 0) + values[0]
                path.addLine(to: current)
            case "V":
                current.y = (relative ? current.y : 0) + values[0]
                path.addLine(to: current)
            case "C":
                let end = point(4)
                path.addCurve(to: end, control1: point(0), control2: point(2))
                current = end
            case "A":
                let end = point(5)
                addArc(to: &path, from: current, to: end, radius: values[0], large: values[3] != 0, sweep: values[4] != 0)
                current = end
            case "Z":
                path.closeSubpath()
                current = start
            default:
                assertionFailure("Unsupported path command \(command)")
            }
        }
        return path
    }

    /// Splits path data into commands, each with exactly the numbers it takes.
    private static func commands(in data: String) -> [(Character, [CGFloat])] {
        let counts: [Character: Int] = ["M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "A": 7, "Z": 0]
        var result: [(Character, [CGFloat])] = []
        var command: Character?
        var number = ""
        var values: [CGFloat] = []

        func flush() {
            if let value = Double(number) { values.append(value) }
            number = ""
            guard let command, let count = counts[Character(command.uppercased())], count > 0 else { return }
            while values.count >= count {
                result.append((command, Array(values.prefix(count))))
                values.removeFirst(count)
            }
        }

        for character in data {
            if character.isLetter {
                flush()
                values = []
                command = character
                if character.uppercased() == "Z" { result.append((character, [])) }
            } else if character == "-" && !number.isEmpty {
                flush()
                number = "-"
            } else if character == " " || character == "," {
                flush()
            } else {
                number.append(character)
            }
        }
        flush()
        return result
    }

    /// SVG's endpoint arc for a circle: finds the centre, then sweeps the way the flags say.
    private static func addArc(
        to path: inout Path, from: CGPoint, to end: CGPoint, radius: CGFloat, large: Bool, sweep: Bool
    ) {
        let half = CGPoint(x: (from.x - end.x) / 2, y: (from.y - end.y) / 2)
        let reach = hypot(half.x, half.y)
        guard reach > 0 else { return }
        let radius = max(radius, reach)
        let offset = (radius * radius - reach * reach).squareRoot() / reach * (large != sweep ? 1 : -1)
        let centre = CGPoint(
            x: (from.x + end.x) / 2 + offset * half.y,
            y: (from.y + end.y) / 2 - offset * half.x
        )
        // SVG sweep-flag 1 is increasing angle in y-down space, which SwiftUI calls `clockwise: false`.
        path.addArc(
            center: centre, radius: radius,
            startAngle: .radians(atan2(from.y - centre.y, from.x - centre.x)),
            endAngle: .radians(atan2(end.y - centre.y, end.x - centre.x)),
            clockwise: !sweep
        )
    }
}

#Preview("Animated glyphs") {
    VStack(spacing: 28) {
        ForEach(IconStyle.allCases) { style in
            VStack(spacing: 16) {
                HStack(spacing: 28) {
                    VStack(spacing: 8) {
                        SleepingGlyph()
                        Text("\(style.rawValue), animating").font(.caption2).foregroundStyle(.secondary)
                    }
                    VStack(spacing: 8) {
                        SleepingGlyph(animating: false)
                        Text("\(style.rawValue), static").font(.caption2).foregroundStyle(.secondary)
                    }
                    SleepingGlyph(size: 96)
                }
                .foregroundStyle(.indigo)
                HStack(spacing: 28) {
                    PumpingGlyph()
                    PumpingGlyph(animating: false)
                    PumpingGlyph(size: 96)
                }
                .foregroundStyle(.teal)
                HStack(spacing: 28) {
                    BreastfeedingGlyph()
                    BreastfeedingGlyph(animating: false)
                    BreastfeedingGlyph(size: 96)
                }
                .foregroundStyle(.pink)
            }
            .environment(\.iconStyle, style)
        }
    }
    .padding(32)
}
