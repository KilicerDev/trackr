//
//  The one form for creating a task — from the tasks board ("+") and from
//  a ticket ("Create Task"). Compact: what it is (title, description, the
//  source ticket), where it goes (project, type, priority, assignees), one
//  Create button. A centered card on iPad, a bottom sheet on iPhone.
//

import SwiftUI
import TrackrKit

/// Where a task created from a ticket comes from.
struct SourceTicket {
    let key: String
    var organization: String?
}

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
    /// The ticket this task comes from, shown as "From ticket SIWEB-9 · Org".
    var sourceTicket: SourceTicket?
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
        Group {
            if isWideWindow { wideLayout } else { compactLayout }
        }
        // iPad: the wide two-pane card ("page" size; a form sheet is capped
        // near 580pt), height fitted to the content. iPhone: a bottom sheet
        // exactly as tall as the form (sizing doesn't apply there).
        .presentationSizing(.page.fitted(horizontal: false, vertical: true))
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

    // MARK: - Layouts

    /// iPad / unfolded Duo: what the task is on the left (white), where it
    /// goes on the right (grey) with the Create button.
    private var wideLayout: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text("New task")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                titleField(font: .title2.weight(.bold))
                descriptionField(font: .body, lines: 6 ... 14)
                Spacer(minLength: 12)
                if let source = sourceTicket {
                    sourceLine(source).font(.footnote)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(.secondarySystemGroupedBackground))

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Details").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    closeButton
                }
                propertiesCard
                Spacer(minLength: 16)
                createButton
            }
            .padding(20)
            .frame(width: 360)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.panelBackground)
        }
        .frame(idealHeight: 520)
        .frame(minHeight: 480)
    }

    /// iPhone: one column, sized to its content.
    private var compactLayout: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("New task").font(.headline)
                Spacer()
                closeButton
            }
            DetailCard {
                VStack(alignment: .leading, spacing: 8) {
                    titleField(font: .subheadline.weight(.semibold))
                    descriptionField(font: .footnote, lines: 1 ... 4)
                    if let source = sourceTicket {
                        sourceLine(source).font(.caption2)
                    }
                }
                .padding(.vertical, 14)
            }
            propertiesCard
            createButton
        }
        .padding(18)
        .padding(.top, 6)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.panelBackground.ignoresSafeArea())
    }

    // MARK: - Pieces

    private var closeButton: some View {
        Button("Cancel", systemImage: "xmark", role: .cancel) { dismiss() }
            .labelStyle(.iconOnly)
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
            .frame(width: 30, height: 30)
            .background(Color(.tertiarySystemFill), in: .circle)
            .buttonStyle(.plain)
    }

    private func titleField(font: Font) -> some View {
        TextField("Task title", text: $draft.title, axis: .vertical)
            .font(font)
            .focused($focus, equals: .title)
            // Titles are one paragraph: Return moves on to the description
            // instead of adding a line break.
            .onChange(of: draft.title) {
                if draft.title.contains("\n") {
                    draft.title = draft.title.replacingOccurrences(of: "\n", with: "")
                    focus = .description
                }
            }
    }

    private func descriptionField(font: Font, lines: ClosedRange<Int>) -> some View {
        TextField("Add a description…", text: $draft.description, axis: .vertical)
            .font(font)
            .foregroundStyle(.secondary)
            .lineLimit(lines)
            .focused($focus, equals: .description)
    }

    private func sourceLine(_ source: SourceTicket) -> some View {
        Label {
            if let org = source.organization {
                Text("From ticket \(Text(source.key).font(.mono(.caption)).foregroundStyle(.primary)) · \(org)")
            } else {
                Text("From ticket \(Text(source.key).font(.mono(.caption)).foregroundStyle(.primary))")
            }
        } icon: {
            Image(systemName: "link")
        }
        .foregroundStyle(.secondary)
    }

    private var propertiesCard: some View {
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
                    Text("Choose").foregroundStyle(.secondary)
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
    }

    private var createButton: some View {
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
