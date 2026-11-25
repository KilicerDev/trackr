import SwiftUI
import TrackrKit

struct TaskDetail: View {
    let taskID: API.Task.ID

    @Environment(Workspace.self) private var workspace
    /// Permissions + full author directory; the task itself comes from the
    /// store so list and detail never disagree.
    @State private var extras: API.TaskDetail?
    @State private var editError: String?

    private var store: TaskStore { workspace.tasks }
    private var canEdit: Bool { extras?.canEdit ?? false }

    var body: some View {
        if let task = store.task(id: taskID) {
            Form {
                header(task)
                properties(task)
                if let tags = task.tags, !tags.isEmpty {
                    Section("Tags") { TagLine(tags: tags) }
                }
                if let description = task.description, !description.isEmpty {
                    Section("Description") { MarkdownText(description) }
                }
                if let checklist = task.checklist, !checklist.isEmpty {
                    checklistSection(checklist)
                }
                if let comments = task.comments, !comments.isEmpty {
                    commentsSection(comments)
                }
            }
            .navigationTitle(task.key)
            .navigationBarTitleDisplayMode(.inline)
            .task { extras = try? await store.detail(id: taskID) }
            .errorAlert("Couldn't Update Task", message: $editError)
        }
    }

    // MARK: - Sections

    private func header(_ task: API.Task) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label(task.taskType.label, systemImage: task.taskType.systemImage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(task.taskType.color)
                Text(task.title)
                    .font(.title2.weight(.semibold))
                    .textSelection(.enabled)
            }
            .padding(.vertical, 4)
        }
    }

    private func properties(_ task: API.Task) -> some View {
        Section {
            Picker(selection: edit(task.taskStatus) { try await store.setStatus($0, for: taskID) }) {
                ForEach(TaskStatus.allCases) { Text($0.label).tag($0) }
            } label: {
                Label { Text("Status") } icon: { StatusDot(color: task.taskStatus.color, size: 10) }
            }
            Picker(selection: edit(task.taskPriority) { try await store.setPriority($0, for: taskID) }) {
                ForEach(TaskPriority.allCases) { Text($0.label).tag($0) }
            } label: {
                Label { Text("Priority") } icon: { PriorityBars(priority: task.taskPriority) }
            }
            LabeledContent("Project") {
                Text(task.project).font(.mono(.body))
            }
            if task.due != nil {
                LabeledContent("Due") { DueLabel(day: task.due, isClosed: task.taskStatus.isClosed) }
            }
            if let estimate = task.estimate {
                LabeledContent("Estimate") {
                    Text(Duration.seconds(estimate * 60), format: .units(allowed: [.hours, .minutes], width: .narrow))
                        .font(.mono(.body))
                }
            }
            if let assignees = task.assignees, !assignees.isEmpty {
                LabeledContent("Assignees") {
                    VStack(alignment: .trailing, spacing: 6) {
                        ForEach(assignees, id: \.self) { id in
                            HStack(spacing: 6) {
                                Text(user(id)?.name ?? "Unknown")
                                AvatarView(user: user(id), size: 20)
                            }
                        }
                    }
                }
            }
        }
        .disabled(!canEdit && extras != nil)
    }

    private func checklistSection(_ items: [API.ChecklistEntry]) -> some View {
        Section {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Label {
                    Text(item.text)
                        .strikethrough(item.done, color: .secondary)
                        .foregroundStyle(item.done ? .secondary : .primary)
                } icon: {
                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(item.done ? TaskStatus.done.color : .secondary)
                }
            }
        } header: {
            HStack {
                Text("Checklist")
                Spacer()
                Text("\(items.count { $0.done })/\(items.count)").font(.mono())
            }
        }
    }

    private func commentsSection(_ comments: [API.TaskComment]) -> some View {
        Section("Comments") {
            ForEach(Array(comments.enumerated()), id: \.offset) { _, comment in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        AvatarView(user: user(comment.user), size: 20)
                        Text(user(comment.user)?.name ?? "Unknown").font(.subheadline.weight(.medium))
                        Spacer()
                        if let date = Day.date(from: comment.date) {
                            Text(date, format: .dateTime.day().month(.abbreviated))
                                .font(.mono())
                                .foregroundStyle(.secondary)
                        }
                    }
                    MarkdownText(comment.text)
                        .font(.callout)
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Helpers

    private func user(_ id: String) -> API.DisplayUser? {
        extras?.authors[id] ?? store.users[id]
    }

    /// Binding that writes through the store and surfaces failures.
    private func edit<Value>(_ value: Value, _ save: @escaping (Value) async throws -> Void) -> Binding<Value> {
        Binding(get: { value }, set: { newValue in
            Task {
                do { try await save(newValue) }
                catch { editError = error.localizedDescription }
            }
        })
    }
}

/// Tags as small tinted capsules; scrolls sideways when they don't fit.
private struct TagLine: View {
    let tags: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { chips }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { chips }
            }
        }
    }

    private var chips: some View {
        ForEach(tags, id: \.self) { tag in
            Text(tag)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.tint.opacity(0.12), in: .capsule)
                .foregroundStyle(.tint)
        }
    }
}
