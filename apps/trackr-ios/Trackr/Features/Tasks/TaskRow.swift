import SwiftUI
import TrackrKit

struct TaskRow: View {
    let task: API.Task
    let users: [String: API.DisplayUser]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(task.title)
                    .lineLimit(2)
                    .strikethrough(task.taskStatus.isClosed, color: .secondary)
                    .foregroundStyle(task.taskStatus.isClosed ? .secondary : .primary)
                meta
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                PriorityBars(priority: task.taskPriority)
                AvatarStack(users: (task.assignees ?? []).map { users[$0] }, size: 20)
            }
        }
        .padding(.vertical, 2)
    }

    /// One line, never wrapping: drops the checklist count before anything
    /// else when the column is narrow.
    private var meta: some View {
        ViewThatFits(in: .horizontal) {
            metaLine(showChecklist: true)
            metaLine(showChecklist: false)
        }
    }

    private func metaLine(showChecklist: Bool) -> some View {
        HStack(spacing: 10) {
            Text(task.key)
                .font(.mono())
                .foregroundStyle(.secondary)
            DueLabel(day: task.due, isClosed: task.taskStatus.isClosed)
            if showChecklist, let total = task.checklistTotal, total > 0 {
                Label("\(task.checklistDone ?? 0)/\(total)", systemImage: "checklist")
                    .font(.mono())
                    .foregroundStyle(.secondary)
            }
            if task.blocked == true {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Blocked")
            }
        }
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
        .fixedSize()
    }
}
