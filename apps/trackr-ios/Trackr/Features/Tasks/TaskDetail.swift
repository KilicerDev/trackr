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
                    Section("Tags") {
                        ScrollView(.horizontal, showsIndicators: false) { TagChips(tags: tags) }
                    }
                }
                if let description = task.description, !description.isEmpty {
                    Section("Description") { MarkdownText(description) }
                }
                if let checklist = task.checklist, !checklist.isEmpty {
                    ChecklistSection(items: checklist)
                }
                if let comments = task.comments, !comments.isEmpty {
                    commentsSection(comments)
                }
            }
            // Solid grouped background: in the inspector the default glass
            // washes out the section cards.
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .task { extras = try? await store.detail(id: taskID) }
            .errorAlert("Couldn't Update Task", message: $editError)
        }
    }

    // MARK: - Sections

    private func header(_ task: API.Task) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label(task.taskType.label, systemImage: task.taskType.systemImage)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(task.taskType.color)
                    Spacer()
                    Text(task.key).font(.mono(.subheadline)).foregroundStyle(.secondary)
                }
                Text(task.title)
                    .font(.title2.weight(.semibold))
                    .textSelection(.enabled)
            }
            .padding(.vertical, 4)
        }
    }

    private func properties(_ task: API.Task) -> some View {
        Section {
            Picker(selection: .saving(task.taskStatus, error: $editError) { try await store.setStatus($0, for: taskID) }) {
                ForEach(TaskStatus.allCases) { Text($0.label).tag($0) }
            } label: {
                Label { Text("Status") } icon: { StatusDot(color: task.taskStatus.color, size: 10) }
            }
            Picker(selection: .saving(task.taskPriority, error: $editError) { try await store.setPriority($0, for: taskID) }) {
                ForEach(TaskPriority.allCases) { Text($0.label).tag($0) }
            } label: {
                Label { Text("Priority") } icon: { PriorityBars(priority: task.taskPriority) }
            }
            LabeledContent("Project") {
                HStack(spacing: 8) {
                    Text(workspace.projects.project(key: task.project)?.name ?? task.project)
                    ProjectIcon(key: task.project)
                }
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
}
