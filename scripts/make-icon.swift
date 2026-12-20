// Draws the Tickless app icon (1024 px PNG). Usage: swift scripts/make-icon.swift out.png
import AppKit

let size = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let gc = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("no context") }
NSGraphicsContext.current = gc
let ctx = gc.cgContext

// An ink plate.
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
ctx.addPath(CGPath(roundedRect: plate, cornerWidth: 185, cornerHeight: 185, transform: nil))
ctx.setFillColor(CGColor(red: 0x14 / 255.0, green: 0x17 / 255.0, blue: 0x1A / 255.0, alpha: 1))
ctx.fillPath()

// The mark: a clock face with no ticks and no hands. A paper ring, and a signal wedge
// for the time already tracked, from twelve o'clock a third of the way round.
// Same proportions as BrandMark: on a 100-unit face the ring has radius 40 and width 10,
// the wedge radius 26.
let center = CGPoint(x: 512, y: 512)
let unit = 5.3
ctx.setStrokeColor(CGColor(red: 0xF4 / 255.0, green: 0xF5 / 255.0, blue: 0xF2 / 255.0, alpha: 1))
ctx.setLineWidth(10 * unit)
ctx.strokeEllipse(in: CGRect(x: center.x - 40 * unit, y: center.y - 40 * unit, width: 80 * unit, height: 80 * unit))
ctx.setFillColor(CGColor(red: 0xFF / 255.0, green: 0x6A / 255.0, blue: 0x3D / 255.0, alpha: 1))
ctx.move(to: center)
ctx.addArc(center: center, radius: 26 * unit, startAngle: .pi / 2, endAngle: -.pi / 6, clockwise: true)
ctx.closePath()
ctx.fillPath()

gc.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
