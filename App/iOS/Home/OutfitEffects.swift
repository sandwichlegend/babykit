import SwiftUI

struct OutfitEffects {
    let effect: OutfitEffect
    let progress: Double
    let facingRight: Bool
    let body: CGRect
    let art: GraphicsContext.ResolvedImage
    let frame: CGRect
    var avatarBand: ClosedRange<CGFloat>? = nil

    func draw(in context: GraphicsContext) {
        let u = progress
        guard u > 0, u < 1 else { return stamp(context) }
        switch effect {
        case .pondRipple: pondRipple(context, u)
        case .bottomsUp: bottomsUp(context, u)
        case .bubbleTrail: bubbleTrail(context, u)
        case .sunshower: sunshower(context, u)
        case .passingBreeze: passingBreeze(context, u)
        case .shootingStar: shootingStar(context, u)
        case .onTheVine: onTheVine(context, u)
        case .ripen: ripen(context, u)
        case .ladybug: ladybug(context, u)
        case .inTheBreeze: inTheBreeze(context, u)
        case .bloom: bloom(context, u)
        case .butterfly: butterfly(context, u)
        }
    }

    private var x: CGFloat { body.midX }
    private var y: CGFloat { body.midY }
    private var w: CGFloat { body.width }
    private var h: CGFloat { body.height }
    private var f: CGFloat { facingRight ? 1 : -1 }

    private var k: CGFloat {
        let tuned: CGFloat = switch effect {
        case .pondRipple, .bottomsUp, .bubbleTrail: 34
        case .sunshower, .passingBreeze, .shootingStar: 44.7
        case .onTheVine, .ripen, .ladybug: 26
        case .inTheBreeze, .bloom, .butterfly: 22.7
        }
        return w / tuned
    }

    private var reach: CGFloat { min(k, 1.15) }

    private var upwardReach: CGFloat { min(reach, max(0, body.minY - 9 * k) / 43) }

    private var water: CGFloat { body.maxY + 2 * k }

    private var cloud: CGRect { CGRect(x: body.minX, y: body.minY, width: w, height: h * 0.75) }

    private var drops: [CGRect] {
        let depths = facingRight ? [0.163, 0.19, 0.214] : [0.216, 0.195, 0.165]
        return zip([0.305, 0.505, 0.705], depths).map { center, depth in
            CGRect(x: body.minX + w * (center - 0.065), y: body.maxY - w * depth, width: w * 0.13, height: w * depth)
        }
    }

    private static let margin: CGFloat = 4

    /// +1 when the band lies right of the body, -1 when left, 0 without a band.
    private var side: CGFloat {
        guard let band = avatarBand else { return 0 }
        return body.midX < (band.lowerBound + band.upperBound) / 2 ? 1 : -1
    }

    private var bodyEdge: CGFloat { side > 0 ? body.maxX : body.minX }

    private func clearance(from cx: CGFloat) -> CGFloat {
        guard let band = avatarBand else { return .infinity }
        return max(0, (side > 0 ? band.lowerBound - cx : cx - band.upperBound) - Self.margin)
    }

    private func fit(_ extent: CGFloat, at cx: CGFloat) -> CGFloat {
        guard side != 0, extent > 0 else { return 1 }
        return soft(extent, clearance(from: cx)) / extent
    }

    /// Eases a body's slide and tilt about `pivotY` so its band-side corners stay clear.
    private func lean(dx: CGFloat = 0, angle: Double = 0, pivotY: CGFloat? = nil) -> (dx: CGFloat, angle: Double) {
        guard side != 0 else { return (dx, angle) }
        let py = pivotY ?? y
        let swing = max(0, side * (py - body.minY) * angle, side * (py - body.maxY) * angle)
        let reach = side * dx + swing
        guard reach > 0 else { return (dx, angle) }
        let ratio = soft(reach, clearance(from: bodyEdge)) / reach
        return (dx * ratio, angle * ratio)
    }

