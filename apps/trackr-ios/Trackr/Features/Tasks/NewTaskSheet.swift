import SwiftUI
import TrackrKit

/// Create a task. Laid out like the task detail — an empty task to fill
/// in: type, title, pills (project, status, priority, tags), the
/// properties card, description and checklist. Only title and project are
/// required.
struct NewTaskSheet: View {
    /// Called with the new task's id after it's created.
    let created: (API.Task.ID) -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    /// The project picked last time, so a run of new tasks keeps it.
    @AppStorage("tasks.new.lastProject") private var lastProject = ""

    @State private var title = ""
    @State private var type: TaskType = .task
    @State private var projectKey: String?
    @State private var status: TaskStatus = .todo
    @State private var priority: TaskPriority = .none
    @State private var tags: [String] = []
    @State private var due: String?
    @State private var plannedFor: String?
    @State private var estimate: Int?
    @State private var assignees: [String] = []
    @State private var description = ""
    @State private var checklist: [API.ChecklistEntry] = []
    @State private var isCreating = false
    @State private var error: String?
    @FocusState private var isTitleFocused: Bool

    private var projects: [API.Project] {
        workspace.projects.projects
            .filter { ![.archived, .cancelled, .completed].contains($0.projectStatus) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var project: API.Project? { projectKey.flatMap(workspace.projects.project(key:)) }

    /// Assignable people: the chosen project's members.
    private var candidates: [API.PickerUser] {
        (project?.members ?? []).map { member in
            API.PickerUser(id: member.id, name: member.name,
                           color: workspace.tasks.users[member.id]?.color ?? "")
        }
    }

    private var canCreate: Bool {
        !isCreating && projectKey != nil && !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            DetailScroll {
                header
                properties
                DetailSection(title: "Description") {
                    DetailCard {
                        TextField("Add a description…", text: $description, axis: .vertical)
                            .lineLimit(3 ... 12)
                            .font(.callout)
                            .padding(.vertical, 14)
                    }
                }
                EditableChecklistCard(items: checklist, isEnabled: true) { checklist = $0 }
            }
            .background(Color.panelBackground.ignoresSafeArea())
            .navigationTitle("New Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button("Create", systemImage: "checkmark") { Task { await create() } }
                            .buttonStyle(.glassProminent)
                            .disabled(!canCreate)
                    }
                }
            }
            .errorAlert("Couldn't Create Task", message: $error)
        }
        .onAppear {
            if projectKey == nil {
                projectKey = projects.first { $0.key == lastProject }?.key
                    ?? (projects.count == 1 ? projects.first?.key : nil)
            }
            isTitleFocused = true
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            DetailHeader {
                Menu {
                    ForEach(TaskType.allCases) { option in
                        Button(option.label, systemImage: option.systemImage) { type = option }
                    }
                } label: {
                    KindLabel(text: type.label, systemImage: type.systemImage, color: type.color, showsChevron: true)
                }
            } title: {
                TextField("Task title", text: $title, axis: .vertical)
                    .font(.title2.weight(.bold))
                    .focused($isTitleFocused)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    projectPill
                    MenuPill(options: TaskStatus.allCases, current: status, label: \.label) {
                        StatusDot(color: $0.color)
                    } select: { status = $0 }
                    MenuPill(options: TaskPriority.allCases, current: priority, label: \.label) {
                        PriorityBars(priority: $0)
                    } select: { priority = $0 }
                    EditableTags(tags: tags, isEnabled: true) { tags = $0 }
                }
            }
            .scrollClipDisabled()
        }
    }

    /// Required: shows "Project" in the accent until one is picked.
    private var projectPill: some View {
        Menu {
            ForEach(projects) { project in
                Button {
                    projectKey = project.key
                    // Members differ per project.
                    assignees = assignees.filter { id in project.members?.contains { $0.id == id } == true }
                } label: {
                    if project.key == projectKey {
                        Label(project.name, systemImage: "checkmark")
                    } else {
                        Text(project.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if let project {
                    ProjectIcon(key: project.key, size: 18)
                    Text(project.name).font(.subheadline.weight(.medium))
                } else {
                    Image(systemName: "square.stack.3d.up")
                    Text("Project").font(.subheadline.weight(.medium))
                }
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(project == nil ? Color.brand : .primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(.secondarySystemGroupedBackground), in: .capsule)
        }
        .tint(.primary)
    }

    private var properties: some View {
        DetailCard {
            DateRow(label: "Due", day: due, isEnabled: true) { change in
                if case .set(let day) = change { due = day } else { due = nil }
            }
            DetailDivider()
            DateRow(label: "Planned", day: plannedFor, isEnabled: true) { change in
                if case .set(let day) = change { plannedFor = day } else { plannedFor = nil }
            }
            DetailDivider()
            EstimateRow(minutes: estimate, isEnabled: true) { change in
                if case .set(let minutes) = change { estimate = minutes } else { estimate = nil }
            }
            DetailDivider()
            AssigneesRow(selected: assignees, candidates: candidates, user: user,
                         isEnabled: project != nil) { assignees = $0 }
        }
    }

    // MARK: - Actions

    private func user(_ id: String) -> API.DisplayUser? {
        workspace.tasks.users[id] ?? candidates.first { $0.id == id }.map { API.DisplayUser(name: $0.name, color: $0.color) }
    }

    private func create() async {
        guard let projectKey else { return }
        isCreating = true
        defer { isCreating = false }
        do {
            let task = try await workspace.tasks.create(NewTask(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                projectKey: projectKey,
                description: description.isEmpty ? nil : description,
                status: status,
                priority: priority,
                type: type,
                due: due,
                plannedFor: plannedFor,
                estimate: estimate,
                tags: tags.isEmpty ? nil : tags,
                assigneeIds: assignees.isEmpty ? nil : assignees
            ), checklist: checklist)
            lastProject = projectKey
            created(task.id)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
