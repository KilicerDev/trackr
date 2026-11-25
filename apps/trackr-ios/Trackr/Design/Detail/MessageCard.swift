import SwiftUI
import TrackrKit

/// One message or comment as a card: avatar, name, an optional role badge
/// ("Customer"), age, markdown body. Internal notes get a tinted card and
/// an "Internal" badge so they're never mistaken for a visible reply.
struct MessageCard: View {
    let author: API.DisplayUser?
    var badge: LocalizedStringKey?
    let timestamp: String?
    let text: String
    var isInternal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AvatarView(user: author, size: 26)
                Text(author?.name ?? "Unknown").font(.subheadline.weight(.semibold))
                if isInternal {
                    Label("Internal", systemImage: "lock.fill")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(TicketStatus.paused.color.opacity(0.2), in: .capsule)
                        .foregroundStyle(TicketStatus.paused.color.mix(with: .black, by: 0.35))
                } else if let badge {
                    Text(badge)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.fill.tertiary, in: .capsule)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                RelativeTime(timestamp: timestamp)
            }
            MarkdownText(text)
                .font(.callout)
                .textSelection(.enabled)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isInternal ? AnyShapeStyle(TicketStatus.paused.color.opacity(0.14)) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
            in: .rect(cornerRadius: 16)
        )
    }
}
