import SwiftUI
import TrackrKit

/// Age of a server timestamp in mono. `.long`: "2h ago"; `.compact`: "2h",
/// "3d", then the date ("12 Nov"). Within the last minute (or slightly in
/// the future because of clock skew) it reads "now".
struct RelativeTime: View {
    enum Style { case long, compact }

    let timestamp: String?
    var style: Style = .long

    var body: some View {
        if let date = Timestamp.date(from: timestamp) {
            Group {
                if date.timeIntervalSinceNow > -60 {
                    Text("now")
                } else if style == .long {
                    Text(date, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                } else {
                    Text(Self.compact(date))
                }
            }
            .font(.mono(style == .compact ? .caption : .caption2))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private static func compact(_ date: Date) -> String {
        let seconds = -date.timeIntervalSinceNow
        switch seconds {
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86_400: return "\(Int(seconds / 3600))h"
        case ..<(7 * 86_400): return "\(Int(seconds / 86_400))d"
        default: return date.formatted(.dateTime.day().month(.abbreviated))
        }
    }
}
