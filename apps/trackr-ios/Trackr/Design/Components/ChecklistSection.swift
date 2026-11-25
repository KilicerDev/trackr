import SwiftUI
import TrackrKit

/// Read-only checklist (tasks, tickets) with a done/total count.
struct ChecklistSection: View {
    let items: [API.ChecklistEntry]

    var body: some View {
        Section {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Label {
                    Text(item.text)
                        .strikethrough(item.done, color: .secondary)
                        .foregroundStyle(item.done ? .secondary : .primary)
                } icon: {
                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(item.done ? TaskStatus.done.color : .secondary)
                }
            }
        } header: {
            HStack {
                Text("Checklist")
                Spacer()
                Text("\(items.count { $0.done })/\(items.count)").font(.mono())
            }
        }
    }
}
