import SwiftUI
import TrackrKit

/// A task's properties, description, checklist and comments — same layout
/// as the ticket detail.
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
                    if canEdit || !(task.description ?? "").isEmpty {
                        EditableDescription(text: task.description ?? "", isEnabled: canEdit) { text in
                            edit(TaskPatch(description: text)) { $0.description = text }
                        }
                    }
                    if canEdit || !(task.checklist ?? []).isEmpty {
                        EditableChecklistCard(items: task.checklist ?? [], isEnabled: canEdit) { items in
                            edit(TaskPatch(checklist: items)) { $0.checklist = items }
                        }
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
                // From memory if this task was opened within the last minute.
                do { try await store.loadDetail(id: taskID) }
                catch where error.isCancellation {} // view restarted its task
                catch { editError = error.localizedDescription }
            }
            .errorAlert("Couldn't Update Task", message: $editError)
        }
    }

    // MARK: - Sections

    private func header(_ task: API.Task) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            DetailHeader {
                Menu {
                    ForEach(TaskType.allCases) { type in
                        Button(type.label, systemImage: type.systemImage) {
                            edit(TaskPatch(type: type)) { $0.type = type.rawValue }
                        }
                    }
                } label: {
                    KindLabel(text: task.taskType.label, systemImage: task.taskType.systemImage,
                              color: task.taskType.color, showsChevron: canEdit)
                }
                .disabled(!canEdit)
            } title: {
                EditableTitle(text: task.title, isEnabled: canEdit) { title in
                    edit(TaskPatch(title: title)) { $0.title = title }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    MenuPill(options: TaskStatus.allCases, current: task.taskStatus, label: \.label,
                             isEnabled: canEdit) { StatusDot(color: $0.color) } select: { status in
                        edit(TaskPatch(status: status)) { $0.status = status.rawValue }
                    }
                    MenuPill(options: TaskPriority.allCases, current: task.taskPriority, label: \.label,
                             isEnabled: canEdit) { PriorityBars(priority: $0) } select: { priority in
                        edit(TaskPatch(priority: priority)) { $0.priority = priority.rawValue }
                    }
                    EditableTags(tags: task.tags ?? [], isEnabled: canEdit) { tags in
                        edit(TaskPatch(tags: tags)) { $0.tags = tags }
                    }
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
            DetailDivider()
            DateRow(label: "Due", day: task.due, urgency: (task.taskStatus.isClosed, true),
                    isEnabled: canEdit) { change in
                edit(TaskPatch(due: change)) {
                    if case .set(let day) = change { $0.due = day } else { $0.due = nil }
                }
            }
            DetailDivider()
            // Plans the task into *my* week — needs only read access.
            DateRow(label: "Planned", day: task.plannedFor, isEnabled: extras != nil) { change in
                edit(TaskPatch(plannedFor: change)) {
                    if case .set(let day) = change { $0.plannedFor = day } else { $0.plannedFor = nil }
                }
            }
            DetailDivider()
            EstimateRow(minutes: task.estimate, isEnabled: canEdit) { change in
                edit(TaskPatch(estimate: change)) {
                    if case .set(let minutes) = change { $0.estimate = minutes } else { $0.estimate = nil }
                }
            }
            DetailDivider()
            AssigneesRow(selected: task.assignees ?? [], candidates: extras?.assignableUsers ?? [],
                         user: user, isEnabled: canEdit) { ids in
                edit(TaskPatch(assigneeIds: ids)) { $0.assignees = ids }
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
