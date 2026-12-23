#!/usr/bin/env swift
// Paints the app icon's cotton onesies as transparent 1024 px PNGs, one garment per file, no shadow or background.
//
//     swift scripts/app-icon-cotton.swift <outputDirectory> <shape> <hex> <motif> [<shape> <hex> <motif> ...]
//
// Use a key from shapes, a fabric colour in RRGGBB and a Motif. Writes <outputDirectory>/<shape>-<hex>-<motif>.png.
// The shading is the approved cotton study (rounded outline, thin seams, size 1) drawn at twice its 512 px size.
import AppKit

let n = 1024, k = 2  // Lighting and rib spacing use a 512 px grid.

/// An SVG path of absolute M L H Q C Z commands; `mirrored` adds its reflection across the centre line.
func path(_ d: String, mirrored: Bool = false) -> CGPath {
    let p = CGMutablePath()
    let tokens = d.matches(of: #/[A-Z]|-?[\d.]+/#).map { String($0.output) }
    var i = 0, command = "M"
    func number() -> CGFloat { defer { i += 1 }; return CGFloat(Double(tokens[i])!) }
    func point() -> CGPoint { CGPoint(x: number(), y: number()) }
    while i < tokens.count {
        if tokens[i].first!.isLetter { command = tokens[i]; i += 1 }
        switch command {
        case "M": p.move(to: point()); command = "L"
        case "L": p.addLine(to: point())
        case "H": p.addLine(to: CGPoint(x: number(), y: p.currentPoint.y))
        case "Q": let c = point(); p.addQuadCurve(to: point(), control: c)
        case "C": let c1 = point(), c2 = point(); p.addCurve(to: point(), control1: c1, control2: c2)
        case "Z": p.closeSubpath(); command = ""
        default: preconditionFailure("Unsupported path command in \(d)")
        }
    }
    if mirrored { p.addPath(p.copy()!, transform: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1024, ty: 0)) }
    return p
}

/// A garment in the study's 1024-unit drawing space. Long shapes are drawn as their right half.
struct Shape {
    var outline: CGPath, neck: CGPath, seams: CGPath, snaps: [CGPoint]
    var motifTransform = CGAffineTransform(translationX: 512, y: 505)
}

/// The sleepers share a torso and sleeves. Each leg runs from the hip to the inseam.
func longOnesie(legs: String, hems: String) -> Shape {
    let top = "M512 305 Q545 305 578 270 C602 262 624 276 636 294 L752 500 L717 520 L646 393 Q626 358 626 398 L626 600 "
    return Shape(
        outline: path(top + legs + " L548 664 Q536 633 512 633 Z", mirrored: true),
        neck: path("M512 307.5 Q548 307.5 584 268", mirrored: true),
        seams: path("M566 292 Q614 306 630 372 M752 472 Q725 493 693 506 " + hems, mirrored: true),
        snaps: stride(from: 345, through: 595, by: 50).map { CGPoint(x: 512, y: $0) },
        motifTransform: CGAffineTransform(a: 0.37, b: 0, c: 0, d: 0.37, tx: 578, ty: 452))
}

let shapes = [
    "bodysuit": Shape(
        outline: path(
            "M436 270 Q512 344 588 270 C625 265 696 309 731 345 Q746 360 733 390 L714 425 Q703 444 678 434 L654 423 C649 520 686 654 654 684 Q598 724 586 786 Q581 812 553 812 H471 Q443 812 438 786 Q426 724 370 684 C338 654 375 520 370 423 L346 434 Q321 444 310 425 L291 390 Q278 360 293 345 C328 309 399 265 436 270 Z"
        ),
        neck: path("M430 268 Q512 351 594 268"),
        seams: path("M454 292 Q392 315 363 417 M570 292 Q632 315 661 417 M306 341 Q314 389 350 440 M718 341 Q710 389 674 440"),
        snaps: [477, 512, 547].map { CGPoint(x: $0, y: 794) }),
    "footie": longOnesie(
        legs: "L609.15 750 C608 761 612 771 612 787 Q612 812 586 812 Q563 812 563 790 L557.81 750",
        hems: "M546 754 Q585 760 624 750"),
    "footie-wide": longOnesie(
        legs: "L604 724 C604 744 634 752 634 784 Q634 812 600 812 L580 812 Q556 812 556 790",
        hems: "M540 744 Q580 750 620 738"),
    "footie-tapered": longOnesie(
        legs: "L596 728 C596 751 612 760 612 787 Q612 812 586 812 Q563 812 563 790",
        hems: "M544 744 Q580 750 615 740"),
    "cuffed": longOnesie(
        legs: "L606 778 L600 786 L600 812 L566 812 L566 786 L561 778",
        hems: "M550 790 Q583 794 616 790"),
]