    private func stretch(_ s: CGFloat) -> CGFloat {
        side == 0 ? s : 1 + abs(lean(dx: side * (s - 1) * w / 2).dx) * 2 / w
    }

    private var cloudShape: Path {
        var path = Path(body)
        for drop in drops { path.addRect(drop) }
        return path
    }

    private func pondRipple(_ c: GraphicsContext, _ u: Double) {
        let t = clamp((u - 0.22) / 0.78)
        let bob = sin(t * .pi * 2 * 1.65) * exp(-4.6 * t) * 1.84 * smooth((1 - t) * 4)
        let a = windowed(u / 0.65, 0.3)
        let s = k * fit(29 * k, at: x)
        if a > 0 {
            let yy = water + (1 - smooth(u / 0.32)) * 13 * k
            let wave = Gradient(stops: [
                .init(color: rgb(0x319F9C, 0), location: 0),
                .init(color: rgb(0x319F9C, 0.93), location: 0.5),
                .init(color: rgb(0x319F9C, 0), location: 1),
            ])
            line(c, [(-29, 1), (-14, -9), (7, 6), (29, -2)], origin: CGPoint(x: x, y: yy), scale: s,
                 with: .linearGradient(wave, startPoint: CGPoint(x: x - 29 * s, y: yy), endPoint: CGPoint(x: x + 29 * s, y: yy)),
                 width: 4 * k, alpha: a * 0.65)
            line(c, [(-17, -3), (-7, -5), (4, 2), (17, -2)], origin: CGPoint(x: x, y: yy), scale: s,
                 with: .color(rgb(0xFCFFFF)), width: 1.3 * k, alpha: a * 0.96)
        }
        let pivot = CGPoint(x: x, y: y + h * 0.48)
        stamp(c, pivot: pivot, dy: -5 * k * bob, angle: lean(angle: -0.105 * f * bob, pivotY: pivot.y).angle)
        ring(c, CGPoint(x: x, y: water + k), u: (u - 0.25) * 1.6, size: 23 * k * fit(23 * k, at: x), color: rgb(0x398E87))
    }

    private func bottomsUp(_ c: GraphicsContext, _ u: Double) {
        let dip = smooth((u - 0.09) / 0.23) * (1 - smooth((u - 0.43) / 0.16))
        let t = clamp((u - 0.52) / 0.48)
        let bounce = sin(t * .pi * 2) * exp(-3 * t)
        var above = c
        above.clip(to: Path(CGRect(x: x - w, y: water - 2 * h, width: 2 * w, height: 2 * h)))
        let tip = lean(dx: f * 1.5 * k * dip, angle: f * (0.78 * dip - 0.18 * bounce))
        stamp(above, dx: tip.dx, dy: (9 * dip - 6 * bounce) * k, angle: tip.angle)
        let s = f * side > 0 ? fit(30 * k, at: x) : 1
        let bx = x + f * 13 * k * s
        ring(c, CGPoint(x: bx, y: water), u: (u - 0.27) * 2, size: 13 * k * s, color: rgb(0x337E79))
        ring(c, CGPoint(x: bx, y: water), u: (u - 0.51) * 2.1, size: 17 * k * s, color: rgb(0x4DA89B))
        for i in 0..<3 {
            let t = clamp((u - 0.48 - 0.023 * Double(i)) * 3)
            let center = CGPoint(x: bx + f * (5 + CGFloat(i) * 4) * k * s * t, y: water - k * (12 + CGFloat(i) * 4) * 4 * t * (1 - t))
            oval(c, center, 1.1 * k, 2 * k, fill: rgb(0x55B6B7), stroke: rgb(0xFFFFFF, 0.65), width: 0.5 * k,
                 alpha: windowed(t), rotation: 0.5 * f)
        }
    }

