import SwiftUI
import TrackrKit

/// The marker in front of a group title — status dot, priority bars,
/// avatar, project tile, organization dot — for columns, rows and sections.
struct BucketIcon: View {
    @Environment(Workspace.self) private var workspace
    let kind: GroupKind
    let users: [String: API.DisplayUser]

    var body: some View {
        switch kind {
        case .taskStatus(let status):
            StatusDot(color: status.color, size: 10)
        case .ticketStatus(let status):
            StatusDot(color: status.color, size: 10)
        case .priority(let priority):
            PriorityBars(priority: priority)
        case .category(let category):
            StatusDot(color: category.color, size: 10)
        case .assignee(let id?):
            AvatarView(user: users[id], size: 18)
        case .assignee(nil):
            Image(systemName: "person.crop.circle.dashed").foregroundStyle(.secondary)
        case .project(let key):
            ProjectIcon(key: key, size: 18)
        case .organization(let id):
            StatusDot(color: Color(css: workspace.tickets.organizationColors[id]), size: 10)
        case .all:
            EmptyView()
        }
    }
}

/// Collapsible group header (web board rows): icon, title, count, a hairline
/// to the edge and a chevron. Tapping folds the group.
struct BucketHeader: View {
    let kind: GroupKind
    let title: String
    let count: Int
    let users: [String: API.DisplayUser]
    let isFolded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                BucketIcon(kind: kind, users: users)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    // The title gets its width first; the hairline only takes
                    // what's left (as equals it squeezed the title into a wrap).
                    .layoutPriority(1)
                Text("\(count)")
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