/// Centre the garment and flip the drawing coordinates so y increases downwards.
func place(_ g: CGContext) {
    g.translateBy(x: 0, y: CGFloat(n)); g.scaleBy(x: 1, y: -1)
    g.translateBy(x: 512, y: 512); g.scaleBy(x: 1.4, y: 1.4); g.translateBy(x: -512, y: -544)
}

func coverageCanvas() -> CGContext {
    let g = CGContext(
        data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    place(g)
    g.setFillColor(gray: 1, alpha: 1); g.setStrokeColor(gray: 1, alpha: 1)
    g.setLineJoin(.round); g.setLineCap(.round)
    return g
}

func coverage(_ g: CGContext) -> [Float] {
    let bytes = UnsafeBufferPointer(start: g.data!.assumingMemoryBound(to: UInt8.self), count: n * n)
    return withExtendedLifetime(g) { bytes.map { Float($0) / 255 } }
}

func coverage(_ draw: (CGContext) -> Void) -> [Float] {
    let g = coverageCanvas()
    draw(g)
    return coverage(g)
}

enum Motif: String { case plain, sun, moon }

struct Applique { var colour: [UInt8], patch: [Float], thread: [Float] }

func sew(_ motif: Motif, at motifTransform: CGAffineTransform) -> Applique? {
    if motif == .plain { return nil }
    let colour = CGContext(
        data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 4 * n,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    place(colour)
    colour.setLineJoin(.round); colour.setLineCap(.round)
    let patch = coverageCanvas(), thread = coverageCanvas()
    for g in [colour, patch, thread] { g.concatenate(motifTransform) }
    func ink(_ rgb: Int) {
        let c = CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
        colour.setFillColor(c); colour.setStrokeColor(c)
    }
    func cloth(_ p: CGPath, _ rgb: Int) { ink(rgb); for g in [colour, patch] { g.addPath(p); g.fillPath() } }
    func satin(_ p: CGPath, _ rgb: Int) { ink(rgb); for g in [colour, thread] { g.addPath(p); g.fillPath() } }
    func stitch(_ p: CGPath, _ width: CGFloat, _ rgb: Int) {
        ink(rgb); for g in [colour, thread] { g.setLineWidth(width); g.addPath(p); g.strokePath() }
    }
    func whipstitch(_ p: CGPath, _ rgb: Int) {
        for g in [colour, thread] { g.saveGState(); g.setLineCap(.butt); g.setLineDash(phase: 0, lengths: [3.2, 7]) }
        stitch(p, 10, rgb)
        for g in [colour, thread] { g.restoreGState() }
    }
    func dot(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ rgb: Int) {
        satin(CGPath(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), transform: nil), rgb)
    }
    switch motif {
    case .plain: break
    case .sun:
        for j in 0..<12 {
            let ray = CGMutablePath()
            ray.addPath(path("M0 -93 L0 -115"), transform: CGAffineTransform(rotationAngle: CGFloat(j) * .pi / 6))
            stitch(ray, 15, 0xF7A52C)
        }
        let disc = CGPath(ellipseIn: CGRect(x: -75, y: -76, width: 150, height: 150), transform: nil)
        cloth(disc, 0xFFC447)
        whipstitch(disc, 0xE7972C)
        for side: CGFloat in [-1, 1] {
            dot(side * 28, -5, 11, 17, 0x62351E)
            dot(side * 43, 11, 21, 13, 0xF18A48)
        }
        stitch(path("M-14 14 C-9 28 9 28 14 14"), 6, 0x713C20)
    case .moon:
        let moon = path("M6 -103 C-60 -110 -107 -56 -105 2 C-103 60 -58 106 2 106 C49 106 88 77 103 37 Q106 27 96 30 C28 58 -32 -17 10 -93 Q15 -102 6 -103Z")
        let lifted = CGMutablePath()
        lifted.addPath(moon, transform: CGAffineTransform(translationX: -2, y: -4))
        cloth(lifted, 0x7386CF)
        whipstitch(lifted, 0x5669AE)
        stitch(path("M-81 9 Q-72 21 -63 9 M-44 9 Q-35 21 -26 9"), 5, 0x252756)
        dot(-82, 27, 17, 11, 0xF4A7A4)
        dot(-23, 27, 17, 11, 0xF4A7A4)
        stitch(path("M-63 30 Q-53 42 -43 30"), 5, 0x252756)
        let star = path("M-4 -29 Q0 -40 4 -29 Q9 -8 26 -4 Q37 0 26 4 Q9 8 4 29 Q0 40 -4 29 Q-9 8 -26 4 Q-37 0 -26 -4 Q-9 -8 -4 -29Z")
        for (x, y, scale): (CGFloat, CGFloat, CGFloat) in [(51, -43, 1), (97, -86, 0.46)] {
            let placed = CGMutablePath()
            placed.addPath(star, transform: CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: x, ty: y))
            satin(placed, 0xFFBE3A)
            stitch(placed, 3, 0xDB8B26)
        }
    }
    let pixels = UnsafeBufferPointer(start: colour.data!.assumingMemoryBound(to: UInt8.self), count: 4 * n * n)
    let rgba = withExtendedLifetime(colour) { Array(pixels) }
    return Applique(colour: rgba, patch: coverage(patch), thread: coverage(thread))
}

