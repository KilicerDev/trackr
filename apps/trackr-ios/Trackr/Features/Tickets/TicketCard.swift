import SwiftUI
import TrackrKit

/// Board card, same rhythm as TaskCard: org + key and last activity above
/// the subject; status, priority, category, replies and assignees below.
struct TicketCard: View {
    let ticket: API.Ticket
    let users: [String: API.DisplayUser]
    var showStatus = true
    var isSelected = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                StatusDot(color: Color(css: ticket.orgColor), size: 7)
                Text(ticket.key)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                RelativeTime(timestamp: ticket.lastMessageAt ?? ticket.updatedAt)
            }
            .font(.mono(.caption2))
            .lineLimit(1)

            Text(ticket.subject)
                .font(.subheadline)
                .foregroundStyle(ticket.ticketStatus.isClosed ? .secondary : .primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            HStack(spacing: 8) {
                if showStatus { StatusDot(color: ticket.ticketStatus.color, size: 9) }
                PriorityBars(priority: ticket.ticketPriority)
                Text(ticket.ticketCategory.label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ticket.ticketCategory.color)
                    .lineLimit(1)
                if let count = ticket.messageCount, count > 0 {
                    Label("\(count)", systemImage: "bubble.left")
                        .labelStyle(.titleAndIcon)
                        .font(.mono(.caption2))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                AvatarStack(users: (ticket.assignees ?? []).map { users[$0] }, size: 18)
            }

            if let tags = ticket.tags, !tags.isEmpty {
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
}