    private func bubbleTrail(_ c: GraphicsContext, _ u: Double) {
        let breath = pulse(u * 1.8)
        let pivot = CGPoint(x: x, y: y + h * 0.42)
        let tip = lean(dx: -f * breath * k, angle: -0.12 * f * breath, pivotY: pivot.y)
        stamp(c, pivot: pivot, dx: tip.dx, dy: -1.8 * k * breath, angle: tip.angle)
        let s = f * side > 0 ? fit(31 * k, at: x) : 1
        for i in 0..<3 {
            let t = clamp((u - 0.09 - 0.136 * Double(i)) / 0.57)
            let r = [4, 2.6, 5.2][i] * k * smooth(t * 6) * (1 + 0.14 * sin(.pi * t))
            let center = CGPoint(x: x + f * k * s * (15 + t * 6 + 3 * sin(t * .pi * 2 + Double(i))), y: y - k * (6 + 28 * t + CGFloat(i) * 2))
            if t < 0.88 {
                oval(c, center, r, r, fill: rgb(0xB6F6FA, 0.4), stroke: rgb(0x3FABA8), width: 0.8 * k, alpha: 0.87)
                oval(c, CGPoint(x: center.x - 0.33 * r, y: center.y - 0.4 * r), r * 0.32, r * 0.17, fill: .white, alpha: 0.95, rotation: -0.47)
            } else {
                puff(c, center, t: (t - 0.88) / 0.12, size: 10 * k * s, color: rgb(0x43ADA0))
            }
        }
    }

    private func sunshower(_ c: GraphicsContext, _ u: Double) {
        stamp(c, shape: cloudShape, pivot: CGPoint(x: cloud.midX, y: cloud.midY), dy: -2.4 * k * pulse(u / 0.8), sx: 1 + 0.035 * pulse(u / 0.65))
        for (i, drop) in drops.enumerated() {
            let t = clamp((u - [2, 5, 1][i] * 0.017) / 0.82)
            guard t > 0, t < 1 else {
                stamp(c, part: drop)
                continue
            }
            let cycle = (t * 2).truncatingRemainder(dividingBy: 1)
            stamp(c, part: drop, dx: -f * 5 * k * cycle * cycle, dy: 19 * k * cycle * cycle, sy: 1 + 0.22 * sin(.pi * cycle),
                  opacity: 1 - smooth((cycle - 0.58) / 0.16))
            if cycle > 0.6 {
                stamp(c, part: drop, dy: -2 * k * (1 - cycle), opacity: smooth((cycle - 0.6) / 0.4))
            }
            ring(c, CGPoint(x: drop.midX - f * 3 * k, y: drop.midY + 10 * k), u: (cycle - 0.6) / 0.4, size: 6 * k, color: rgb(0x478EC6))
        }
    }

    private func passingBreeze(_ c: GraphicsContext, _ u: Double) {
        let t = pulse(u)
        let toward = side == 0 ? f : side
        let drift = lean(dx: 12 * toward * t * k, angle: -0.1 * toward * t, pivotY: cloud.midY)
        stamp(c, pivot: CGPoint(x: cloud.midX, y: cloud.midY), dx: drift.dx, dy: -3 * sin(.pi * 2 * u) * t * k, angle: drift.angle)
        gust(c, u, at: CGPoint(x: cloud.midX, y: cloud.midY), direction: toward)
    }

    private func shootingStar(_ c: GraphicsContext, _ u: Double) {
        stamp(c, dy: -1.4 * k * pulse(u))
        let span = min(58 * k, 64)
        let rise = min(17 * upwardReach, cloud.midY * 0.145)
        var from = cloud.midX - f * span, to = cloud.midX + f * span
        if side != 0 {
            let near = cloud.midX + side * min(span, max(0, clearance(from: cloud.midX) - 8.5 * k))
            if f == side { to = near } else { from = near }
        }
        let position = { (n: Double) in
            CGPoint(x: from + (to - from) * n, y: cloud.midY - rise * (1 + sin(.pi * n)))
        }
        let t = u * 1.25
        for j in 0..<2 {
            for i in 0..<24 {
                let v = t - Double(i) * 0.007 - Double(j) * 0.04
                guard v > 0, v < 1 else { continue }
                let p = position(v)
                oval(c, CGPoint(x: p.x, y: p.y + CGFloat(j) * 4 * k), 1.6 * k, (1.15 - CGFloat(j) * 0.45) * k,
                     fill: j == 0 ? rgb(0xFFB337) : rgb(0xFFFDF3), alpha: (1 - Double(i) / 24) * windowed(v, 0.15))
            }
        }
        for i in 0..<6 {
            let v = 0.1 + Double(i) * 0.15
            let p = position(v)
            spark(c, CGPoint(x: p.x, y: p.y + (i % 2 == 1 ? 6 : -5) * k), radius: 3.6 * k * pulse((t - v) * 4), color: rgb(0xFFFDF1))
        }
        let star = position(t), r = windowed(t, 0.18)
        spark(c, star, radius: 8.5 * k * r, color: rgb(0xF6AC35), spin: t * 1.8)
        spark(c, star, radius: 5.6 * k * r, color: rgb(0xFFF7CC), spin: t * 1.8)
    }

