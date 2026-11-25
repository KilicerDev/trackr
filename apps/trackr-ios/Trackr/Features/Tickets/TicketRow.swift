import SwiftUI
import TrackrKit

struct TicketRow: View {
    let ticket: API.Ticket
    let users: [String: API.DisplayUser]

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(ticket.subject)
                    .lineLimit(2)
                    .foregroundStyle(ticket.ticketStatus.isClosed ? .secondary : .primary)
                HStack(spacing: 10) {
                    Text(ticket.key)
                        .font(.mono())
                        .foregroundStyle(.secondary)
                    Label {
                        Text(ticket.orgName ?? "")
                    } icon: {
                        StatusDot(color: Color(css: ticket.orgColor), size: 7)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    RelativeTime(timestamp: ticket.lastMessageAt ?? ticket.updatedAt)
                }
                .lineLimit(1)
                .fixedSize()
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                PriorityBars(priority: ticket.ticketPriority)
                AvatarStack(users: (ticket.assignees ?? []).map { users[$0] }, size: 20)
            }
        }
        .padding(.vertical, 2)
    }
}
