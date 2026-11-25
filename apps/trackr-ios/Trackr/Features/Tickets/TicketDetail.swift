import SwiftUI
import TrackrKit

/// A ticket's properties and its conversation, with a reply / internal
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
                Form {
                    header(ticket)
                    properties(ticket)
                    if let checklist = ticket.checklist, !checklist.isEmpty {
                        ChecklistSection(items: checklist)
                    }
                    if let linked = extras?.linkedTasks, !linked.isEmpty {
                        linkedTasks(linked)
                    }
                    conversation(ticket)
                }
                .scrollContentBackground(.hidden)
                .background(Color(.systemGroupedBackground))
                .safeAreaInset(edge: .bottom) {
                    if extras?.canComment == true { composer(proxy: proxy) }
                }
                .task { await loadExtras() }
            }
            .errorAlert("Couldn't Update Ticket", message: $editError)
        }
    }

    // MARK: - Sections

    private func header(_ ticket: API.Ticket) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label(ticket.ticketCategory.label, systemImage: "tag")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(ticket.ticketCategory.color)
                    Spacer()
                    Text(ticket.key).font(.mono(.subheadline)).foregroundStyle(.secondary)
                }
                Text(ticket.subject)
                    .font(.title2.weight(.semibold))
                    .textSelection(.enabled)
            }
            .padding(.vertical, 4)
        }
    }

    private func properties(_ ticket: API.Ticket) -> some View {
        Section {
            Picker(selection: .saving(ticket.ticketStatus, error: $editError) { try await store.setStatus($0, for: ticketID) }) {
                ForEach(TicketStatus.allCases) { Text($0.label).tag($0) }
            } label: {
                Label { Text("Status") } icon: { StatusDot(color: ticket.ticketStatus.color, size: 10) }
            }
            Picker(selection: .saving(ticket.ticketPriority, error: $editError) { try await store.setPriority($0, for: ticketID) }) {
                ForEach(TaskPriority.ticketCases) { Text($0.label).tag($0) }
            } label: {
                Label { Text("Priority") } icon: { PriorityBars(priority: ticket.ticketPriority) }
            }
            Picker(selection: .saving(ticket.ticketCategory, error: $editError) { try await store.setCategory($0, for: ticketID) }) {
                ForEach(TicketCategory.allCases) { Text($0.label).tag($0) }
            } label: {
                Label { Text("Category") } icon: { StatusDot(color: ticket.ticketCategory.color, size: 10) }
            }
            LabeledContent("Organization") {
                HStack(spacing: 6) {
                    Text(ticket.orgName ?? "")
                    StatusDot(color: Color(css: ticket.orgColor), size: 9)
                }
            }
            if let customer = ticket.customerId {
                LabeledContent("Customer") { person(customer) }
            }
            if let assignees = ticket.assignees, !assignees.isEmpty {
                LabeledContent("Assignees") {
                    VStack(alignment: .trailing, spacing: 6) {
                        ForEach(assignees, id: \.self) { person($0) }
                    }
                }
            }
            if let tags = ticket.tags, !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) { TagChips(tags: tags) }
            }
        }
        .disabled(!canEdit && extras != nil)
    }

    private func linkedTasks(_ tasks: [API.LinkedTask]) -> some View {
        Section("Linked Tasks") {
            ForEach(tasks) { task in
                HStack(spacing: 8) {
                    StatusDot(color: (TaskStatus(rawValue: task.status) ?? .todo).color)
                    Text(task.displayId).font(.mono()).foregroundStyle(.secondary)
                    Text(task.title).lineLimit(1)
                }
            }
        }
    }

    private func conversation(_ ticket: API.Ticket) -> some View {
        Section {
            if let description = ticket.description, !description.isEmpty {
                MessageRow(author: ticket.customerId.flatMap(user), timestamp: ticket.createdAt,
                           text: description, isInternal: false)
            }
            if let messages = extras?.messages {
                ForEach(messages) { message in
                    if message.isSystem {
                        SystemEventRow(message: message, author: message.authorId.flatMap(user))
                    } else {
                        MessageRow(author: message.authorId.flatMap(user), timestamp: message.createdAt,
                                   text: message.body, isInternal: message.isInternalNote)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            Color.clear.frame(height: 1).listRowBackground(Color.clear).id(Self.bottomID)
        } header: {
            HStack {
                Text("Conversation")
                Spacer()
                if let count = ticket.messageCount { Text("\(count)").font(.mono()) }
            }
        }
    }

    private func composer(proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 8) {
            if extras?.canInternalNote == true {
                Picker("Message Type", selection: $isInternal) {
                    Text("Reply").tag(false)
                    Text("Internal Note").tag(true)
                }
                .pickerStyle(.segmented)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(isInternal ? "Internal note…" : "Reply to customer…", text: $draft, axis: .vertical)
                    .lineLimit(1 ... 6)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 20))
                Button {
                    Task { await send(proxy: proxy) }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(isInternal ? TicketStatus.paused.color : .accentColor)
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
                .accessibilityLabel("Send")
            }
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 10 + tabBarInset) // stays above the iPad's floating tab bar
        .background(.bar)
    }

    // MARK: - Actions

    private static let bottomID = "conversation-bottom"

    private func loadExtras() async {
        do { extras = try await store.detail(id: ticketID) }
        catch where error.isCancellation {} // view restarted its task
        catch { editError = error.localizedDescription }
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

    private func person(_ id: String) -> some View {
        HStack(spacing: 6) {
            Text(user(id)?.name ?? "Unknown")
            AvatarView(user: user(id), size: 20)
        }
    }
}

/// One message: author, age, markdown body. Internal notes are tinted and
/// labelled so they're never mistaken for a customer-visible reply.
private struct MessageRow: View {
    let author: API.DisplayUser?
    let timestamp: String?
    let text: String
    let isInternal: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                AvatarView(user: author, size: 22)
                Text(author?.name ?? "Unknown").font(.subheadline.weight(.medium))
                if isInternal {
                    Label("Internal", systemImage: "lock.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(TicketStatus.paused.color)
                }
                Spacer()
                RelativeTime(timestamp: timestamp)
            }
            MarkdownText(text)
                .font(.callout)
                .textSelection(.enabled)
        }
        .padding(.vertical, 4)
        .listRowBackground(isInternal ? TicketStatus.paused.color.opacity(0.14) : nil)
    }
}

/// Status/priority/assignee changes as a quiet one-liner.
private struct SystemEventRow: View {
    let message: API.TicketMessage
    let author: API.DisplayUser?

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.2.circlepath")
            Text(summary)
            if let name = author?.name { Text("· \(name)") }
            Spacer()
            RelativeTime(timestamp: message.createdAt)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    /// Readable labels for known events; the server's text otherwise.
    private var summary: String {
        switch message.meta?.event {
        case "status_changed":
            if let to = message.meta?.to.flatMap(TicketStatus.init(rawValue:)) { return "Status → \(to.label)" }
        case "priority_changed":
            if let to = message.meta?.to.flatMap(TaskPriority.init(rawValue:)) { return "Priority → \(to.label)" }
        default:
            break
        }
        return message.body
    }
}
