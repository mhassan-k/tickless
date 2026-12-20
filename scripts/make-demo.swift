// Turns a folder made by TICKLESS_TOUR_DIR (numbered frames + tour.json) into the
// captioned walkthrough animation shown in the README.
// Usage: swift scripts/make-demo.swift <tour folder> <out.gif> [width in pixels, default 1100]
import AppKit
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("usage: make-demo.swift <tour folder> <out.gif> [width]")
    exit(2)
}
let folder = URL(fileURLWithPath: arguments[1])
let output = URL(fileURLWithPath: arguments[2])
let width = arguments.count > 3 ? (Int(arguments[3]) ?? 1100) : 1100

struct Step: Decodable {
    let file: String
    let caption: String
    let seconds: Double
}

guard let data = try? Data(contentsOf: folder.appendingPathComponent("tour.json")),
      let steps = try? JSONDecoder().decode([Step].self, from: data), !steps.isEmpty else {
    print("no tour.json in \(folder.path)")
    exit(1)
}

let ink = NSColor(srgbRed: 0x14 / 255, green: 0x17 / 255, blue: 0x1A / 255, alpha: 1)
let paper = NSColor(srgbRed: 0xF4 / 255, green: 0xF5 / 255, blue: 0xF2 / 255, alpha: 1)
let backdrop = NSColor(srgbRed: 0xE9 / 255, green: 0xEB / 255, blue: 0xE6 / 255, alpha: 1)
let muted = NSColor(srgbRed: 0x9A / 255, green: 0xA3 / 255, blue: 0xAB / 255, alpha: 1)
let signal = NSColor(srgbRed: 0xFF / 255, green: 0x6A / 255, blue: 0x3D / 255, alpha: 1)

func load(_ name: String) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(folder.appendingPathComponent(name) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

guard let first = load(steps[0].file) else {
    print("cannot read \(steps[0].file)")
    exit(1)
}
let frameHeight = Int((Double(width) * Double(first.height) / Double(first.width)).rounded())
let band = 54
let height = frameHeight + band

/// One frame of the film: the app's screen, with its caption on an ink band underneath.
func compose(_ image: CGImage, caption: String, index: Int) -> CGImage? {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.setFillColor(ink.cgColor)
    cg.fill(CGRect(x: 0, y: 0, width: width, height: height))
    cg.interpolationQuality = .high
    let aspect = Double(image.width) / Double(image.height)
    if abs(aspect - Double(width) / Double(frameHeight)) < 0.02 {
        cg.draw(image, in: CGRect(x: 0, y: band, width: width, height: frameHeight))
    } else {
        // A smaller piece, such as the menu bar panel: centred on paper with a soft shadow.
        cg.setFillColor(backdrop.cgColor)
        cg.fill(CGRect(x: 0, y: band, width: width, height: frameHeight))
        var h = Double(image.height) * 0.62
        var w = h * aspect
        let limit = Double(frameHeight) * 0.86
        if h > limit { h = limit; w = h * aspect }
        let box = CGRect(x: (Double(width) - w) / 2, y: Double(band) + (Double(frameHeight) - h) / 2, width: w, height: h)
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 36, color: NSColor.black.withAlphaComponent(0.22).cgColor)
        cg.setFillColor(NSColor.white.cgColor)
        cg.fill(box)
        cg.restoreGState()
        cg.draw(image, in: box)
    }

    // The live dot, the caption, and where we are in the tour.
    cg.setFillColor(signal.cgColor)
    cg.fillEllipse(in: CGRect(x: 22, y: Double(band) / 2 - 4, width: 8, height: 8))
    let text = NSAttributedString(string: caption, attributes: [
        .font: NSFont.systemFont(ofSize: 16, weight: .medium), .foregroundColor: paper,
    ])
    text.draw(at: NSPoint(x: 42, y: (Double(band) - text.size().height) / 2))
    let counter = NSAttributedString(string: String(format: "%02d / %02d", index + 1, steps.count), attributes: [
        .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: muted,
    ])
    counter.draw(at: NSPoint(x: Double(width) - counter.size().width - 22, y: (Double(band) - counter.size().height) / 2))
    context.flushGraphics()
    return rep.cgImage
}

guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString,
                                                        steps.count, nil) else {
    print("cannot write \(output.path)")
    exit(1)
}
CGImageDestinationSetProperties(destination, [
    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
] as CFDictionary)

for (index, step) in steps.enumerated() {
    guard let image = load(step.file), let frame = compose(image, caption: step.caption, index: index) else {
        print("skipped \(step.file)")
        continue
    }
    CGImageDestinationAddImage(destination, frame, [
        kCGImagePropertyGIFDictionary: [
            kCGImagePropertyGIFDelayTime: step.seconds,
            kCGImagePropertyGIFUnclampedDelayTime: step.seconds,
        ],
    ] as CFDictionary)
}
guard CGImageDestinationFinalize(destination) else {
    print("could not finish \(output.path)")
    exit(1)
}
let bytes = ((try? FileManager.default.attributesOfItem(atPath: output.path))?[.size] as? Int) ?? 0
let total = steps.reduce(0) { $0 + $1.seconds }
print("Wrote \(output.path): \(steps.count) frames, \(Int(total)) s, \(width)x\(height), \(bytes / 1024) KB")
