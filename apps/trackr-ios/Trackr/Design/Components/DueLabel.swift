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
