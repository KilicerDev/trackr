import SwiftUI
import TrackrKit

/// A ticket's properties and its conversation, with the reply / internal
/// note composer pinned to the bottom.
struct TicketDetail: View {
    let ticketID: API.Ticket.ID

    @Environment(Workspace.self) private var workspace
    @Environment(\.floatingTabBarInset) private var tabBarInset
    /// Messages, permissions, authors. The ticket itself comes from the
    /// store so list and detail never disagree.
    @State private var extras: API.TicketDetail?
    @State private var draft = ""
    @State private var isInternal = false
    @State private var isSending = false
    @State private var editError: String?

    private var store: TicketStore { workspace.tickets }
    private var canEdit: Bool { extras?.canEdit ?? false }

    var body: some View {
        if let ticket = store.ticket(id: ticketID) {
            ScrollViewReader { proxy in
                DetailScroll {
                    header(ticket)
                    properties(ticket)
                    if let checklist = ticket.checklist, !checklist.isEmpty {
                        ChecklistCard(items: checklist)
                    }
                    if let linked = extras?.linkedTasks, !linked.isEmpty {
                        linkedTasks(linked)
                    }
                    conversation(ticket)
                }
                // Native bottom bar for the composer, without its edge fade:
                // the field alone floats over the conversation.
                .safeAreaBar(edge: .bottom) {
                    if extras?.canComment == true { composer(proxy: proxy) }
                }
                .scrollEdgeEffectHidden(true, for: .bottom)
                .task { await loadExtras() }
            }
            .errorAlert("Couldn't Update Ticket", message: $editError)
        }
    }

    // MARK: - Sections

    private func header(_ ticket: API.Ticket) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            DetailHeader(title: ticket.subject) {
                Menu {
                    ForEach(TicketCategory.allCases) { category in
                        Button(category.label) { edit { try await store.setCategory(category, for: ticketID) } }
                    }
                } label: {
                    KindLabel(text: ticket.ticketCategory.label, systemImage: "tag",
                              color: ticket.ticketCategory.color, showsChevron: canEdit)
                }
                .disabled(!canEdit)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    MenuPill(options: TicketStatus.allCases, current: ticket.ticketStatus, label: \.label,
                             isEnabled: canEdit) { StatusDot(color: $0.color) } select: { status in
                        edit { try await store.setStatus(status, for: ticketID) }
                    }
                    MenuPill(options: TaskPriority.ticketCases, current: ticket.ticketPriority, label: \.label,
                             isEnabled: canEdit) { PriorityBars(priority: $0) } select: { priority in
                        edit { try await store.setPriority(priority, for: ticketID) }
                    }
                    if let tags = ticket.tags { TagChips(tags: tags, size: .pill) }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func properties(_ ticket: API.Ticket) -> some View {
        DetailCard {
            DetailRow(label: "Organization") {
                HStack(spacing: 6) {
                    Text(ticket.orgName ?? "")
                    StatusDot(color: Color(css: ticket.orgColor))
                }
            }
            if let customer = ticket.customerId {
                DetailDivider()
                DetailRow(label: "Customer") {
                    HStack(spacing: 8) {
                        AvatarView(user: user(customer), size: 22)
                        Text(user(customer)?.name ?? "Unknown")
                    }
                }
            }
            if let assignees = ticket.assignees, !assignees.isEmpty {
                DetailDivider()
                DetailRow(label: "Assignees") { PeopleLine(users: assignees.map(user)) }
            }
        }
    }

    private func linkedTasks(_ tasks: [API.LinkedTask]) -> some View {
        DetailSection(title: tasks.count == 1 ? "Linked task" : "Linked tasks") {
            DetailCard {
                ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                    if index > 0 { DetailDivider() }
                    HStack(spacing: 8) {
                        StatusDot(color: (TaskStatus(rawValue: task.status) ?? .todo).color)
                        Text(task.displayId).font(.mono(.footnote)).foregroundStyle(.secondary)
                        Text(task.title).lineLimit(1)
                    }
                    .padding(.vertical, 13)
                }
            }
        }
    }

