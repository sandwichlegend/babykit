import BabylogCore
import SwiftUI

struct OutfitPrintLayout: Equatable {
    struct Motif: Equatable {
        let frame: CGRect
        let body: CGRect
        let facingRight: Bool
        let isHeader: Bool
        let avatarBand: ClosedRange<CGFloat>?

        func distance(to other: Motif) -> CGFloat {
            hypot(body.midX - other.body.midX, body.midY - other.body.midY)
        }
    }

    struct HeaderHalf: Equatable {
        let frame: CGRect
        let leading: Bool

        var clip: CGRect {
            frame.divided(atDistance: frame.width / 2, from: leading ? .minXEdge : .maxXEdge).slice
        }
    }

    let size: CGSize
    let outfit: Outfit
    let placement: OutfitPlacement
    let scene: OutfitScene
    var babyCount = 1
    var window = WindowLayout.phone
    var covered: [CGRect] = []
    var sharedCanvas = false
    private static let tileSize = CGSize(width: 158, height: 126)
    private static let pickerBottom: CGFloat = 116
    private static let visitorRise: CGFloat = 54

    private var sheet: Bool { scene == .settings || scene == .editor }
    private var avatarBand: ClosedRange<CGFloat>? {
        guard !sheet, !window.usesSideRail else { return nil }
        let center = size.width / 2
        let radius = BabyHeaderMetrics.barControlSize / 2 + BabyHeaderMetrics.trackOverhang(for: babyCount)
        return (center - radius)...(center + radius)
    }

    private var columns: [CGRect] {
        let copies = max(1, Int((size.width / 390).rounded()))
        let stride = size.width / CGFloat(copies)
        let needsHalfStep = avatarBand != nil && copies.isMultiple(of: 2)
        let origin = needsHalfStep ? -stride / 2 : 0
        var columns: [CGRect] = []
        for i in 0..<(needsHalfStep ? copies + 1 : copies) {
            columns.append(CGRect(x: origin + CGFloat(i) * stride, y: 0, width: stride, height: 0))
        }
        return columns
    }

    var headers: [HeaderHalf] {
        guard placement != .gradientColor else { return [] }
        return columns.flatMap { column in
            let width = min(460, column.width)
            let height = width * 125 / 390
            let y = sheet ? -width * 0.12 : min(0, max(-width * 0.1, size.height * 0.12 - height * 0.8))
            let frame = CGRect(x: column.midX - width / 2, y: y, width: width, height: height)
            return [true, false].map { leading in
                var art = frame
                if let band = avatarBand, band.contains(column.midX) {
                    // The innermost petals in the 390pt artwork end at x=165 and start at x=247.
                    let available = leading ? band.lowerBound - frame.minX : frame.maxX - band.upperBound
                    let scale = min(width / 390, max(0, available - 4) / (leading ? 165 : 143))
                    art.size = CGSize(width: 390 * scale, height: 125 * scale)
                    art.origin.x = leading ? frame.minX : frame.maxX - art.width
                    art.origin.y = frame.minY + (frame.height - art.height) * 0.65
                }
                return HeaderHalf(frame: art, leading: leading)
            }
        }
    }

    var tileTop: CGFloat {
        let bottom = headers.map(\.frame.maxY).max() ?? 0
        return avatarBand == nil ? bottom : max(Self.pickerBottom, bottom)
    }

    var fadeHeight: CGFloat {
        guard placement == .gradientPrint || scene == .growth else { return size.height }
        let bottom = headers.map { $0.frame.minY + $0.frame.height * 0.83 }.max() ?? 0
        return max(size.height, bottom / 0.12)
    }

    func isExposed(_ body: CGRect) -> Bool {
        covered.allSatisfy { body.intersection($0).isEmpty }
    }

    func allowsSolo(at body: CGRect) -> Bool {
        body.midX >= 65 && body.midX <= size.width - 65
    }

