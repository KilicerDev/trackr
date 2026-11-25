import SwiftUI
import TrackrKit

/// Checklist section: "Checklist · 2 of 3", a progress bar and the items.
struct ChecklistCard: View {
    let items: [API.ChecklistEntry]

    var body: some View {
        let done = items.count { $0.done }
        DetailSection(title: "Checklist", trailing: "\(done) of \(items.count)") {
            DetailCard {
                ProgressView(value: Double(done), total: Double(max(items.count, 1)))
                    .tint(TaskStatus.done.color)
                    .padding(.top, 14)
                    .padding(.bottom, 4)
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    if index > 0 { DetailDivider() }
                    HStack(spacing: 12) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(item.done ? TaskStatus.done.color : .secondary)
                        Text(item.text)
                            .strikethrough(item.done, color: .secondary)
                            .foregroundStyle(item.done ? .secondary : .primary)
                    }
                    .padding(.vertical, 11)
                }
            }
        }
    }
}
