// Draws the picture behind the disk image window: paper, a rail the two icons stand on,
// an arrow from Tickless to Applications, and one line of instruction.
// Usage: swift scripts/make-dmg-background.swift out.png [scale, 1 or 2]
// Keep the positions in step with scripts/dmg-settings.py.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "dmg-background.png"
let scale = CommandLine.arguments.count > 2 ? (Double(CommandLine.arguments[2]) ?? 1) : 1
let width = 640.0, height = 440.0
let appX = 170.0, applicationsX = 470.0, iconY = 186.0, iconSize = 128.0

guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let gc = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("no context") }
NSGraphicsContext.current = gc
let ctx = gc.cgContext
// Work in points from the top left, like the Finder's icon positions.
ctx.translateBy(x: 0, y: height * scale)
ctx.scaleBy(x: scale, y: -scale)

func color(_ hex: Int, _ alpha: Double = 1) -> CGColor {
    CGColor(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255, alpha: alpha)
}
let ink = 0x14171A, paper = 0xF4F5F2

ctx.setFillColor(color(paper))
ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

// The rail. The Finder writes icon names in black in light mode and white in dark mode,
// so they sit on a mid tone that both can be read on.
let rail = CGRect(x: 0, y: iconY + iconSize / 2 - 2, width: width, height: 40)
ctx.setFillColor(color(0x838B92))
ctx.fill(rail)

// The arrow, from the app to the folder.
let from = appX + iconSize / 2 + 26, to = applicationsX - iconSize / 2 - 26
ctx.setStrokeColor(color(ink))
ctx.setLineWidth(3)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: from, y: iconY))
ctx.addLine(to: CGPoint(x: to, y: iconY))
ctx.move(to: CGPoint(x: to - 12, y: iconY - 10))
ctx.addLine(to: CGPoint(x: to, y: iconY))
ctx.addLine(to: CGPoint(x: to - 12, y: iconY + 10))
ctx.strokePath()

// Text is drawn the right way up again.
func draw(_ string: String, font: NSFont, hex: Int, alpha: Double = 1, centerX: Double, top: Double, kern: Double = 0) {
    let text = NSAttributedString(string: string, attributes: [
        .font: font, .kern: kern,
        .foregroundColor: NSColor(cgColor: color(hex, alpha)) ?? .black,
    ])
    let size = text.size()
    ctx.saveGState()
    ctx.translateBy(x: centerX - size.width / 2, y: top + size.height)
    ctx.scaleBy(x: 1, y: -1)
    text.draw(at: .zero)
    ctx.restoreGState()
}
draw("INSTALL", font: .monospacedSystemFont(ofSize: 11, weight: .medium), hex: ink, alpha: 0.55,
     centerX: width / 2, top: 40, kern: 2)
draw("Drag Tickless onto Applications", font: .systemFont(ofSize: 17, weight: .semibold), hex: ink,
     centerX: width / 2, top: 60)
draw("Then open it from Applications or Spotlight.", font: .systemFont(ofSize: 12), hex: ink, alpha: 0.6,
     centerX: width / 2, top: 318)

gc.flushGraphics()
// Mark the 2x picture as 144 dpi, so the two sizes pair up as one image.
rep.size = NSSize(width: width, height: height)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
