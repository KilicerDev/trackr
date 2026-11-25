import SwiftUI
import TrackrKit

/// Board card (web BoardCard parity), quiet so a full column stays
/// scannable: type + key and due countdown above the title, status,
/// priority, checklist and assignees below, tags last. No line wraps.
struct TaskCard: View {
    let task: API.Task
    let users: [String: API.DisplayUser]
    /// Off when a column or row already says the status.
    var showStatus = true
    var isSelected = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: task.taskType.systemImage)
                    .foregroundStyle(task.taskType == .bug ? task.taskType.color : .secondary)
                Text(task.key)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                DueCountdown(day: task.due, isClosed: task.taskStatus.isClosed)
            }
            .font(.mono(.caption2))
            .lineLimit(1)

            Text(task.title)
                .font(.subheadline)
                .foregroundStyle(task.taskStatus.isClosed ? .secondary : .primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 8) {
                if showStatus { StatusDot(color: task.taskStatus.color, size: 9) }
                if task.taskPriority != .none { PriorityBars(priority: task.taskPriority) }
                if isWorking, let total = task.checklistTotal, total > 0 {
                    Label("\(task.checklistDone ?? 0)/\(total)", systemImage: "checklist")
                        .labelStyle(.titleAndIcon)
                        .font(.mono(.caption2))
                        .foregroundStyle(.secondary)
                }
                if task.blocked == true {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(TaskStatus.paused.color)
                        .accessibilityLabel("Blocked")
                }
                Spacer(minLength: 0)
                AvatarStack(users: (task.assignees ?? []).map { users[$0] }, size: 18)
            }

            if let tags = task.tags, !tags.isEmpty {
                TagChips(tags: tags, limit: 3)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 2)
            }
        }
        .contentShape(.rect(cornerRadius: 12))
    }

    /// The checklist count only matters while someone works on the task.
    private var isWorking: Bool {
        task.taskStatus == .inProgress || task.taskStatus == .inReview
    }
}
