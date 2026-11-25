import SwiftUI
import TrackrKit

/// A task's properties, description and comments — same calm layout as the
/// ticket detail.
struct TaskDetail: View {
    let taskID: API.Task.ID

    @Environment(Workspace.self) private var workspace
    /// Permissions + full author directory; the task itself comes from the
    /// store so list and detail never disagree.
    private var extras: API.TaskDetail? { store.details[taskID] }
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
                    Divider()
                    if canEdit || !(task.description ?? "").isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            DetailSectionHeader(title: "Description")
                            EditableDescription(text: task.description ?? "", isEnabled: canEdit) { text in
                                edit(TaskPatch(description: text)) { $0.description = text }
                            }
                        }
                    }
                    comments(task)
                    Color.clear.frame(height: 1).id(Self.bottomID)
                }
                .composerBar(isShown: extras?.canComment == true) {
                    MessageComposer(text: $draft, publicPrompt: "Add a comment…", isSending: isSending) {
                        Task { await send(proxy: proxy) }
                    }
                }
            }
            .task {
                // From memory if this task was opened within the last minute.
                do { try await store.loadDetail(id: taskID) }
                catch where error.isCancellation {} // view restarted its task
                catch { editError = error.localizedDescription }
            }
            .errorAlert("Couldn't Update Task", message: $editError)
        }
    }

    // MARK: - Sections

    /// "SIWEB-52 · Bug", title, status and priority pills.
    private func header(_ task: API.Task) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            DetailKicker(key: task.key) {
                Menu(task.taskType.label) {
                    ForEach(TaskType.allCases) { type in
                        Button(type.label, systemImage: type.systemImage) {
                            edit(TaskPatch(type: type)) { $0.type = type.rawValue }
                        }
                    }
                }
                .disabled(!canEdit)
            }
            EditableTitle(text: task.title, isEnabled: canEdit) { title in
                edit(TaskPatch(title: title)) { $0.title = title }
            }
            HStack(spacing: 8) {
                MenuPill(options: TaskStatus.allCases, current: task.taskStatus, label: \.label,
                         isEnabled: canEdit) { StatusDot(color: $0.color) } select: { status in
                    edit(TaskPatch(status: status)) { $0.status = status.rawValue }
                }
                MenuPill(options: TaskPriority.allCases, current: task.taskPriority, label: \.label,
                         isEnabled: canEdit) { PriorityBars(priority: $0) } select: { priority in
                    edit(TaskPatch(priority: priority)) { $0.priority = priority.rawValue }
                }
            }
            .padding(.top, 4)
        }
    }

    /// Project, dates, estimate, assignees, source ticket, tags, checklist.
    private func properties(_ task: API.Task) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PropertyRow(label: "Project") {
                HStack(spacing: 8) {
                    ProjectIcon(key: task.project)
                    Text(workspace.projects.project(key: task.project)?.name ?? task.project)
                }
                .lineLimit(1)
            }
            PropertyRow(label: "Due", alignment: .center) {
                DateValue(day: task.due, urgency: (task.taskStatus.isClosed, true), isEnabled: canEdit) { change in
                    edit(TaskPatch(due: change)) {
                        if case .set(let day) = change { $0.due = day } else { $0.due = nil }
                    }
                }
            }
            // Plans the task into *my* week — needs only read access.
            PropertyRow(label: "Planned", alignment: .center) {
                DateValue(day: task.plannedFor, isEnabled: extras != nil) { change in
                    edit(TaskPatch(plannedFor: change)) {
                        if case .set(let day) = change { $0.plannedFor = day } else { $0.plannedFor = nil }
                    }
                }
            }
            PropertyRow(label: "Estimate", alignment: .center) {
                EstimateValue(minutes: task.estimate, isEnabled: canEdit) { change in
                    edit(TaskPatch(estimate: change)) {
                        if case .set(let minutes) = change { $0.estimate = minutes } else { $0.estimate = nil }
                    }
                }
            }
            PropertyRow(label: (task.assignees?.count ?? 0) > 1 ? "Assignees" : "Assignee") {
                AssigneesMenu(selected: task.assignees ?? [], candidates: extras?.assignableUsers ?? [],
                              user: user, isEnabled: canEdit) { ids in
                    edit(TaskPatch(assigneeIds: ids)) { $0.assignees = ids }
                }
            }
            if let ticket = task.sourceTicket {
                PropertyRow(label: "Ticket") {
                    Text(ticket.displayId).font(.mono(.footnote)).foregroundStyle(.secondary)
                }
            }
            PropertyRow(label: "Tags", alignment: .center) {
                EditableTags(tags: task.tags ?? [], isEnabled: canEdit) { tags in
                    edit(TaskPatch(tags: tags)) { $0.tags = tags }
                }
            }
            PropertyRow(label: "Checklist") {
                EditableChecklist(items: task.checklist ?? [], isEnabled: canEdit) { items in
                    edit(TaskPatch(checklist: items)) { $0.checklist = items }
                }
            }
        }
    }

    @ViewBuilder
    private func comments(_ task: API.Task) -> some View {
        if let comments = task.comments, !comments.isEmpty {
            VStack(alignment: .leading, spacing: 20) {
                DetailSectionHeader(title: "Comments", trailing: "\(comments.count)")
                ForEach(Array(comments.enumerated()), id: \.offset) { _, comment in
                    MessageRow(author: user(comment.user), timestamp: comment.createdAt ?? comment.date,
                               text: comment.text)
                }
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

    /// Optimistic store edit; a refusal rolls back and shows the alert.
    private func edit(_ patch: TaskPatch, apply: @escaping (inout API.Task) -> Void) {
        Task {
            do { try await store.edit(taskID, patch, apply: apply) }
            catch { editError = error.localizedDescription }
        }
    }

    private func user(_ id: String) -> API.DisplayUser? {
        extras?.displayUser(id) ?? store.users[id]
    }
}