    private func onTheVine(_ c: GraphicsContext, _ u: Double) {
        let sway = 0.36 * sin(u * .pi * 2 * 1.65) * exp(-1.65 * u) * windowed(u, 0.2)
        let pivot = CGPoint(x: x, y: y - h * 0.48)
        stamp(c, pivot: pivot, dy: 1.4 * k * pulse(u), angle: lean(angle: f * sway, pivotY: pivot.y).angle)
    }

    private func ripen(_ c: GraphicsContext, _ u: Double) {
        let a = pulse(u)
        let pivot = CGPoint(x: x, y: y - h * 0.32)
        let sx = stretch(1 + 0.16 * a)
        stamp(c, pivot: pivot, sx: sx, sy: 1 + 0.1 * a)
        var blush = c
        blush.opacity *= a * 0.36
        blush.drawLayer { layer in
            transform(&layer, pivot: pivot, sx: sx, sy: 1 + 0.1 * a)
            layer.clip(to: Path(CGRect(x: body.minX, y: body.minY + h * 0.28, width: w, height: h * 0.72)))
            layer.draw(art, in: frame)
            layer.blendMode = .sourceIn
            let warm = Gradient(stops: [
                .init(color: rgb(0xED2145), location: 0),
                .init(color: rgb(0xFF9151), location: 0.55),
                .init(color: rgb(0xFFDC80), location: 1),
            ])
            layer.fill(Path(body), with: .linearGradient(warm, startPoint: CGPoint(x: x, y: body.minY + h * (u - 0.25)),
                                                          endPoint: CGPoint(x: x, y: body.minY + h * (u + 0.45))))
        }
        spark(c, CGPoint(x: x - w * 0.31, y: y - h * 0.15), radius: 5.3 * k * pulse((u - 0.22) * 2.7), color: rgb(0xFFFCCF))
        spark(c, CGPoint(x: x + w * 0.25, y: y + h * 0.14), radius: 3.7 * k * pulse((u - 0.4) * 2.8), color: rgb(0xFFFCCF))
    }

    private func ladybug(_ c: GraphicsContext, _ u: Double) {
        let press = pulse((u - 0.18) * 3)
        let pivot = CGPoint(x: x, y: y - h * 0.45)
        stamp(c, pivot: pivot, dy: 1.2 * k * press, angle: lean(angle: 0.06 * f * press, pivotY: pivot.y).angle)
        visitor(c, u, bug: true)
    }

    private func inTheBreeze(_ c: GraphicsContext, _ u: Double) {
        let swing = 0.25 * sin(u * .pi * 2 * 1.32) * windowed(u, 0.27) * exp(-0.8 * u)
        let pivot = CGPoint(x: x, y: y + h * 0.48)
        stamp(c, pivot: pivot, angle: lean(angle: swing, pivotY: pivot.y).angle)
        gust(c, u, at: CGPoint(x: x, y: y), direction: 1)
    }

