//
//  The only place server/taxonomy colors become SwiftUI colors. Everything
//  else in the UI uses system colors (native look); trackr's own colors are
//  the accent (AccentColor asset) and the web taxonomy below.
//

import SwiftUI
import TrackrKit

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// Server color strings: `#rrggbb` for orgs/projects/tags, `hsl(H S% L%)`
    /// for user colors. Anything unparsable falls back instead of crashing.
    init(css: String?, fallback: Color = .secondary) {
        let raw = css?.trimmingCharacters(in: .whitespaces) ?? ""
        if raw.hasPrefix("#") {
            var hex = String(raw.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            if hex.count == 6, let value = UInt32(hex, radix: 16) {
                self.init(hex: value)
                return
            }
        }
        if raw.lowercased().hasPrefix("hsl") {
            let n = raw.split { !"0123456789.".contains($0) }.compactMap { Double($0) }
            if n.count >= 3 {
                // CSS HSL → SwiftUI HSB.
                let s = n[1] / 100, l = n[2] / 100
                let brightness = l + s * min(l, 1 - l)
                let saturation = brightness == 0 ? 0 : 2 * (1 - l / brightness)
                self.init(hue: n[0] / 360, saturation: saturation, brightness: brightness)
                return
            }
        }
        self = fallback
    }
}

extension Color {
    /// trackr's accent from the asset catalog. Unlike `Color.accentColor` it
    /// doesn't follow the environment's tint (a menu or `.tint(.primary)`
    /// nearby turned tag pills grey).
    static let brand = Color("AccentColor")

    /// Detail panel (inspector / sheet): a step darker than the board's
    /// grouped grey so the two areas read apart, light enough that the white
    /// cards and fields on it keep a soft contrast.
    static let panelBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0x16 / 255, green: 0x16 / 255, blue: 0x18 / 255, alpha: 1)
            : UIColor(red: 0xE8 / 255, green: 0xE8 / 255, blue: 0xED / 255, alpha: 1)
    })
}

extension TaskStatus {
    var color: Color { Color(hex: colorHex) }
}

extension TaskPriority {
    var color: Color { Color(hex: colorHex) }
}

extension TaskType {
    var color: Color { Color(hex: colorHex) }
}

extension TicketStatus {
    var color: Color { Color(hex: colorHex) }
}

extension TicketCategory {
    var color: Color { Color(hex: colorHex) }
}

extension ProjectStatus {
    var color: Color { Color(hex: colorHex) }
}

extension DueTone {
    /// nil = default secondary text.
    var color: Color? {
        switch self {
        case .overdue: Color(hex: 0xEF4F5E)
        case .today: .accentColor
        case .soon: Color(hex: 0xD8A24A)
        case .normal: nil
        }
    }
}
