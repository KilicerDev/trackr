import SwiftUI
import TrackrKit

/// Turns a ticket into a linked task. Title, description and priority are
/// taken from the ticket; the project has to be picked. The server carries
/// the checklist over, shares attachments and leaves an internal note on
/// the ticket.
struct CreateTaskFromTicketSheet: View {
    let ticket: API.Ticket
    let assignable: [API.PickerUser]
    /// Called with the new task's key (e.g. "SIWEB-60") after it's created.
    let created: (String) -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var description = ""
    @State private var projectKey: String?
    @State private var type: TaskType = .task
    @State private var priority: TaskPriority = .medium
    @State private var assignees: Set<String> = []
    @State private var isCreating = false
    @State private var error: String?

    private var projects: [API.Project] {
        workspace.projects.projects
            .filter { ![.archived, .cancelled, .completed].contains($0.projectStatus) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var canCreate: Bool {
        !isCreating && projectKey != nil && !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title, axis: .vertical)
                        .font(.headline)
                    TextField("Description", text: $description, axis: .vertical)
                        .lineLimit(3 ... 8)
                }
                Section {
                    Picker("Project", selection: $projectKey) {
                        Text("Choose…").tag(String?.none)
                        ForEach(projects) { project in
                            Label {
                                Text(project.name)
                            } icon: {
                                ProjectIcon(key: project.key)
                            }
                            .tag(Optional(project.key))
                        }
                    }
                    Picker("Type", selection: $type) {
                        ForEach(TaskType.allCases) { Label($0.label, systemImage: $0.systemImage).tag($0) }
                    }
                    Picker("Priority", selection: $priority) {
                        ForEach(TaskPriority.allCases) { Text($0.label).tag($0) }
                    }
                }
                if !assignable.isEmpty {
                    Section("Assignees") {
                        ForEach(assignable) { person in
                            Button { toggle(person.id) } label: {
                                HStack(spacing: 10) {
                                    AvatarView(user: API.DisplayUser(name: person.name, color: person.color), size: 24)
                                    Text(person.name).foregroundStyle(.primary)
                                    Spacer()
                                    if assignees.contains(person.id) {
                                        Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
                                    }
                                }
                            }
                        }
                    }
                }
                Section {
                    Label("The checklist and attachments come along; the ticket gets an internal note linking the task.",
                          systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Create Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button("Create") { Task { await create() } }
                            .disabled(!canCreate)
                    }
                }
            }
            .errorAlert("Couldn't Create Task", message: $error)
        }
        .onAppear {
            title = ticket.subject
            description = ticket.description ?? ""
            priority = ticket.ticketPriority
            type = ticket.ticketCategory == .technicalIssue ? .bug
                : ticket.ticketCategory == .featureRequest ? .feature : .task
        }
    }

    private func toggle(_ id: String) {
        if assignees.contains(id) { assignees.remove(id) } else { assignees.insert(id) }
    }

    private func create() async {
        guard let projectKey else { return }
        isCreating = true
        defer { isCreating = false }
        do {
            let task = try await workspace.tickets.createTask(from: ticket.id, TaskFromTicket(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                projectKey: projectKey,
                description: description.isEmpty ? nil : description,
                priority: priority,
                type: type,
                assigneeIds: assignees.isEmpty ? nil : Array(assignees)
            ))
            created(task.displayId)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