    private func bloom(_ c: GraphicsContext, _ u: Double) {
        let a = windowed((u - 0.06) / 0.91, 0.43)
        guard a > 0 else { return stamp(c) }
        let joint = y + h * 0.03
        let seam = x - f * w * 0.04
        stamp(c, shape: Path(CGRect(x: x - w, y: joint, width: 2 * w, height: h)))
        stamp(c, shape: Path(CGRect(x: x - w, y: joint - h, width: 2 * w, height: h)))
        for side: CGFloat in [-1, 1] {
            var petal = Path()
            petal.move(to: CGPoint(x: seam, y: joint))
            petal.addLine(to: CGPoint(x: seam + side * w * 0.19, y: joint - h * 0.5))
            petal.addLine(to: CGPoint(x: x + side * w, y: joint - h))
            petal.addLine(to: CGPoint(x: x + side * w, y: joint))
            petal.closeSubpath()
            let open = side * a * 0.34
            stamp(c, shape: petal, pivot: CGPoint(x: seam, y: joint), angle: side == self.side ? lean(angle: open, pivotY: joint).angle : open)
        }
        for j in 0..<4 {
            let q = clamp((u - 0.28 - Double(j) * 0.058) * 1.9)
            let center = CGPoint(x: x + (CGFloat(j) - 1.5) * 4 * k * q + 2 * k * sin(q * 6 + Double(j)), y: y - h * 0.32 - 18 * k * q)
            oval(c, center, 1.23 * k, 0.98 * k, fill: rgb(0xFFBA37), stroke: rgb(0xFFF8C5), width: 0.6 * k, alpha: pulse(q))
        }
    }

    private func butterfly(_ c: GraphicsContext, _ u: Double) {
        let pivot = CGPoint(x: x, y: y + h * 0.48)
        stamp(c, pivot: pivot, angle: lean(angle: 0.085 * f * windowed((u - 0.27) / 0.41, 0.38), pivotY: pivot.y).angle)
        visitor(c, u, bug: false)
    }

    private func visitor(_ c: GraphicsContext, _ t: Double, bug: Bool) {
        let a = windowed(t, 0.09)
        guard a > 0 else { return }
        let land = smooth((t - 0.03) / 0.28), leave = smooth((t - 0.66) / 0.34), walk = smooth((t - 0.3) / 0.36)
        let heading: CGFloat = side == 0 ? 1 : side
        var travel = k * (-4 + 11 * walk) + reach * (-64 * (1 - land) + 57 * leave)
        if side != 0, travel > 0 { travel = soft(travel, max(0, clearance(from: x) - 10 * k)) }
        let at = CGPoint(
            x: x + heading * travel,
            y: y - h * 0.44 + k * (-3 + 2 * sin(walk * .pi)) - upwardReach * (26 * (1 - land) + 39 * leave + 5 * sin(.pi * land) + 8 * sin(.pi * leave))
        )
        var c = c
        c.translateBy(x: at.x, y: at.y)
        c.scaleBy(x: heading, y: 1)
        c.scaleBy(x: a * k, y: a * k)
        c.rotate(by: .radians(0.4 * cos(t * .pi * 2) - 0.55 * leave))
        let flying = 1 - windowed((t - 0.3) / 0.37, 0.13)
        let beat = 0.5 + 0.5 * cos(t * .pi * 2 * (bug ? 21 : 11))
        if bug {
            for side: CGFloat in [-1, 1] {
                for j in -1...1 {
                    oval(c, CGPoint(x: CGFloat(j) * 2, y: side * (3.4 + 0.55 * sin(t * 80 + Double(j) * 2))), 0.55, 1.5, fill: rgb(0x442729))
                }
                oval(c, CGPoint(x: -3, y: side * (2 + flying * 2)), 6 * flying, 2.5 * beat, fill: rgb(0xFFFFFA, 0.68), rotation: -side * 0.5)
            }
            oval(c, CGPoint(x: 3.5, y: 0), 2.8, 2.7, fill: rgb(0x31212D))
            oval(c, CGPoint(x: -0.6, y: 0), 5.1, 4.3, fill: rgb(0xF33632), stroke: rgb(0x592329), width: 0.75)
            oval(c, CGPoint(x: -1, y: 0), 4.6, 0.45, fill: rgb(0x48242C))
            for side: CGFloat in [-1, 1] {
                for off: CGFloat in [-2.4, 1] { oval(c, CGPoint(x: off, y: side * 1.97), 0.9, 0.9, fill: rgb(0x422030)) }
            }
            oval(c, CGPoint(x: 1, y: -3), 0.95, 0.45, fill: rgb(0xFFF6CE))
        } else {
            let flap = 0.19 + 0.81 * (beat * flying + (1 - flying) * (0.69 + 0.19 * cos(t * .pi * 4)))
            for side: CGFloat in [-1, 1] {
                var wing = c
                wing.scaleBy(x: side * flap, y: 1)
                oval(wing, CGPoint(x: 4, y: 1), 4, 4.7, fill: rgb(0xEF905E), stroke: rgb(0x995161), width: 0.65, rotation: 0.48)
                oval(wing, CGPoint(x: 5, y: -4), 4.4, 7.6, fill: rgb(0xFFC968), stroke: rgb(0x995161), width: 0.76, rotation: 0.7)
                oval(wing, CGPoint(x: 6, y: -5), 1.4, 2.4, fill: rgb(0xFFF2B5), rotation: 0.7)
                oval(wing, CGPoint(x: 4.8, y: 1.6), 1, 1, fill: rgb(0xFFE5AA))
                line(c, [(0, -3), (0, -5), (side * 2, -6), (side * 2.6, -6.6)], origin: .zero, scale: 1,
                     with: .color(rgb(0x684053)), width: 0.65, alpha: 1)
            }
            oval(c, CGPoint(x: 0, y: -0.4), 1.1, 4.5, fill: rgb(0x67415D))
        }
    }

