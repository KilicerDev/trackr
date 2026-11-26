//
//  trackr "Light Mono": warm off-white surfaces, ink black for primary
//  actions, one lime accent, Geist type. Every color, font and motion curve
//  the app uses lives here — screens never invent their own.
//

import SwiftUI
import TrackrKit

// MARK: - Palette

enum Palette {
    /// Window background (behind the board), with a lime glow top-left.
    static let canvas = Color(hex: 0xF2F2EE)
    /// The board container, panels and modals.
    static let surface = Color(hex: 0xFBFBF9)
    static let raised = Color.white
    /// Cards on the board.
    static let card = Color(hex: 0xF5F5F2)
    static let cardBorder = Color(hex: 0xE5E5E0)
    /// Column header band, modal footer.
    static let band = Color(hex: 0xEDEDE9)
    /// Neutral pills, icon buttons, inputs.
    static let fill = Color(hex: 0xEBEBE7)
    static let fillPressed = Color(hex: 0xE0E0DB)
    static let hairline = Color(hex: 0xE3E3DE)

    static let ink = Color(hex: 0x1B1B19)
    static let inkSoft = Color(hex: 0x3B3B37)
    static let secondary = Color(hex: 0x74746D)
    static let tertiary = Color(hex: 0xA4A49C)

    static let lime = Color(hex: 0xCDEA7C)
    static let limeDeep = Color(hex: 0xB3D94F)
    static let limeInk = Color(hex: 0x2D3A08)

    static let danger = Color(hex: 0xD4491F)
    static let dangerSoft = Color(hex: 0xF8DDD3)
    static let dangerInk = Color(hex: 0x9A3214)
    static let overrun = Color(hex: 0xEE9A78)
    /// Internal notes (staff only): a soft amber, never mistaken for a reply.
    static let note = Color(hex: 0xF7EDCB)
    static let noteInk = Color(hex: 0x6B5312)

    static let backdrop = Color(hex: 0x6E6E66)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// Server color strings: `#rrggbb` for projects/tags, `hsl(H S% L%)` for
    /// users. Anything unparsable falls back instead of crashing.
    init(css: String?, fallback: Color = Palette.tertiary) {
        guard let (h, s, b) = Self.hsb(css: css) else {
            self = fallback
            return
        }
        self.init(hue: h, saturation: s, brightness: b)
    }

    /// The design's avatars: the user's hue, washed out to a soft pastel so
    /// dark initials read on every color.
    static func pastel(css: String?) -> Color {
        guard let (h, s, _) = hsb(css: css) else { return Color(hex: 0xD9D2C5) }
        return Color(hue: h, saturation: min(s, 1) * 0.32 + 0.06, brightness: 0.86)
    }

    private static func hsb(css: String?) -> (Double, Double, Double)? {
        let raw = css?.trimmingCharacters(in: .whitespaces) ?? ""
        if raw.hasPrefix("#") {
            var hex = String(raw.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            ).getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            return (h, s, b)
        }
        if raw.lowercased().hasPrefix("hsl") {
            let n = raw.split { !"0123456789.".contains($0) }.compactMap { Double($0) }
            guard n.count >= 3 else { return nil }
            // CSS HSL → HSB.
            let s = n[1] / 100, l = n[2] / 100
            let brightness = l + s * min(l, 1 - l)
            let saturation = brightness == 0 ? 0 : 2 * (1 - l / brightness)
            return (n[0] / 360, saturation, brightness)
        }
        return nil
    }
}

// MARK: - Taxonomy tints

/// A pill's colors: soft background, saturated dot, readable text.
struct Tint: Equatable {
    var background: Color
    var dot: Color?
    var text: Color

    static let neutral = Tint(background: Palette.fill, dot: nil, text: Palette.inkSoft)
    static let danger = Tint(background: Palette.dangerSoft, dot: Palette.danger, text: Palette.dangerInk)

    /// Status/priority colors from the web taxonomy, softened for pills.
    static func taxonomy(_ hex: UInt32) -> Tint {
        Tint(background: Color(hex: hex, opacity: 0.24), dot: Color(hex: hex), text: Palette.ink)
    }
}

extension TaskStatus {
    var color: Color { Color(hex: colorHex) }

    /// Todo/backlog read as neutral grey pills with a grey dot; the rest
    /// carry their workflow color.
    var tint: Tint {
        switch self {
        case .todo, .backlog: Tint(background: Palette.fill, dot: Color(hex: 0x8E8E88), text: Palette.inkSoft)
        case .inProgress: Tint(background: Color(hex: 0xF5E4B3), dot: Color(hex: 0xD9A22E), text: Color(hex: 0x5C4510))
        case .inReview: Tint(background: Color(hex: 0xE4DDF7), dot: Color(hex: 0x8C6FD6), text: Color(hex: 0x45358A))
        case .done: Tint(background: Color(hex: 0xDDEFD9), dot: Color(hex: 0x5DAE7C), text: Color(hex: 0x24563A))
        default: .taxonomy(colorHex)
        }
    }
}

