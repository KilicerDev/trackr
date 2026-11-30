//
//  "Offene To-dos als Aufgaben" — every picked to-do of a note becomes a
//  task in one project, assigned to me and linked to the note (its meeting).
//  Afterwards each to-do is ticked and ends in "  ·  KEY-12", like on the web.
//

import SwiftUI
import TrackrKit

struct TodoTasksModal: View {
    let request: TodoTasksRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide

    @State private var projectKey: String?
    @State private var picked: Set<String> = []
    @State private var projectMenu = false
    @State private var isCreating = false
    @State private var progress = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Offene To-dos als Aufgaben").font(.geist(13)).foregroundStyle(Palette.secondary)
                    Spacer()
                    IconButton(systemImage: "xmark", size: 36, label: "Schließen") { close() }
                }

                Text(Format.count(request.todos.count, "offenes To-do", "offene To-dos"))
                    .font(.panelTitle)
                    .tracking(-0.5)
                    .foregroundStyle(Palette.ink)

                Text("Jedes gewählte To-do wird eine Aufgabe für dich. Im Dokument wird es abgehakt und mit der Aufgabe verlinkt.")
                    .font(.geist(14))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                projectChip

                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(request.todos.enumerated()), id: \.element.id) { index, todo in
                            row(todo)
                                .overlay(alignment: .top) {
                                    if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 44) }
                                }
                        }
                    }
                    .background(Palette.surface, in: .rect(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.hairline))
                    .clipShape(.rect(cornerRadius: 16))
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 320)
            }
            .padding(.horizontal, isWide ? 24 : 20)
            .padding(.top, isWide ? 20 : 18)
            .padding(.bottom, 20)

            footer
        }
        .frame(maxWidth: isWide ? 620 : .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
        .clipShape(.rect(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.rim))
        .floatingShadow(1.6)
        .padding(isWide ? 24 : 8)
        .onAppear {
            picked = Set(request.todos.map(\.id))
            projectKey = request.projectKey.flatMap { key in projects.contains { $0.key == key } ? key : nil }
        }
    }

    // MARK: - Parts

    private var projectChip: some View {
        Button { projectMenu = true } label: {
            FieldChip(title: project?.name ?? "Projekt wählen", isSet: project != nil) {
                Circle().fill(Color(css: project?.color)).frame(width: 8, height: 8)
            }
        }
        .buttonStyle(.press)
        .popup(isPresented: $projectMenu, width: 320) {
            SearchPicker(
                items: projects,
                isSelected: { $0?.key == projectKey },
                title: \.name,
                searchText: \.key,
                placeholder: "Projekt suchen",
                emptyText: "Kein Projekt gefunden"
            ) { p in
                Circle().fill(Color(css: p.color)).frame(width: 8, height: 8).frame(width: 18)
            } pick: { p in
                projectMenu = false
                animate { projectKey = p?.key }
            }
        }
    }

    private func row(_ todo: EditorCommands.Todo) -> some View {
        let isOn = picked.contains(todo.id)
        return Button {
            animate(Motion.snappy) {
                if isOn { picked.remove(todo.id) } else { picked.insert(todo.id) }
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isOn ? Palette.ink : Palette.tertiary)
                    .frame(width: 22)
                Text(todo.text)
                    .font(.body15)
                    .foregroundStyle(isOn ? Palette.ink : Palette.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
        .disabled(isCreating)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if isCreating {
                Text("\(progress) von \(picked.count)…")
                    .font(.geist(13)).foregroundStyle(Palette.secondary).monospacedDigit()
            }
            Spacer()
            SoftButton(title: "Abbrechen", height: 46) { close() }
            InkButton(title: picked.count == 1 ? "1 Aufgabe erstellen" : "\(picked.count) Aufgaben erstellen",
                      trailingIcon: "arrow.right", isBusy: isCreating, height: 46) { create() }
                .opacity(canCreate ? 1 : 0.5)
                .animation(Motion.snappy, value: canCreate)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Palette.canvas.opacity(0.7), in: .rect) // square: the card clips the bottom corners
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    // MARK: - Data

    private var projects: [API.Project] {
        workspace.projects.projects
            .filter { ![.archived, .cancelled, .completed].contains($0.projectStatus) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var project: API.Project? { projectKey.flatMap(workspace.projects.project(key:)) }

    private var canCreate: Bool { !isCreating && projectKey != nil && !picked.isEmpty }

    // MARK: - Actions

    private func close() {
        guard !isCreating else { return }
        animate(Motion.panel) { shell.todoTasks = nil }
    }

    /// One task per picked to-do, in document order. Stops at the first
    /// failure; the to-dos that made it are still ticked and linked.
    private func create() {
        guard let projectKey else {
            projectMenu = true
            return
        }
        guard canCreate else { return }
        isCreating = true
        progress = 0
        let me = workspace.me?.user.id
        let todos = request.todos.filter { picked.contains($0.id) }
        Task {
            var links: [EditorCommands.TodoLink] = []
            var failure: Error?
            for todo in todos {
                do {
                    let created = try await workspace.tasks.create(NewTask(
                        title: String(todo.text.prefix(300)), projectKey: projectKey,
                        assigneeIds: me.map { [$0] }, sourceNoteId: request.noteID
                    ))
                    links.append(.init(itemID: todo.itemID, label: created.displayId,
                                       href: "/tasks?task=\(created.displayId)"))
                    progress += 1
                } catch {
                    failure = error
                    break
                }
            }
            request.complete(links)
            isCreating = false
            if let failure {
                overlays.error(failure)
            } else {
                overlays.toast(links.count == 1 ? "1 Aufgabe erstellt" : "\(links.count) Aufgaben erstellt", tone: .success)
            }
            animate(Motion.panel) { shell.todoTasks = nil }
        }
    }
}
