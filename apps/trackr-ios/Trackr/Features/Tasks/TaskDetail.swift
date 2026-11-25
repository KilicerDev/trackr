import SwiftUI
import TrackrKit

/// A task's properties, description, checklist and comments — same layout
/// as the ticket detail.
struct TaskDetail: View {
    let taskID: API.Task.ID

    @Environment(Workspace.self) private var workspace
    /// Permissions + full author directory; the task itself comes from the
    /// store so list and detail never disagree.
    @State private var extras: API.TaskDetail?
    @State private var draft = ""
    @State private var isSending = false
    @State private var editError: String?

    private var store: TaskStore { workspace.tasks }
    private var canEdit: Bool { extras?.canEdit ?? false }

    var body: some View {
        if let task = store.task(id: taskID) {
            ScrollViewReader { proxy in
                DetailScroll {
                    header(task)
                    properties(task)
                    if let description = task.description, !description.isEmpty {
                        DetailSection(title: "Description") {
                            DetailCard {
                                MarkdownText(description)
                                    .font(.callout)
                                    .textSelection(.enabled)
                                    .padding(.vertical, 14)
                            }
                        }
                    }
                    if let checklist = task.checklist, !checklist.isEmpty {
                        ChecklistCard(items: checklist)
                    }
                    if let ticket = task.sourceTicket {
                        DetailSection(title: "Linked ticket") {
                            DetailCard {
                                HStack(spacing: 8) {
                                    Image(systemName: "lifepreserver").foregroundStyle(.secondary)
                                    Text(ticket.displayId).font(.mono(.footnote)).foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 13)
                            }
                        }
                    }
                    if let comments = task.comments, !comments.isEmpty {
                        DetailSection(title: "Comments", trailing: "\(comments.count)") {
                            VStack(spacing: 10) {
                                ForEach(Array(comments.enumerated()), id: \.offset) { _, comment in
                                    MessageCard(author: user(comment.user),
                                                timestamp: comment.createdAt ?? comment.date,
                                                text: comment.text)
                                }
                            }
                        }
                    }
                    Color.clear.frame(height: 1).id(Self.bottomID)
                }
                .composerBar(isShown: extras?.canComment == true) {
                    MessageComposer(text: $draft, publicPrompt: "Add a comment…", isSending: isSending) {
                        Task { await send(proxy: proxy) }
                    }
                }
            }
            .task {
                do { extras = try await store.detail(id: taskID) }
                catch where error.isCancellation {} // view restarted its task
                catch { editError = error.localizedDescription }
            }
            .errorAlert("Couldn't Update Task", message: $editError)
        }
    }

    // MARK: - Sections

    private func header(_ task: API.Task) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            DetailHeader(title: task.title) {
                KindLabel(text: task.taskType.label, systemImage: task.taskType.systemImage,
                          color: task.taskType.color)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    MenuPill(options: TaskStatus.allCases, current: task.taskStatus, label: \.label,
                             isEnabled: canEdit) { StatusDot(color: $0.color) } select: { status in
                        edit { try await store.setStatus(status, for: taskID) }
                    }
                    MenuPill(options: TaskPriority.allCases, current: task.taskPriority, label: \.label,
                             isEnabled: canEdit) { PriorityBars(priority: $0) } select: { priority in
                        edit { try await store.setPriority(priority, for: taskID) }
                    }
                    if let tags = task.tags { TagChips(tags: tags, size: .pill) }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func properties(_ task: API.Task) -> some View {
        DetailCard {
            DetailRow(label: "Project") {
                HStack(spacing: 8) {
                    ProjectIcon(key: task.project)
                    Text(workspace.projects.project(key: task.project)?.name ?? task.project)
                }
            }
            if task.due != nil {
                DetailDivider()
                DetailRow(label: "Due") { DueLabel(day: task.due, isClosed: task.taskStatus.isClosed) }
            }
            if let estimate = task.estimate {
                DetailDivider()
                DetailRow(label: "Estimate") {
                    Text(Duration.seconds(estimate * 60), format: .units(allowed: [.hours, .minutes], width: .narrow))
                        .font(.mono(.body))
                }
            }
            if let assignees = task.assignees, !assignees.isEmpty {
                DetailDivider()
                DetailRow(label: "Assignees") { PeopleLine(users: assignees.map(user)) }
            }
        }
    }

    // MARK: - Helpers

    private static let bottomID = "comments-bottom"

    private func send(proxy: ScrollViewProxy) async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await store.comment(on: taskID, body: text)
            draft = ""
            withAnimation { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
        } catch {
            editError = error.localizedDescription
        }
    }

    /// Runs a store edit; failures show the alert.
    private func edit(_ change: @escaping () async throws -> Void) {
        Task {
            do { try await change() }
            catch { editError = error.localizedDescription }
        }
    }

    private func user(_ id: String) -> API.DisplayUser? {
        extras?.authors[id] ?? store.users[id]
    }
}