    private func conversation(_ ticket: API.Ticket) -> some View {
        DetailSection(title: "Conversation", trailing: ticket.messageCount.map(String.init)) {
            VStack(spacing: 10) {
                if let description = ticket.description, !description.isEmpty {
                    MessageCard(author: ticket.customerId.flatMap(user), badge: "Customer",
                                timestamp: ticket.createdAt, text: description)
                }
                if let messages = extras?.messages {
                    ForEach(ConversationItem.group(messages)) { item in
                        switch item {
                        case .message(let message):
                            MessageCard(
                                author: message.authorId.flatMap(user),
                                badge: message.authorId == ticket.customerId ? "Customer" : nil,
                                timestamp: message.createdAt,
                                text: message.body,
                                isInternal: message.isInternalNote
                            )
                        case .events(let events):
                            SystemEventsRow(events: events, user: user)
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding()
                }
                Color.clear.frame(height: 1).id(Self.bottomID)
            }
        }
    }

    private func composer(proxy: ScrollViewProxy) -> some View {
        MessageComposer(
            text: $draft,
            isInternal: extras?.canInternalNote == true ? $isInternal : nil,
            isSending: isSending
        ) {
            Task { await send(proxy: proxy) }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 8 + tabBarInset) // stays above the iPad's floating tab bar
    }

    // MARK: - Actions

    private static let bottomID = "conversation-bottom"

    private func loadExtras() async {
        do { extras = try await store.detail(id: ticketID) }
        catch where error.isCancellation {} // view restarted its task
        catch { editError = error.localizedDescription }
    }

    /// Runs a store edit; failures show the alert.
    private func edit(_ change: @escaping () async throws -> Void) {
        Task {
            do { try await change() }
            catch { editError = error.localizedDescription }
        }
    }

    private func send(proxy: ScrollViewProxy) async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await store.reply(to: ticketID, body: text, internal: isInternal)
            draft = ""
            await loadExtras()
            withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
        } catch {
            editError = error.localizedDescription
        }
    }

    // MARK: - Helpers

    private func user(_ id: String) -> API.DisplayUser? {
        extras?.authors[id] ?? store.users[id]
    }
}

/// Messages with runs of system events folded into one entry.
private enum ConversationItem: Identifiable {
    case message(API.TicketMessage)
    case events([API.TicketMessage])

    var id: String {
        switch self {
        case .message(let message): message.id
        case .events(let events): "events-\(events.first?.id ?? "")"
        }
    }

    static func group(_ messages: [API.TicketMessage]) -> [ConversationItem] {
        var items: [ConversationItem] = []
        for message in messages {
            if message.isSystem {
                if case .events(let run) = items.last {
                    items[items.count - 1] = .events(run + [message])
                } else {
                    items.append(.events([message]))
                }
            } else {
                items.append(.message(message))
            }
        }
        return items
    }
}

/// A run of status/priority/assignee changes as one quiet line —
/// "Max Muster changed status, priority and assignees · 4d" — that
/// expands to the individual changes.
private struct SystemEventsRow: View {
    let events: [API.TicketMessage]
    let user: (String) -> API.DisplayUser?
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text(summary).lineLimit(2).multilineTextAlignment(.leading)
                    RelativeTime(timestamp: events.last?.createdAt)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    Spacer(minLength: 0)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if isExpanded {
                ForEach(events) { event in
                    HStack(spacing: 6) {
                        Text(detail(event))
                        Spacer()
                        RelativeTime(timestamp: event.createdAt)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 20)
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
    }

    private var summary: String {
        let names = orderedUnique(events.compactMap { $0.authorId.flatMap(user)?.name })
        let order = ["status", "priority", "category", "assignees"]
        let fields = orderedUnique(events.map { field($0.meta?.event) })
            .sorted { (order.firstIndex(of: $0) ?? order.count) < (order.firstIndex(of: $1) ?? order.count) }
        let who = names.isEmpty ? "Someone" : names.formatted(.list(type: .and))
        return "\(who) changed \(fields.formatted(.list(type: .and)))"
    }

    private func field(_ event: String?) -> String {
        switch event {
        case "status_changed": "status"
        case "priority_changed": "priority"
        case "category_changed": "category"
        case "assigned", "unassigned": "assignees"
        default: "the ticket"
        }
    }

    /// Readable labels for known events; the server's text otherwise.
    private func detail(_ event: API.TicketMessage) -> String {
        switch event.meta?.event {
        case "status_changed":
            if let to = event.meta?.to.flatMap(TicketStatus.init(rawValue:)) { return "Status → \(to.label)" }
        case "priority_changed":
            if let to = event.meta?.to.flatMap(TaskPriority.init(rawValue:)) { return "Priority → \(to.label)" }
        default:
            break
        }
        return event.body
    }

    private func orderedUnique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
