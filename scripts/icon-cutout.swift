#!/usr/bin/env swift
import AppKit
import CoreImage
import Foundation
import Vision

struct Options {
    var inputPath: String
    var outputPath: String
    var size: Int = 512
    var padding: CGFloat = 0.08
    var imagesetPath: String?
}

func usage() -> Never {
    fputs("""
    Usage: icon-cutout.swift <input-image> <output.png> [--size 512] [--pad 0.08] [--imageset path/to/Name.imageset]

    Extracts a clean transparent foreground cutout from a studio 3D icon render using
    Apple Vision (VNGenerateForegroundInstanceMaskRequest), trims to the tight non-transparent
    bounds, and centers it in a square transparent PNG with uniform optical padding.
    """, stderr)
    exit(2)
}

func parseArgs() -> Options {
    let args = Array(CommandLine.arguments.dropFirst())
    guard args.count >= 2 else { usage() }
    var opts = Options(inputPath: args[0], outputPath: args[1])
    var i = 2
    while i < args.count {
        switch args[i] {
        case "--size":
            guard i + 1 < args.count, let v = Int(args[i + 1]), v >= 32 else { usage() }
            opts.size = v
            i += 2
        case "--pad":
            guard i + 1 < args.count, let v = Double(args[i + 1]), v >= 0, v < 0.4 else { usage() }
            opts.padding = CGFloat(v)
            i += 2
        case "--imageset":
            guard i + 1 < args.count else { usage() }
            opts.imagesetPath = args[i + 1]
            i += 2
        default:
            usage()
        }
    }
    return opts
}

func renderCentered(_ cropped: CGImage, targetSize: Int, padding: CGFloat) throws -> Data {
    guard let outRep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: targetSize,
        pixelsHigh: targetSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "icon-cutout", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to create bitmap rep"])
    }

    NSGraphicsContext.saveGraphicsState()
    guard let nsCtx = NSGraphicsContext(bitmapImageRep: outRep) else {
        NSGraphicsContext.restoreGraphicsState()
        throw NSError(domain: "icon-cutout", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to create graphics context"])
    }
    nsCtx.imageInterpolation = .high
    NSGraphicsContext.current = nsCtx

    let pad = CGFloat(targetSize) * padding
    let avail = CGFloat(targetSize) - pad * 2
    let srcSize = CGSize(width: cropped.width, height: cropped.height)
    let scale = min(avail / srcSize.width, avail / srcSize.height)
    let drawW = srcSize.width * scale
    let drawH = srcSize.height * scale
    let dest = CGRect(
        x: (CGFloat(targetSize) - drawW) / 2,
        y: (CGFloat(targetSize) - drawH) / 2,
        width: drawW,
        height: drawH
    )
    NSImage(cgImage: cropped, size: srcSize).draw(in: dest)
    NSGraphicsContext.restoreGraphicsState()

    guard let png = outRep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "icon-cutout", code: 5, userInfo: [NSLocalizedDescriptionKey: "PNG encoding failed"])
    }
    return png
}

func run(_ opts: Options) throws {
    let inputURL = URL(fileURLWithPath: opts.inputPath)
    guard let ciInput = CIImage(contentsOf: inputURL) else {
        throw NSError(domain: "icon-cutout", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot load image at \(opts.inputPath)"])
    }

    let handler = VNImageRequestHandler(ciImage: ciInput, options: [:])
    let request = VNGenerateForegroundInstanceMaskRequest()
    try handler.perform([request])
    guard let observation = request.results?.first else {
        throw NSError(domain: "icon-cutout", code: 2, userInfo: [NSLocalizedDescriptionKey: "Vision found no foreground subject in \(opts.inputPath)"])
    }

    let maskBuffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
    let maskImage = CIImage(cvPixelBuffer: maskBuffer)

    let clear = CIImage(color: .clear).cropped(to: ciInput.extent)
    guard let blend = CIFilter(name: "CIBlendWithMask") else {
        throw NSError(domain: "icon-cutout", code: 6, userInfo: [NSLocalizedDescriptionKey: "CIBlendWithMask unavailable"])
    }
    blend.setValue(ciInput, forKey: kCIInputImageKey)
    blend.setValue(clear, forKey: kCIInputBackgroundImageKey)
    blend.setValue(maskImage, forKey: kCIInputMaskImageKey)
    guard let masked = blend.outputImage else {
        throw NSError(domain: "icon-cutout", code: 7, userInfo: [NSLocalizedDescriptionKey: "Mask compositing failed"])
    }

    let ciContext = CIContext()
    guard let cgFull = ciContext.createCGImage(masked, from: masked.extent) else {
        throw NSError(domain: "icon-cutout", code: 8, userInfo: [NSLocalizedDescriptionKey: "CGImage render failed"])
    }

    // Tight non-transparent bounding box (alpha > 0.06 ignores stray sub-pixel fringes)
    let w = cgFull.width
    let h = cgFull.height
    let rep = NSBitmapImageRep(cgImage: cgFull)
    var minX = w, minY = h, maxX = 0, maxY = 0
    for y in 0..<h {
        for x in 0..<w {
            if let c = rep.colorAt(x: x, y: y), c.alphaComponent > 0.06 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }
    guard maxX >= minX, maxY >= minY else {
        throw NSError(domain: "icon-cutout", code: 9, userInfo: [NSLocalizedDescriptionKey: "Foreground cutout is completely transparent"])
    }

    let cropRect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    guard let cropped = cgFull.cropping(to: cropRect) else {
        throw NSError(domain: "icon-cutout", code: 10, userInfo: [NSLocalizedDescriptionKey: "Cropping failed"])
    }

    let outURL = URL(fileURLWithPath: opts.outputPath)
    try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    let mainPNG = try renderCentered(cropped, targetSize: opts.size, padding: opts.padding)
    try mainPNG.write(to: outURL)
    print("Wrote \(opts.outputPath) (\(opts.size)x\(opts.size), subject \(Int(cropRect.width))x\(Int(cropRect.height)))")

    if let imageset = opts.imagesetPath {
        let dirURL = URL(fileURLWithPath: imageset)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let baseName = dirURL.deletingPathExtension().lastPathComponent
        let scales: [(suffix: String, scale: String, px: Int)] = [
            ("", "1x", 128),
            ("@2x", "2x", 256),
            ("@3x", "3x", 384),
        ]
        var imagesJSON: [[String: String]] = []
        for entry in scales {
            let filename = "\(baseName)\(entry.suffix).png"
            let data = try renderCentered(cropped, targetSize: entry.px, padding: opts.padding)
            try data.write(to: dirURL.appendingPathComponent(filename))
            imagesJSON.append([
                "filename": filename,
                "idiom": "universal",
                "scale": entry.scale,
            ])
        }
        let contents: [String: Any] = [
            "images": imagesJSON,
            "info": ["author": "xcode", "version": 1],
        ]
        let jsonData = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
        try jsonData.write(to: dirURL.appendingPathComponent("Contents.json"))
        print("Wrote Xcode imageset \(imageset) (@1x/@2x/@3x)")
    }
}

do {
    try run(parseArgs())
} catch {
    fputs("error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