    private func gust(_ c: GraphicsContext, _ u: Double, at center: CGPoint, direction: CGFloat) {
        let a = windowed(u, 0.25)
        let direction = side == 0 ? direction : side
        let end = side == 0 ? 56 : min(56, clearance(from: center.x) / reach - 30)
        var c = c
        c.translateBy(x: center.x + direction * reach * mix(end - 100, end, u), y: center.y)
        c.scaleBy(x: direction * reach, y: reach)
        let color = GraphicsContext.Shading.color(rgb(0xFFFFFF, 0.75))
        line(c, [(-54, 4), (-24, 5), (-6, -6), (5, -2), (20, 4), (16, 13), (9, 10), (1, 6), (19, -5), (30, -5)],
             origin: .zero, scale: 1, with: color, width: 1.4, alpha: a * 0.9)
        line(c, [(-26, 10), (-15, 11), (-7, 4), (2, 6)], origin: .zero, scale: 1, with: color, width: 0.9, alpha: a * 0.8)
    }

    private func stamp(
        _ context: GraphicsContext, part: CGRect? = nil, shape: Path? = nil, pivot: CGPoint? = nil,
        dx: CGFloat = 0, dy: CGFloat = 0, angle: Double = 0, sx: CGFloat = 1, sy: CGFloat = 1, opacity: Double = 1
    ) {
        let part = part ?? body
        var c = context
        c.opacity *= clamp(opacity)
        transform(&c, pivot: pivot ?? CGPoint(x: part.midX, y: part.midY), dx: dx, dy: dy, angle: angle, sx: sx, sy: sy)
        if let shape { c.clip(to: shape, style: FillStyle(eoFill: true)) }
        c.clip(to: Path(part))
        c.draw(art, in: frame)
    }

    private func transform(
        _ c: inout GraphicsContext, pivot: CGPoint, dx: CGFloat = 0, dy: CGFloat = 0, angle: Double = 0, sx: CGFloat = 1, sy: CGFloat = 1
    ) {
        c.translateBy(x: pivot.x + dx, y: pivot.y + dy)
        c.rotate(by: .radians(angle))
        c.scaleBy(x: sx, y: sy)
        c.translateBy(x: -pivot.x, y: -pivot.y)
    }