/// Three box blurs approximate a Gaussian with zero outside the image.
func blur(_ source: [Float], _ r: Int, size: Int) -> [Float] {
    var a = source, b = [Float](repeating: 0, count: a.count), c = b
    let width = Float(2 * r + 1)
    for _ in 0..<3 {
        for y in stride(from: 0, to: a.count, by: size) {
            var t: Float = 0
            for x in -r..<size {
                if x + r < size { t += a[y + x + r] }
                if x > r { t -= a[y + x - r - 1] }
                if x >= 0 { b[y + x] = t / width }
            }
        }
        for x in 0..<size {
            var t: Float = 0
            for y in -r..<size {
                if y + r < size { t += b[x + (y + r) * size] }
                if y > r { t -= b[x + (y - r - 1) * size] }
                if y >= 0 { c[x + y * size] = t / width }
            }
        }
        a = c
    }
    return c
}

let grain: [Float] = {
    var seed: UInt32 = 523
    let fleck = (0..<n * n).map { _ in
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Float(Double(seed) / 4_294_967_296 - 0.5)
    }
    let nap = blur(fleck, 1, size: n), tuft = blur(fleck, 5, size: n)
    return fleck.indices.map { 9 * fleck[$0] + 22 * nap[$0] + 48 * tuft[$0] }
}()

