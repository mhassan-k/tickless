import AppKit
import SwiftUI
import TicklessCore

/// The Tickless brand: ink on cool paper, one signal colour, monospaced time.
///
/// Signal marks what is live (the mark's wedge, the recording dot, the now needle).
/// Project colours belong to the user's data. The interface itself stays ink and paper.
enum Brand {
    static func nsColor(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? nsColor(dark) : nsColor(light)
        })
    }

    /// Text, the mark's ring, selected and primary controls.
    static let ink = dynamic(0x14171A, 0xECEEEA)
    /// The window background.
    static let paper = dynamic(0xF4F5F2, 0x121416)
    /// Cards and fields that sit on paper.
    static let surface = dynamic(0xFCFCFB, 0x1B1E21)
    /// The sidebar.
    static let sunken = dynamic(0xE9EBE7, 0x0D0F11)
    /// Empty lanes and bar tracks.
    static let track = dynamic(0xECEEEA, 0x24282C)
    /// Borders and dividers.
    static let hairline = dynamic(0xDCDFDA, 0x2B3035)
    /// Secondary text and small labels.
    static let muted = dynamic(0x5B636B, 0x9AA3AB)
    /// What is live right now. Never used for a project or a button.
    static let signal = dynamic(0xCC3410, 0xFF6A3D)

    /// Every number that measures time, and every small label. Arabic letters are joined, and
    /// stretch out of shape in a fixed width, so in Arabic only the figures keep one.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        L10n.language == .arabic ? .system(size: size, weight: weight).monospacedDigit() : code(size, weight)
    }

    /// Commands and reports, which are English whatever the app is shown in.
    static func code(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    /// The system accent drives native selection, switches and default buttons. Tickless
    /// uses the neutral one so colour on screen only ever means a project or something live.
    static func useNeutralAccent() {
        let defaults = UserDefaults.standard
        defaults.set(-1, forKey: "AppleAccentColor")
        defaults.set("0.847059 0.847059 0.862745 Graphite", forKey: "AppleHighlightColor")
    }

    /// The mark for the menu bar: one colour, with the wedge only while Tickless is counting.
    static func menuBarImage(counting: Bool) -> NSImage {
        counting ? menuBarCounting : menuBarEmpty
    }

    private static let menuBarCounting = makeMenuBarImage(counting: true)
    private static let menuBarEmpty = makeMenuBarImage(counting: false)

    private static func makeMenuBarImage(counting: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1.8, dy: 1.8))
            ring.lineWidth = 1.7
            NSColor.black.setStroke()
            ring.stroke()
            if counting {
                let wedge = NSBezierPath()
                wedge.move(to: center)
                wedge.appendArc(withCenter: center, radius: 4.3, startAngle: 90, endAngle: -30, clockwise: true)
                wedge.close()
                NSColor.black.setFill()
                wedge.fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - Mark and wordmark

/// A clock face with no ticks and no hands: a ring, and a wedge for the time already tracked.
struct BrandMark: View {
    var size: CGFloat = 22
    var ring: Color = Brand.ink
    var wedge: Color? = Brand.signal

    var body: some View {
        Canvas { context, canvas in
            let unit = min(canvas.width, canvas.height) / 100
            let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
            let face = CGRect(x: center.x - 40 * unit, y: center.y - 40 * unit, width: 80 * unit, height: 80 * unit)
            context.stroke(Path(ellipseIn: face), with: .color(ring), lineWidth: 10 * unit)
            if let wedge {
                var path = Path()
                path.move(to: center)
                path.addArc(center: center, radius: 26 * unit, startAngle: .degrees(-90), endAngle: .degrees(30),
                            clockwise: false)
                path.closeSubpath()
                context.fill(path, with: .color(wedge))
            }
        }
        .frame(width: size, height: size)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

struct Wordmark: View {
    var size: CGFloat = 19

    var body: some View {
        HStack(spacing: size * 0.42) {
            BrandMark(size: size * 1.15)
            Text("tickless")
                .font(.system(size: size, weight: .semibold))
                .tracking(-size * 0.035)
                .foregroundStyle(Brand.ink)
        }
        // The logo reads the same way round in every language.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tickless")
    }
}

// MARK: - Pieces every screen shares

/// The small uppercase label above a section or a figure.
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        // Arabic has no capitals, and spacing its letters apart breaks the joins between them.
        let arabic = text.hasArabic
        Text(arabic ? text : text.uppercased())
            .font(arabic ? .system(size: 12, weight: .medium) : Brand.mono(10.5, .medium))
            .tracking(arabic ? 0 : 1.0)
            .foregroundStyle(Brand.muted)
            .lineLimit(1)
    }
}

/// A state as a dot and a word: filled ink when it is on or working, hollow when it is not.
struct StateLabel: View {
    let on: Bool
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(on ? Brand.ink : Color.clear)
                .overlay(Circle().strokeBorder(on ? Brand.ink : Brand.muted, lineWidth: 1.5))
                .frame(width: 8, height: 8)
            Text(text).foregroundStyle(on ? Brand.ink : Brand.muted)
        }
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Brand.hairline).frame(height: 1)
    }
}

extension View {
    /// A surface with a hairline border, sitting on paper.
    func card(padding: CGFloat = 0) -> some View {
        // The border is part of the background so anything that pops out of the card,
        // like a chart tooltip, draws over it.
        self.padding(padding)
            .background {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Brand.surface)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Brand.hairline, lineWidth: 1))
            }
    }

    /// Paper behind a native form, list or table.
    func onPaper() -> some View {
        self.scrollContentBackground(.hidden).background(Brand.paper)
    }
}

/// Ink for the one main action on a screen; a hairline outline for everything else.
struct BrandButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, icon }
    var kind: Kind = .secondary

    func makeBody(configuration: Configuration) -> some View {
        Face(kind: kind, configuration: configuration)
    }

    private struct Face: View {
        @Environment(\.isEnabled) private var isEnabled
        let kind: Kind
        let configuration: Configuration

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 6)
            configuration.label
                .font(.system(size: 13, weight: kind == .primary ? .medium : .regular))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(kind == .primary ? Brand.paper : Brand.ink)
                .padding(.horizontal, kind == .icon ? 0 : 12)
                .frame(width: kind == .icon ? 28 : nil, height: 28)
                .background(kind == .primary ? Brand.ink : Brand.surface, in: shape)
                .overlay(shape.strokeBorder(kind == .primary ? Brand.ink : Brand.hairline, lineWidth: 1))
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
                .contentShape(shape)
        }
    }
}

extension ButtonStyle where Self == BrandButtonStyle {
    static var brandPrimary: BrandButtonStyle { BrandButtonStyle(kind: .primary) }
    static var brandSecondary: BrandButtonStyle { BrandButtonStyle(kind: .secondary) }
    static var brandIcon: BrandButtonStyle { BrandButtonStyle(kind: .icon) }
}

/// The top of every screen: a small label, the screen's headline, and its controls.
struct PaneHeader<Trailing: View>: View {
    let eyebrow: String
    let title: String
    var titleFont: Font = .system(size: 26, weight: .semibold)
    var detail: String = ""
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel(eyebrow.isEmpty ? " " : eyebrow)
                Text(title).font(titleFont).foregroundStyle(Brand.ink).lineLimit(1)
                if !detail.isEmpty {
                    Text(detail).font(.callout).foregroundStyle(Brand.muted).lineLimit(1)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 12)
            HStack(spacing: 8) { trailing }
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
        .padding(.bottom, 18)
    }
}
