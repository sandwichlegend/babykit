import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

func fail(_ message: String) -> Never {
    fputs("Lock Screen At a glance: \(message)\n", stderr)
    exit(1)
}

func image(at path: String) -> CGImage {
    let url = URL(fileURLWithPath: path)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          CGImageSourceGetType(source) as String? == UTType.png.identifier,
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fail("Cannot read PNG at \(path).")
    }
    return image
}

func encode(_ image: CGImage) -> Data {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
        fail("Cannot create PNG encoder.")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("Cannot encode widget crop.") }
    return data as Data
}

func readRows(_ image: CGImage) throws -> [String] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    try VNImageRequestHandler(cgImage: image).perform([request])

    // Vision measures from the bottom. The three row centers on the placed
    // widget are near 0.71, 0.48 and 0.26.
    var rows = [[String]](repeating: [], count: 3)
    for observation in (request.results ?? []).sorted(by: { $0.boundingBox.minX < $1.boundingBox.minX }) {
        guard let candidate = observation.topCandidates(1).first, candidate.confidence >= 0.30 else { continue }
        let y = observation.boundingBox.midY
        rows[y >= 0.60 ? 0 : y >= 0.36 ? 1 : 2].append(candidate.string)
    }
    return rows.map { $0.joined(separator: " ") }
}

func validate(_ crop: CGImage, bytes: Int) throws {
    let aspect = Double(crop.width) / Double(crop.height)
    guard (160...500).contains(crop.width), (72...260).contains(crop.height),
          (1.4...4).contains(aspect), bytes <= 256 * 1024 else {
        fail("Dimensions are \(crop.width)x\(crop.height) (\(bytes) bytes). Use --extract to save only the widget.")
    }

    let rows = try readRows(crop)
    for (index, row) in rows.enumerated() {
        print("  Row \(index + 1): \(row.isEmpty ? "(blank)" : row)")
    }
    // Vision sometimes reads 0m as Om or 1h as Ih. Times change during capture.
    let elapsed = #"(?:^|\s)(?:[0-9oil]{1,2}[dhm]\s*){1,2}ago\b"#
    let checks = [
        ("Feed", elapsed + #".*\bnext\s+[lri1]\b"#),
        ("Diaper", #"^(?!.*\b(?:w[o0]ke|next)\b).*"# + elapsed),
        ("Sleep", #"\bw[o0]ke"# + elapsed),
    ]
    for (row, (label, pattern)) in zip(rows, checks) {
        guard row.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil else {
            fail("Expected a visible \(label) time. Capture all three default rows with the English week seed.")
        }
    }
}

func extract(_ args: [String]) throws {
    guard args.count >= 2 else { fail("Use --extract <screenshot.png> [--rect x,y,w,h] [--output crop.png].") }
    var output = args[0]
    let screenshot = image(at: args[1])
    // Left widget on the verification simulator, in top-left pixels at 2x.
    var rect = CGRect(x: 60, y: 1362, width: 324, height: 144)
    var options = args.dropFirst(2)
    while let option = options.popFirst() {
        guard let value = options.popFirst() else { fail("Missing value for \(option).") }
        switch option {
        case "--output": output = value
        case "--rect":
            let fields = value.components(separatedBy: ",")
            let numbers = fields.compactMap { Int($0) }
            guard fields.count == 4, numbers.count == 4, numbers[2] > 0, numbers[3] > 0 else {
                fail("Use --rect x,y,width,height with positive width and height.")
            }
            rect = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
        default: fail("Unknown option \(option).")
        }
    }
    let bounds = CGRect(x: 0, y: 0, width: screenshot.width, height: screenshot.height)
    guard bounds.contains(rect), let crop = screenshot.cropping(to: rect) else {
        fail("Crop is outside the screenshot. Pass --rect x,y,width,height in pixels from the top left.")
    }
    let png = encode(crop)
    try validate(crop, bytes: png.count)
    try png.write(to: URL(fileURLWithPath: output), options: .atomic)
    print("Saved \(output)")
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    switch args.first {
    case "--validate" where args.count == 2:
        let url = URL(fileURLWithPath: args[1])
        let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        try validate(image(at: args[1]), bytes: bytes ?? 0)
        print("OK: \(args[1])")
    case "--extract":
        try extract(Array(args.dropFirst()))
    default: fail("Use scripts/check-lock-screen-glance.sh --help.")
    }
} catch {
    fail(error.localizedDescription)
}