extension TaskPriority {
    var color: Color { Color(hex: colorHex) }
}

extension TicketStatus {
    var color: Color { Color(hex: colorHex) }

    /// Same pill family as tasks: open is blue, work is amber, waiting on
    /// the customer is quiet lilac, waiting on us is the warm one.
    var tint: Tint {
        switch self {
        case .open: Tint(background: Color(hex: 0xDCE5FA), dot: Color(hex: 0x5B7FDB), text: Color(hex: 0x24397A))
        case .inProgress: Tint(background: Color(hex: 0xF5E4B3), dot: Color(hex: 0xD9A22E), text: Color(hex: 0x5C4510))
        case .waitingOnCustomer: Tint(background: Color(hex: 0xE4DDF7), dot: Color(hex: 0x8C6FD6), text: Color(hex: 0x45358A))
        case .waitingOnAgent: Tint(background: Palette.dangerSoft, dot: Palette.danger, text: Palette.dangerInk)
        case .paused: Tint(background: Color(hex: 0xF3EBCB), dot: Color(hex: 0xE9C46A), text: Color(hex: 0x5C4A10))
        case .resolved: Tint(background: Color(hex: 0xDDEFD9), dot: Color(hex: 0x5DAE7C), text: Color(hex: 0x24563A))
        case .closed: Tint(background: Palette.fill, dot: Color(hex: 0x8E8E88), text: Palette.inkSoft)
        }
    }
}

extension TicketCategory {
    var color: Color { Color(hex: colorHex) }

    var icon: String {
        switch self {
        case .general: "bubble.left"
        case .billing: "creditcard"
        case .technicalIssue: "wrench.adjustable"
        case .featureRequest: "sparkles"
        }
    }
}

// MARK: - Type

extension Font {
    /// Geist, scaling with Dynamic Type relative to `style`.
    static func geist(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("Geist", size: size, relativeTo: style).weight(weight)
    }

    /// Geist Mono — keys and running clocks.
    static func geistMono(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("Geist Mono", size: size, relativeTo: style).weight(weight)
    }

    static let screenTitle = geist(36, .semibold, relativeTo: .largeTitle)
    static let panelTitle = geist(27, .semibold, relativeTo: .title)
    static let cardTitle = geist(16, .medium, relativeTo: .headline)
    static let body15 = geist(15, .regular)
    static let label14 = geist(14, .medium, relativeTo: .subheadline)
    static let meta = geist(13, .regular, relativeTo: .footnote)
    static let pill = geist(12.5, .medium, relativeTo: .caption)
}

// MARK: - Shape

enum Radius {
    static let card: CGFloat = 14
    static let panel: CGFloat = 28
    static let board: CGFloat = 22
    static let field: CGFloat = 16
}

// MARK: - Motion

enum Motion {
    /// Taps, toggles, selection changes.
    static let snappy = Animation.spring(response: 0.3, dampingFraction: 0.8)
    /// Panels and modals sliding in.
    static let panel = Animation.spring(response: 0.46, dampingFraction: 0.86)
    /// Little celebratory pops (check, timer start).
    static let pop = Animation.spring(response: 0.36, dampingFraction: 0.58)
    static let fade = Animation.easeOut(duration: 0.18)

    /// `animation`, or a short fade when the user asked for reduced motion.
    static func respecting(_ animation: Animation) -> Animation {
        UIAccessibility.isReduceMotionEnabled ? .easeInOut(duration: 0.15) : animation
    }
}

/// `withAnimation` that honors Reduce Motion.
@discardableResult
func animate<Result>(_ animation: Animation = Motion.snappy, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(Motion.respecting(animation), body)
}

// MARK: - Backdrop

/// The window background: canvas with a soft lime glow in the top-left
/// corner, like the web app.
struct CanvasBackground: View {
    var body: some View {
        Palette.canvas
            .overlay(alignment: .topLeading) {
                RadialGradient(
                    colors: [Palette.lime.opacity(0.42), Palette.lime.opacity(0)],
                    center: .topLeading, startRadius: 0, endRadius: 520
                )
                .frame(width: 900, height: 620)
                .allowsHitTesting(false)
            }
            .ignoresSafeArea()
    }
}

extension View {
    /// The soft shadow floating cards (panel, modal, popups, dock) cast.
    func floatingShadow(_ strength: Double = 1) -> some View {
        shadow(color: .black.opacity(0.07 * strength), radius: 2, y: 1)
            .shadow(color: .black.opacity(0.10 * strength), radius: 28, y: 14)
    }
}
