import SwiftUI
import TrackrKit

/// "2h ago", "3d ago" — compact age of a server timestamp, in mono.
/// Anything within the last minute (or slightly in the future because of
/// clock skew) reads "now".
struct RelativeTime: View {
    let timestamp: String?

    var body: some View {
        if let date = Timestamp.date(from: timestamp) {
            Group {
                if date.timeIntervalSinceNow > -60 {
                    Text("now")
                } else {
                    Text(date, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                }
            }
            .font(.mono(.caption2))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }
}