func render(_ shape: Shape, fabric: [Float], motif: Motif) -> CGImage {
    let mask = coverage { g in
        g.addPath(shape.outline); g.fillPath(); g.setLineWidth(44); g.addPath(shape.outline); g.strokePath()
    }
    let seam = coverage { g in
        g.setLineWidth(12); g.addPath(shape.neck); g.strokePath()
        g.setLineWidth(7); g.addPath(shape.seams); g.strokePath()
    }
    let wide = blur(mask, 14 * k, size: n), edge = blur(mask, 4 * k, size: n), rim = blur(mask, k, size: n), soft = blur(seam, 2 * k, size: n)
    let art = sew(motif, at: shape.motifTransform)
    let puff = art.map { blur($0.patch, 4 * k, size: n) } ?? [], pull = art.map { blur($0.thread, 2 * k, size: n) } ?? []
    let twist = art.map { blur($0.thread, 1, size: n) } ?? []
    let image = CGContext(
        data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 4 * n,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let pixels = image.data!.assumingMemoryBound(to: UInt8.self)
    let across = k, down = k * n  // one study pixel to the right and down
    let shadeTint: [Float] = [0.78, 0.73, 0.63], seamTint: [Float] = [1, 0.73, 0.36]
    for i in 0..<n * n where mask[i] > 0 {
        let x = Float(i % n) / Float(k), y = Float(i / n) / Float(k)
        let light =
            ((wide[i + across] - wide[i - across]) * 0.55 + wide[i + down] - wide[i - down]) * 295
            + (edge[i + across] - edge[i - across] + edge[i + down] - edge[i - down]) * 48
        let fall = (1 - wide[i]) * 108 + (1 - edge[i]) * 65
        let shade = max(0, fall - light) + hypot((x - 226) * 0.052, (y - 186) * 0.06)
        let detail = 28 * seam[i] + 12 * soft[i] + (soft[i + down] - soft[i - down] + 0.4 * (soft[i + across] - soft[i - across])) * 55
        let shine = 46 * (1 - rim[i]) + max(0, light) * 0.21
        var opacity: Float = 0, rib: Float = 0, relief: Float = 0
        if let art {
            opacity = Float(art.colour[4 * i + 3]) / 255
            let thread = art.thread[i], patch = art.patch[i]
            let phase = x * 0.52 + 0.25 * sin(y * 0.053 + x * 0.12)
            let cord = sin(phase)
            let column = cos(phase * 4)
            let row = y * 2.1 + 1.2 * sin(x * 0.22 + y * 0.09) + grain[i] * 0.085
            let knit = 7 * sin(row + 1.8 * column) + 4 * column
            rib = (5 * cord - 9 * max(0, -cord) + knit) * (1 - 0.6 * thread)
            let dome = ((puff[i + across] - puff[i - across]) * 0.55 + puff[i + down] - puff[i - down]) * 70 + 12 * (puff[i] - 1)
            let threadHighlight = (twist[i + across] - twist[i - across] + twist[i + down] - twist[i - down]) * 21
            let dimple = (pull[i + across] - pull[i - across] + pull[i + down] - pull[i - down]) * 22 - 20 * pull[i] * (1 - thread)
            relief = dome * patch * (1 - thread) + threadHighlight + dimple + 9 * thread * sin((x - y) * 1.9)
        }
        for z in 0..<3 {
            let ink = Float(art?.colour[4 * i + z] ?? 0)
            let cloth = fabric[z] * (1 - opacity) + ink + rib
            let tone = relief < 0 ? relief * shadeTint[z] : relief
            let lit: Float = cloth + tone - shade * shadeTint[z] - detail * seamTint[z] + shine + grain[i]
            let value = max(0, min(255, lit.rounded()))
            pixels[4 * i + z] = UInt8((value * mask[i]).rounded())
        }
        pixels[4 * i + 3] = UInt8((mask[i] * 255).rounded())
    }
    place(image)
    let snap = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1),
            CGColor(srgbRed: 0xEB / 255, green: 0xF6 / 255, blue: 1, alpha: 1),
            CGColor(srgbRed: 0x93 / 255, green: 0xB2 / 255, blue: 0xD1 / 255, alpha: 1),
        ] as CFArray, locations: [0, 0.54, 1])!
    for c in shape.snaps {
        image.saveGState()
        image.setShadow(
            offset: CGSize(width: 0, height: -1.6 * Double(k)), blur: 2 * CGFloat(k),
            color: CGColor(srgbRed: 0x1D / 255, green: 0x49 / 255, blue: 0x7B / 255, alpha: 0x88 / 255))
        image.beginTransparencyLayer(auxiliaryInfo: nil)
        image.addEllipse(in: CGRect(x: c.x - 11, y: c.y - 11, width: 22, height: 22)); image.clip()
        image.drawRadialGradient(
            snap, startCenter: CGPoint(x: c.x - 4, y: c.y - 6), startRadius: 1, endCenter: c, endRadius: 11,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        image.endTransparencyLayer()
        image.restoreGState()
    }
    return image.makeImage()!
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 4, arguments.count % 3 == 1 else {
    fputs("usage: swift scripts/app-icon-cotton.swift <outputDirectory> <shape> <hex> <motif> [<shape> <hex> <motif> ...]\n", stderr); exit(2)
}
let folder = URL(fileURLWithPath: arguments[0], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for triple in stride(from: 1, to: arguments.count, by: 3) {
    let name = arguments[triple], hex = arguments[triple + 1]
    guard let shape = shapes[name], hex.wholeMatch(of: #/[0-9A-F]{6}/#) != nil, let rgb = UInt32(hex, radix: 16),
        let motif = Motif(rawValue: arguments[triple + 2])
    else {
        fputs("unknown shape '\(name)', colour '\(hex)' or motif '\(arguments[triple + 2])': shapes are \(shapes.keys.sorted().joined(separator: ", ")), colours RRGGBB, motifs plain, sun, moon\n", stderr); exit(2)
    }
    let fabric = [16, 8, 0].map { Float((rgb >> $0) & 0xFF) }
    let url = folder.appendingPathComponent("\(name)-\(hex)-\(motif).png")
    let file = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(file, render(shape, fabric: fabric, motif: motif), nil)
    guard CGImageDestinationFinalize(file) else { fputs("could not write \(url.path)\n", stderr); exit(1) }
}
