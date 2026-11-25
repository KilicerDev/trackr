import SwiftUI
import TrackrKit

/// The marker in front of a group title: status dot, priority bars,
/// assignee avatar or project dot — shared by columns, rows and sections.
struct TaskBucketIcon: View {
    let kind: TaskBucket.Kind
    let users: [String: API.DisplayUser]

    var body: some View {
        switch kind {
        case .status(let status):
            StatusDot(color: status.color, size: 10)
        case .priority(let priority):
            PriorityBars(priority: priority)
        case .assignee(let id?):
            AvatarView(user: users[id], size: 18)
        case .assignee(nil):
            Image(systemName: "person.crop.circle.dashed").foregroundStyle(.secondary)
        case .project:
            Image(systemName: "square.stack.3d.up").foregroundStyle(.tint)
        case .all:
            EmptyView()
        }
    }
}

/// Collapsible group header (web board rows): icon, title, count, a hairline
/// to the edge and a chevron. Tapping folds the group.
struct TaskBucketHeader: View {
    let bucket: TaskBucket
    let users: [String: API.DisplayUser]
    let isFolded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                TaskBucketIcon(kind: bucket.kind, users: users)
                Text(bucket.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Text("\(bucket.tasks.count)")
                    .font(.mono())
                    .foregroundStyle(.tertiary)
                Rectangle()
                    .fill(.separator)
                    .frame(height: 0.5)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isFolded ? -90 : 0))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isFolded ? "Collapsed" : "Expanded")
    }
}
