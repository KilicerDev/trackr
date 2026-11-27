import SwiftUI
import TrackrKit

/// Board card: status and priority pills and key, subject, the
/// organization, replies and last activity, assignees.
struct TicketCard: View {
    let ticket: API.Ticket
    let isSelected: Bool
    var showsOrganization = true

    @Environment(Workspace.self) private var workspace
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Pill(text: ticket.ticketStatus.label, tint: ticket.ticketStatus.tint, size: .small)
                Pill(text: ticket.ticketPriority.label, tint: ticket.isPressing ? .danger : .neutral, size: .small)
                Spacer(minLength: 6)
                Text(ticket.key)
                    .font(.geist(12.5))
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(1)
            }

            Text(ticket.subject)
                .font(.cardTitle)
                .foregroundStyle(ticket.ticketStatus.isClosed ? Palette.secondary : Palette.ink)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                TicketMeta(ticket: ticket, showsOrganization: showsOrganization).layoutPriority(1)
                Spacer(minLength: 4)
                AvatarStack(users: (ticket.assignees ?? []).map { workspace.tickets.users[$0] }, size: 28)
            }
        }
        .padding(14)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(isSelected ? Palette.limeDeep : Palette.cardBorder, lineWidth: isSelected ? 2 : 1)
        }
        .background {
            // Lime glow around the open card.
            RoundedRectangle(cornerRadius: Radius.card + 3)
                .fill(Palette.lime.opacity(isSelected ? 0.45 : 0))
                .padding(-3)
                .blur(radius: 3)
        }
        .scaleEffect(hovering ? 1.01 : 1)
        .onHover { hovering = $0 }
        .animation(Motion.respecting(Motion.snappy), value: isSelected)
        .animation(Motion.snappy, value: hovering)
        .accessibilityElement(children: .contain)
    }
}

/// The quiet facts line: organization, replies, last activity. Drops whole
/// pieces from the front when the row gets narrow.
struct TicketMeta: View {
    let ticket: API.Ticket
    var showsOrganization = true

    var body: some View {
        // Refresh "vor 5 Min" once a minute.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            ViewThatFits(in: .horizontal) {
                pieces(now: context.date, organization: showsOrganization)
                pieces(now: context.date, organization: false)
                pieces(now: context.date, organization: false, compact: true)
            }
            .font(.meta)
            .monospacedDigit()
            .lineLimit(1)
        }
    }

    private func pieces(now: Date, organization: Bool, compact: Bool = false) -> some View {
        HStack(spacing: 12) {
            if ticket.awaitsFirstResponse {
                HStack(spacing: 6) {
                    Circle().fill(Palette.waiting).frame(width: 7, height: 7)
                    if compact {
                        Text("Wartet auf Antwort").foregroundStyle(Palette.inkSoft)
                    } else {
                        Text(["Wartet auf erste Antwort", TicketFacts.relative(Timestamp.date(from: ticket.createdAt), now: now)]
                            .compactMap(\.self).joined(separator: " · "))
                            .foregroundStyle(Palette.inkSoft)
                    }
                }
                .fixedSize()
            }
            if organization, let name = ticket.orgName {
                HStack(spacing: 6) {
                    Circle().fill(Color(css: ticket.orgColor)).frame(width: 7, height: 7)
                    Text(name).foregroundStyle(Palette.inkSoft)
                }
                .fixedSize()
            }
            if let count = ticket.messageCount, count > 0 {
                label("bubble.left") { Text("\(count)").foregroundStyle(Palette.inkSoft) }
            }
            // The waiting line already says how old the ticket is.
            if !ticket.awaitsFirstResponse, let when = TicketFacts.relative(ticket.lastActivity, now: now) {
                label("clock") { Text(when).foregroundStyle(Palette.inkSoft) }
            }
        }
    }

    private func label<Content: View>(_ icon: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.secondary)
            content()
        }
        .fixedSize()
    }
}

// MARK: - List

/// Grouped rows: one rounded block per group, like the task list.
struct TicketListView: View {
    let tickets: [API.Ticket]
    let grouping: Grouping
    var sort: TicketSort = .urgency
    var showsOrganization = true
    let reload: () async -> Void
    let add: ((GroupKind) -> Void)?

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide

    var body: some View {
        let buckets = Bucket.make(tickets, by: grouping, titles: TicketsScreen.titles(workspace), order: sort.order)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                    VStack(alignment: .leading, spacing: 8) {
                        GroupHeader(kind: bucket.kind, title: bucket.title, count: bucket.items.count,
                                    add: add.map { add in { add(bucket.kind) } })
                            .padding(.horizontal, 12)

                        VStack(spacing: 0) {
                            ForEach(Array(bucket.items.enumerated()), id: \.element.id) { row, ticket in
                                TicketRow(ticket: ticket, isSelected: shell.selectedTicketID == ticket.id,
                                          showsOrganization: showsOrganization)
                                    .overlay(alignment: .top) {
                                        if row > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 44) }
                                    }
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        .background(Palette.surface, in: .rect(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.hairline))
                        .clipShape(.rect(cornerRadius: 18))
                    }
                    .staggeredAppear(index)
                }
            }
            .padding(.horizontal, isWide ? 0 : 16)
            .padding(.bottom, isWide ? 24 : dockClearance + 12)
            .animation(Motion.respecting(Motion.snappy), value: tickets.map(\.id))
        }
        .scrollIndicators(.hidden)
        .refreshable { await reload() }
    }
}

struct TicketRow: View {
    let ticket: API.Ticket
    let isSelected: Bool
    var showsOrganization = true

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide

    var body: some View {
        Button {
            animate(Motion.panel) { shell.selectedTicketID = shell.selectedTicketID == ticket.id ? nil : ticket.id }
        } label: {
            HStack(spacing: 12) {
                // Status ring: the color reads at a glance, filled once closed.
                Circle()
                    .strokeBorder(ticket.ticketStatus.tint.dot ?? Palette.tertiary, lineWidth: 2)
                    .background(Circle().fill(ticket.ticketStatus.isClosed ? (ticket.ticketStatus.tint.dot ?? Palette.tertiary) : .clear).padding(5))
                    .frame(width: 20, height: 20)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 5) {
                    Text(ticket.subject)
                        .font(.geist(15.5, .medium))
                        .foregroundStyle(ticket.ticketStatus.isClosed ? Palette.secondary : Palette.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 10) {
                        Text(ticket.key).font(.geist(12.5)).foregroundStyle(Palette.secondary).fixedSize()
                        TicketMeta(ticket: ticket, showsOrganization: showsOrganization && isWide)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                if isWide {
                    Pill(text: ticket.ticketPriority.label, tint: ticket.isPressing ? .danger : .neutral, size: .small)
                    Pill(text: ticket.ticketStatus.label, tint: ticket.ticketStatus.tint, size: .small)
                } else if ticket.ticketStatus == .waitingOnAgent {
                    Circle().fill(Palette.danger).frame(width: 7, height: 7)
                }
                AvatarStack(users: (ticket.assignees ?? []).map { workspace.tickets.users[$0] }, size: 26, ring: Palette.surface,
                            limit: isWide ? 3 : 1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
        .background(isSelected ? Palette.lime.opacity(0.28) : .clear)
        .animation(Motion.snappy, value: isSelected)
    }
}