    private func ring(_ c: GraphicsContext, _ center: CGPoint, u: Double, size: CGFloat, color: Color) {
        guard u > 0, u < 1 else { return }
        let r = size * (1 - (1 - u) * (1 - u))
        oval(c, center, r, r * 0.21, stroke: color, width: 1.1 * k, alpha: windowed(u, 0.3) * (1 - u * 0.6))
        oval(c, CGPoint(x: center.x, y: center.y + 0.8 * k), r * 0.74, r * 0.14, stroke: .white, width: 0.8 * k, alpha: pulse(u))
    }

    private func puff(_ c: GraphicsContext, _ center: CGPoint, t: Double, size: CGFloat, color: Color) {
        guard t > 0, t < 1 else { return }
        for i in 0..<5 {
            let angle = .pi * 2 * Double(i) / 5 - 0.7
            let r = size * (0.3 + 0.7 * t)
            oval(c, CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle)), 1.25 * k * (1 - t), 0.7 * k * (1 - t),
                 fill: color, alpha: 1 - t, rotation: angle)
        }
    }

    private func spark(_ c: GraphicsContext, _ center: CGPoint, radius r: CGFloat, color: Color, spin: Double = 0) {
        guard r >= 0.01 else { return }
        var path = Path()
        path.move(to: CGPoint(x: 0, y: -r))
        for i in 0..<4 {
            let turn = CGAffineTransform(rotationAngle: .pi / 2 * Double(i))
            path.addQuadCurve(to: CGPoint(x: r, y: 0).applying(turn), control: CGPoint(x: 0.14 * r, y: -0.12 * r).applying(turn))
        }
        c.fill(path.applying(CGAffineTransform(rotationAngle: spin).concatenating(CGAffineTransform(translationX: center.x, y: center.y))),
               with: .color(color))
    }

    private func oval(
        _ c: GraphicsContext, _ center: CGPoint, _ rx: CGFloat, _ ry: CGFloat,
        fill: Color? = nil, stroke: Color? = nil, width: CGFloat = 1, alpha: Double = 1, rotation: Double = 0
    ) {
        guard rx > 0, ry > 0, alpha > 0 else { return }
        var c = c
        c.opacity *= clamp(alpha)
        let path = Path(ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry))
            .applying(CGAffineTransform(rotationAngle: rotation).concatenating(CGAffineTransform(translationX: center.x, y: center.y)))
        if let fill { c.fill(path, with: .color(fill)) }
        if let stroke { c.stroke(path, with: .color(stroke), lineWidth: width) }
    }

    private func line(
        _ c: GraphicsContext, _ points: [(CGFloat, CGFloat)], origin: CGPoint, scale: CGFloat? = nil,
        with shading: GraphicsContext.Shading, width: CGFloat, alpha: Double
    ) {
        let s = scale ?? k
        let p = points.map { CGPoint(x: origin.x + $0.0 * s, y: origin.y + $0.1 * s) }
        var path = Path()
        path.move(to: p[0])
        for i in stride(from: 1, to: p.count, by: 3) {
            path.addCurve(to: p[i + 2], control1: p[i], control2: p[i + 1])
        }
        var c = c
        c.opacity *= clamp(alpha)
        c.stroke(path, with: shading, style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

private func clamp(_ v: Double) -> Double { min(1, max(v, 0)) }
private func smooth(_ t: Double) -> Double { clamp(t) * clamp(t) * (3 - 2 * clamp(t)) }
private func pulse(_ t: Double) -> Double { pow(sin(.pi * clamp(t)), 2) }
private func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
private func soft(_ a: CGFloat, _ limit: CGFloat) -> CGFloat {
    guard limit > 0 else { return 0 }
    let knee = limit / 2
    return a <= knee ? a : knee + knee * tanh((a - knee) / knee)
}
private func windowed(_ t: Double, _ r: Double = 0.18) -> Double { smooth(t / r) * smooth((1 - t) / r) }

private func rgb(_ hex: UInt32, _ alpha: Double = 1) -> Color {
    Color(rgb: hex).opacity(alpha)
}
