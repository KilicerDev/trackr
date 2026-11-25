import SwiftUI
import TrackrKit

/// Due day in mono, tinted by urgency ("27 Nov", red when overdue).
struct DueLabel: View {
    let day: String?
    var isClosed = false

    var body: some View {
        if let date = Day.date(from: day) {
            let tone = DueTone(due: date, isClosed: isClosed)
            Label {
                Text(date, format: .dateTime.day().month(.abbreviated))
            } icon: {
                Image(systemName: "calendar")
            }
            .labelStyle(.titleAndIcon)
            .font(.mono())
            .foregroundStyle(tone.color ?? .secondary)
        }
    }
}

/// Web board parity: only shown once the due day is close or past
/// ("Today", "in 2d", "3d overdue").
struct DueCountdown: View {
    let day: String?
    var isClosed = false

    var body: some View {
        if let date = Day.date(from: day) {
            let tone = DueTone(due: date, isClosed: isClosed)
            if let color = tone.color {
                Label(text(days: Day.days(until: date)), systemImage: "calendar")
                    .labelStyle(.titleAndIcon)
                    .font(.mono(.caption2))
                    .foregroundStyle(color)
                    .lineLimit(1)
            }
        }
    }

    private func text(days: Int) -> String {
        switch days {
        case ..<0: "\(-days)d overdue"
        case 0: "Today"
        case 1: "Tomorrow"
        default: "in \(days)d"
        }
    }
}
