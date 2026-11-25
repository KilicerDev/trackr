import SwiftUI
import TrackrKit

/// A ticket's properties and its conversation, with the reply / internal
/// note composer pinned to the bottom.
struct TicketDetail: View {
    let ticketID: API.Ticket.ID
    /// Opens the "create task from this ticket" form. The screen presents
    /// it: a sheet from inside the inspector is capped to its narrow width.
    var createTask: () -> Void = {}

    @Environment(Workspace.self) private var workspace
    @Environment(\.isWideWindow) private var isWideWindow
    @State private var isCreatingTask = false
    /// Messages, permissions, authors. The ticket itself comes from the
    /// store so list and detail never disagree.
    private var extras: API.TicketDetail? { store.details[ticketID] }
    @State private var draft = ""
    @State private var isInternal = false
    @State private var isSending = false
    @State private var isEditingDescription = false
    @State private var editError: String?

    private var store: TicketStore { workspace.tickets }
    private var canEdit: Bool { extras?.canEdit ?? false }

    var body: some View {
        if let ticket = store.ticket(id: ticketID) {
            ScrollViewReader { proxy in
                DetailScroll {
                    header(ticket)
                    properties(ticket)
                    Divider()
                    conversation(ticket)
                }
                .composerBar(isShown: extras?.canComment == true) { composer(proxy: proxy) }
                .task { await loadExtras() }
            }
            .toolbar {
                // Team only (same check as internal notes).
                if extras?.canInternalNote == true {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Create Task", systemImage: "checkmark.circle.badge.plus") {
                            // iPad: the screen shows the wide form; iPhone:
                            // over this sheet (a screen sheet would replace it).
                            if isWideWindow { createTask() } else { isCreatingTask = true }
                        }
                    }
                }
            }
            .sheet(isPresented: $isCreatingTask) { TicketTaskForm(ticket: ticket) }
            .errorAlert("Couldn't Update Ticket", message: $editError)
        }
    }

    // MARK: - Sections

    /// "SIWEB-9 · Technical Issue", title, status and priority pills.
    private func header(_ ticket: API.Ticket) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            DetailKicker(key: ticket.key) {
                Menu(ticket.ticketCategory.label) {
                    ForEach(TicketCategory.allCases) { category in
                        Button(category.label) { edit { try await store.setCategory(category, for: ticketID) } }
                    }
                }
                .disabled(!canEdit)
            }
            EditableTitle(text: ticket.subject, isEnabled: canEdit) { subject in
                edit { try await store.edit(ticketID, TicketPatch(subject: subject)) { $0.subject = subject } }
            }
            HStack(spacing: 8) {
                MenuPill(options: TicketStatus.allCases, current: ticket.ticketStatus, label: \.label,
                         isEnabled: canEdit) { StatusDot(color: $0.color) } select: { status in
                    edit { try await store.setStatus(status, for: ticketID) }
                }
                MenuPill(options: TaskPriority.ticketCases, current: ticket.ticketPriority, label: \.label,
                         isEnabled: canEdit) { PriorityBars(priority: $0) } select: { priority in
                    edit { try await store.setPriority(priority, for: ticketID) }
                }
            }
            .padding(.top, 4)
        }
    }

    /// Customer, assignees, linked tasks, tags, checklist.
    private func properties(_ ticket: API.Ticket) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let customer = ticket.customerId {
                PropertyRow(label: "Customer") {
                    HStack(spacing: 8) {
                        AvatarView(user: user(customer), size: 24)
                        Text(user(customer)?.name ?? "Unknown").layoutPriority(1)
                        if let org = ticket.orgName {
                            Text(org).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                }
            }
            PropertyRow(label: (ticket.assignees?.count ?? 0) > 1 ? "Assignees" : "Assignee") {
                AssigneesMenu(selected: ticket.assignees ?? [], candidates: extras?.assignableUsers ?? [],
                              user: user, isEnabled: canEdit) { ids in
                    edit { try await store.edit(ticketID, TicketPatch(assigneeIds: ids)) { $0.assignees = ids } }
                }
            }
            if let linked = extras?.linkedTasks, !linked.isEmpty {
                PropertyRow(label: linked.count == 1 ? "Task" : "Tasks") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(linked) { task in
                            HStack(spacing: 8) {
                                StatusDot(color: (TaskStatus(rawValue: task.status) ?? .todo).color)
                                Text(task.displayId).font(.mono(.footnote)).foregroundStyle(.secondary)
                                Text(task.title)
                            }
                            .lineLimit(1)
                        }
                    }
                }
            }
            PropertyRow(label: "Tags", alignment: .center) {
                EditableTags(tags: ticket.tags ?? [], isEnabled: canEdit) { tags in
                    edit { try await store.edit(ticketID, TicketPatch(tags: tags)) { $0.tags = tags } }
                }
            }
            // Open to every participant, not only agents.
            PropertyRow(label: "Checklist") {
                EditableChecklist(items: ticket.checklist ?? [], isEnabled: extras != nil) { items in
                    edit { try await store.setChecklist(items, for: ticketID) }
                }
            }
        }
    }

    private func conversation(_ ticket: API.Ticket) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            DetailSectionHeader(title: "Conversation", trailing: ticket.messageCount.map(String.init))
            if let description = ticket.description, !description.isEmpty {
                // The ticket's description opens the conversation; agents
                // edit it from its long-press menu.
                MessageRow(author: ticket.customerId.flatMap(user), role: "Customer",
                           timestamp: ticket.createdAt, text: description)
                    .contextMenu {
                        if canEdit {
                            Button("Edit Description", systemImage: "pencil") { isEditingDescription = true }
                        }
                    }
                    .sheet(isPresented: $isEditingDescription) {
                        TextEditSheet(title: "Description", text: description) { text in
                            edit { try await store.edit(ticketID, TicketPatch(description: text)) { $0.description = text } }
                        }
                    }
            }
            if let messages = extras?.messages {
                ForEach(ConversationItem.group(messages)) { item in
                    switch item {
                    case .message(let message):
                        MessageRow(
                            author: message.authorId.flatMap(user),
                            role: message.authorId == ticket.customerId ? "Customer" : nil,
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

    private func composer(proxy: ScrollViewProxy) -> some View {
        MessageComposer(
            text: $draft,
            isInternal: extras?.canInternalNote == true ? $isInternal : nil,
            isSending: isSending
        ) {
            Task { await send(proxy: proxy) }
        }
    }

    // MARK: - Actions

    private static let bottomID = "conversation-bottom"

    /// From memory if this ticket was opened within the last minute.
    private func loadExtras() async {
        do { try await store.loadDetail(id: ticketID) }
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
            try await store.reply(to: ticketID, body: text, internal: isInternal) // refetches the thread
            draft = ""
            withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
        } catch {
            editError = error.localizedDescription
        }
    }

    // MARK: - Helpers

    private func user(_ id: String) -> API.DisplayUser? {
        extras?.displayUser(id) ?? store.users[id]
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
                    RelativeTime(timestamp: events.last?.createdAt, style: .compact)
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
                        RelativeTime(timestamp: event.createdAt, style: .compact)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 20)
                }
            }
        }
        .padding(.vertical, 2)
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
