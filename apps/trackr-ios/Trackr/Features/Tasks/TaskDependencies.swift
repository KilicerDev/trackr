//
//  "Voraussetzungen": tasks of the same project that must be done first
//  (web parity: the Inspector's dependencies). A blocked task stays
//  editable — it's a hint, not a lock. Below, read-only, the tasks that
//  wait on this one.
//

import SwiftUI
import TrackrKit

struct TaskDependencies: View {
    let task: API.Task
    let canEdit: Bool
    let edit: TaskEdit

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @State private var picking = false

    private var prerequisites: [API.TaskLink] { task.dependsOn ?? [] }
    private var dependents: [API.TaskLink] { task.dependents ?? [] }
    private var isBlocked: Bool { prerequisites.contains { !$0.taskStatus.isClosed } }

    var body: some View {
        if canEdit || !prerequisites.isEmpty || !dependents.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Voraussetzungen").font(.label14).foregroundStyle(Palette.ink)
                    if isBlocked {
                        HStack(spacing: 6) {
                            Circle().fill(Palette.waiting).frame(width: 7, height: 7)
                            Text("Wartet auf \(prerequisites.count { !$0.taskStatus.isClosed })")
                                .font(.geist(13)).foregroundStyle(Palette.secondary)
                        }
                        .transition(.opacity)
                    }
                }
                .padding(.bottom, 2)
                .animation(Motion.respecting(Motion.snappy), value: isBlocked)

                ForEach(prerequisites) { link in
                    row(link, removable: canEdit)
                }
                if canEdit { addButton }

                if !dependents.isEmpty {
                    Text("Blockiert")
                        .font(.geist(13, .medium)).foregroundStyle(Palette.secondary)
                        .padding(.top, 8)
                    ForEach(dependents) { link in
                        row(link, removable: false)
                    }
                }
            }
        }
    }

    // MARK: - Parts

    private func row(_ link: API.TaskLink, removable: Bool) -> some View {
        HStack(spacing: 10) {
            Button { open(link) } label: {
                HStack(spacing: 10) {
                    Circle()
                        .strokeBorder(link.taskStatus.tint.dot ?? Palette.tertiary, lineWidth: 2)
                        .background(Circle().fill(link.taskStatus.isClosed ? (link.taskStatus.tint.dot ?? Palette.tertiary) : .clear).padding(4))
                        .frame(width: 18, height: 18)
                    Text(link.key).font(.geist(13.5, .medium)).foregroundStyle(Palette.secondary).fixedSize()
                    Text(link.title)
                        .font(.body15)
                        .foregroundStyle(link.taskStatus.isClosed ? Palette.secondary : Palette.ink)
                        .strikethrough(link.taskStatus == .done, color: Palette.tertiary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.pressSoft)
            .accessibilityLabel("\(link.key) \(link.title), \(link.taskStatus.label)")

            if removable {
                Button { remove(link) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityLabel("\(link.key) entfernen")
            }
        }
        .frame(minHeight: 36)
    }

    private var addButton: some View {
        Button { picking = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                Text("Voraussetzung hinzufügen").font(.geist(14.5))
            }
            .foregroundStyle(Palette.secondary)
            .frame(minHeight: 36)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .popup(isPresented: $picking, width: 340) {
            SearchPicker(
                items: candidates,
                isSelected: { _ in false },
                title: { "\($0.key)  \($0.title)" },
                placeholder: "Aufgabe suchen",
                emptyText: "Keine passende Aufgabe in diesem Projekt"
            ) { candidate in
                Circle().fill(candidate.taskStatus.tint.dot ?? Palette.tertiary).frame(width: 8, height: 8).frame(width: 18)
            } pick: { picked in
                picking = false
                if let picked { add(picked) }
            }
            .task { await loadProjectTasks() }
        }
    }

    // MARK: - Data

    /// Same project, still open, not this task, not already a prerequisite
    /// and not waiting on this one (that would be a cycle; the server checks
    /// deeper ones).
    private var candidates: [API.Task] {
        let taken = Set(prerequisites.map(\.id) + dependents.map(\.id) + [task.id])
        return workspace.tasks.tasks
            .filter { $0.project == task.project && !taken.contains($0.id) && !$0.taskStatus.isClosed }
            .sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
    }

    /// My task list may hold only my tasks; the project's workspace read
    /// brings the rest of its tasks into the store.
    private func loadProjectTasks() async {
        guard let id = workspace.projects.project(key: task.project)?.id else { return }
        await workspace.projectDetails.load(id)
    }

    // MARK: - Actions

    private func add(_ picked: API.Task) {
        let link = API.TaskLink(id: picked.id, key: picked.key, title: picked.title, status: picked.status)
        save(prerequisites + [link])
    }

    private func remove(_ link: API.TaskLink) {
        save(prerequisites.filter { $0.id != link.id })
    }

    private func save(_ links: [API.TaskLink]) {
        edit(TaskPatch(dependsOnIds: links.map(\.id))) {
            $0.dependsOn = links.isEmpty ? nil : links
            $0.blocked = links.contains { !$0.taskStatus.isClosed }
        }
    }

    private func open(_ link: API.TaskLink) {
        Task {
            if workspace.tasks.task(id: link.id) == nil { try? await workspace.tasks.refreshDetail(id: link.id) }
            // Task panels also live in Woche and Projekte — stay there.
            if [.tasks, .week, .projects].contains(shell.section) {
                animate(Motion.panel) { shell.selectedTaskID = link.id }
            } else {
                shell.showTask(link.id)
            }
        }
    }
}
