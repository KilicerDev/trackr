import SwiftUI

extension Font {
    /// trackr detail: keys, counts, dates and durations are monospaced.
    static func mono(_ style: Font.TextStyle = .caption) -> Font {
        .system(style, design: .monospaced)
    }
}