    var motifs: [Motif] {
        guard placement != .gradientColor, size.width > 0, size.height > 0 else { return [] }
        let bounds = CGRect(origin: .zero, size: size)
        var candidates: [Motif] = []
        func add(_ frame: CGRect, crop: CGRect, leading: Bool, header: Bool) {
            let scale = header ? frame.width / 390 : 1
            let body = crop.applying(CGAffineTransform(scaleX: scale, y: scale)).offsetBy(dx: frame.minX, dy: frame.minY)
            guard bounds.contains(body.insetBy(dx: -6, dy: -6)),
                  body.midX >= 11, body.midX <= size.width - 11 else { return }
            let band = body.minY < Self.pickerBottom + Self.visitorRise ? avatarBand : nil
            if let band, band.overlaps(body.minX...body.maxX) { return }
            candidates.append(Motif(frame: frame, body: body, facingRight: leading, isHeader: header, avatarBand: band))
        }
        let crops = outfit.motifBounds(header: true)
        for half in headers {
            add(half.frame, crop: crops[half.leading ? 0 : 1], leading: half.leading, header: true)
        }
        if placement == .fullPrint && scene != .growth {
            let tile = Self.tileSize
            let crops = outfit.motifBounds(header: false)
            for y in stride(from: tileTop, to: size.height, by: tile.height) {
                for x in stride(from: CGFloat.zero, to: size.width, by: tile.width) {
                    let frame = CGRect(origin: CGPoint(x: x, y: y), size: tile)
                    for (index, crop) in crops.enumerated() {
                        add(frame, crop: crop, leading: index == 0, header: false)
                    }
                }
            }
        }
        return candidates
    }

    func targets(for motion: OutfitMotion) -> [Motif] {
        guard outfit == motion.outfit else { return [] }
        var candidates = motifs.filter { motif in
            isExposed(motif.body) && (!motion.effect.solo || allowsSolo(at: motif.body))
        }
        let headerCount = candidates.prefix(while: \.isHeader).count
        let leadCount = motion.isOpening && headerCount > 0 ? headerCount : candidates.count
        var selected: [Motif] = []
        for choice in motion.choices where !candidates.isEmpty {
            if let first = selected.first {
                let nearby = candidates.filter { $0.distance(to: first) < 250 }
                if !nearby.isEmpty { candidates = nearby }
            }
            let eligibleCount = selected.isEmpty ? leadCount : candidates.count
            selected.append(candidates.remove(at: choice % eligibleCount))
        }
        return selected
    }
}

private extension Outfit {
    // Bounds in the catalog's 390 × 125 header and 158 × 126 tile. The ducks' waterlines stay in the print.
    func motifBounds(header: Bool) -> [CGRect] {
        switch (self, header) {
        case (.duck, true): [CGRect(x: 116, y: 68, width: 37, height: 30), CGRect(x: 266, y: 61, width: 35, height: 29)]
        case (.duck, false): [CGRect(x: 37, y: 14, width: 29, height: 24), CGRect(x: 117, y: 73, width: 28, height: 24)]
        case (.cloud, true): [CGRect(x: 112, y: 69, width: 46, height: 32), CGRect(x: 261, y: 63, width: 44, height: 31)]
        case (.cloud, false): [CGRect(x: 33, y: 15, width: 38, height: 26), CGRect(x: 112, y: 74, width: 37, height: 26)]
        case (.berry, true): [CGRect(x: 120, y: 65, width: 28, height: 35), CGRect(x: 272, y: 59, width: 26, height: 33)]
        case (.berry, false): [CGRect(x: 39, y: 12, width: 23, height: 28), CGRect(x: 121, y: 71, width: 22, height: 27)]
        case (.tulip, true): [CGRect(x: 122, y: 63, width: 24, height: 40), CGRect(x: 273, y: 58, width: 24, height: 37)]
        case (.tulip, false): [CGRect(x: 40, y: 11, width: 21, height: 31), CGRect(x: 121, y: 70, width: 22, height: 31)]
        }
    }
}
