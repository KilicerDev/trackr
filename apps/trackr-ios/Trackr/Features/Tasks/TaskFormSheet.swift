//
//  The one form for creating a task — from the tasks board ("+") and from
//  a ticket ("Create Task"). Compact: what it is (title, description, the
//  source ticket), where it goes (project, type, priority, assignees), one
//  Create button. A centered card on iPad, a bottom sheet on iPhone.
//

import SwiftUI
import TrackrKit

/// The fields the form edits.
struct TaskDraft {
    var title = ""
    var description = ""
    var projectKey: String?
    var type: TaskType = .task
    var priority: TaskPriority = .none
    var assignees: [String] = []
}

struct TaskFormSheet: View {
    /// Key of the ticket this task comes from ("SIWEB-9"), shown as a link line.
    var sourceTicketKey: String?
    let initial: TaskDraft
    /// People who may be assigned, for the chosen project (nil = none yet).
    let candidates: (String?) -> [API.PickerUser]
    /// Creates the task; throwing keeps the form open and shows the error.
    let submit: (TaskDraft) async throws -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isWideWindow) private var isWideWindow
    /// The project picked last time, so a run of new tasks keeps it.
    @AppStorage("tasks.new.lastProject") private var lastProject = ""

    @State private var draft = TaskDraft()
    /// Measured form height: the iPhone sheet is exactly that tall.
    @State private var contentHeight: CGFloat = 480
    @State private var isCreating = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case title, description }

    private var projects: [API.Project] {
        workspace.projects.projects
            .filter { ![.archived, .cancelled, .completed].contains($0.projectStatus) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var people: [API.PickerUser] { candidates(draft.projectKey) }

    private var canCreate: Bool {
        !isCreating && draft.projectKey != nil && !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("New task").font(.headline)
                Spacer()
                Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
                    .labelStyle(.iconOnly)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color(.secondarySystemGroupedBackground), in: .circle)
                    .buttonStyle(.plain)
            }

            DetailCard {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Task title", text: $draft.title, axis: .vertical)
                        .font(.subheadline.weight(.semibold))
                        .focused($focus, equals: .title)
                        // Titles are one paragraph: Return moves on to the
                        // description instead of adding a line break.
                        .onChange(of: draft.title) {
                            if draft.title.contains("\n") {
                                draft.title = draft.title.replacingOccurrences(of: "\n", with: "")
                                focus = .description
                            }
                        }
                    TextField("Add a description…", text: $draft.description, axis: .vertical)
                        .focused($focus, equals: .description)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1 ... 4)
                    if let sourceTicketKey {
                        Label {
                            Text("From ticket \(Text(sourceTicketKey).font(.mono(.caption2)).foregroundStyle(.primary))")
                        } icon: {
                            Image(systemName: "link")
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 14)
            }

            DetailCard {
                MenuRow(label: "Project", isEnabled: !projects.isEmpty) {
                    ForEach(projects) { project in
                        Button(project.name) { pick(project) }
                    }
                } value: {
                    if let key = draft.projectKey {
                        HStack(spacing: 6) {
                            ProjectIcon(key: key, size: 16)
                            Text(workspace.projects.project(key: key)?.name ?? key)
                        }
                    } else if projects.isEmpty {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Choose").foregroundStyle(Color.brand).fontWeight(.medium)
                    }
                }
                DetailDivider()
                MenuRow(label: "Type") {
                    ForEach(TaskType.allCases) { type in
                        Button(type.label, systemImage: type.systemImage) { draft.type = type }
                    }
                } value: {
                    Label(draft.type.label, systemImage: draft.type.systemImage)
                        .labelStyle(.titleAndIcon)
                }
                DetailDivider()
                MenuRow(label: "Priority") {
                    ForEach(TaskPriority.allCases) { priority in
                        Button(priority.label) { draft.priority = priority }
                    }
                } value: {
                    HStack(spacing: 6) {
                        PriorityBars(priority: draft.priority)
                        Text(draft.priority.label)
                    }
                }
                DetailDivider()
                MenuRow(label: "Assignees", isEnabled: !people.isEmpty) {
                    ForEach(people) { person in
                        Toggle(person.name, isOn: Binding(
                            get: { draft.assignees.contains(person.id) },
                            set: { on in
                                draft.assignees = on ? draft.assignees + [person.id] : draft.assignees.filter { $0 != person.id }
                            }
                        ))
                    }
                } value: {
                    if draft.assignees.isEmpty {
                        Text("None").foregroundStyle(.secondary)
                    } else {
                        PeopleLine(users: draft.assignees.map(displayUser))
                    }
                }
                .menuActionDismissBehavior(.disabled)
            }

            Button {
                Task { await create() }
            } label: {
                Group {
                    if isCreating { ProgressView().tint(.white) } else { Text("Create task") }
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(canCreate ? .white : .secondary)
                .background(canCreate ? AnyShapeStyle(Color.brand) : AnyShapeStyle(.fill.tertiary), in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(!canCreate)
        }
        .padding(18)
        .padding(.top, 6)
        // Ideal width for the fitted iPad card; the iPhone sheet is full width.
        .frame(minWidth: 320, idealWidth: 420, maxWidth: 420)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.panelBackground.ignoresSafeArea())
        // iPad: a card sized to the form. iPhone: a bottom sheet as tall as it.
        .presentationSizing(.fitted)
        .presentationDetents([.height(contentHeight)])
        // The grabber belongs to the iPhone bottom sheet, not the iPad card.
        .presentationDragIndicator(isWideWindow ? .hidden : .visible)
        .errorAlert("Couldn't Create Task", message: $error)
        // The project list may have failed at launch (server unreachable).
        .task {
            await workspace.loadDirectoriesIfNeeded()
            if draft.projectKey == nil, projects.count == 1 { draft.projectKey = projects.first?.key }
        }
        .onAppear {
            draft = initial
            if draft.projectKey == nil {
                draft.projectKey = projects.first { $0.key == lastProject }?.key
                    ?? (projects.count == 1 ? projects.first?.key : nil)
            }
            if draft.title.isEmpty { focus = .title }
        }
    }

    // MARK: - Actions

    private func pick(_ project: API.Project) {
        draft.projectKey = project.key
        // Assignable people can differ per project.
        let allowed = Set(candidates(project.key).map(\.id))
        draft.assignees = draft.assignees.filter(allowed.contains)
    }

    private func displayUser(_ id: String) -> API.DisplayUser? {
        people.first { $0.id == id }.map { API.DisplayUser(name: $0.name, color: $0.color) }
            ?? workspace.tasks.users[id]
    }

    private func create() async {
        guard canCreate else { return }
        isCreating = true
        defer { isCreating = false }
        var final = draft
        final.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await submit(final)
            if let key = final.projectKey { lastProject = key }
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// "Label ……… value ⌃⌄" row whose value opens a menu.
private struct MenuRow<Items: View, Value: View>: View {
    let label: LocalizedStringKey
    var isEnabled = true
    @ViewBuilder let items: () -> Items
    @ViewBuilder let value: () -> Value

    var body: some View {
        DetailRow(label: label) {
            Menu {
                items()
            } label: {
                HStack(spacing: 6) {
                    value()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .font(.subheadline)
                .foregroundStyle(.primary)
            }
            .tint(.primary)
            .disabled(!isEnabled)
        }
    }
}
