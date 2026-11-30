//
//  "Was ist zu tun?" — the new-task card. Project chip on top, big title,
//  description, then one row of property chips: solid when set, dashed
//  while still an invitation. Centered on wide windows, docked to the
//  bottom (above the keyboard) on phones.
//

import SwiftUI
import TrackrKit

struct NewTaskModal: View {
    let request: NewTaskRequest

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide
    /// The project picked last time, so a run of new tasks keeps it.
    @AppStorage("tasks.new.lastProject") private var lastProject = ""

    @State private var title = ""
    @State private var description = ""
    @State private var projectKey: String?
    @State private var status: TaskStatus = .todo
    @State private var priority: TaskPriority = .medium
    @State private var assignees: [String] = []
    @State private var due: String?
    @State private var estimate: Int?
    @State private var tags: [String] = []
    @State private var files: [UploadFile] = []
    @State private var isCreating = false
    @State private var shake = 0
    /// Cancelled or created: nothing to keep on the way out.
    @State private var isFinished = false
    @State private var isRestored = false

    @State private var menu: Menu?
    @FocusState private var focus: Field?

    private enum Field { case title, description }
    private enum Menu { case project, status, priority, people, due, estimate, tags }

    /// Per source, so a draft started from one meeting never shows up for another.
    private var draftKey: String { "task|\(request.sourceNoteID ?? "")" }

    private struct Draft {
        var title, description: String
        var projectKey: String?
        var status: TaskStatus
        var priority: TaskPriority
        var assignees: [String]
        var due: String?
        var estimate: Int?
        var tags: [String]
        var files: [UploadFile]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                topRow
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Was ist zu tun?", text: $title, axis: .vertical)
                        .font(.panelTitle)
                        .tracking(-0.5)
                        .foregroundStyle(Palette.ink)
                        .focused($focus, equals: .title)
                        .submitLabel(.next)
                        .onChange(of: title) {
                            if title.contains("\n") {
                                title = title.replacingOccurrences(of: "\n", with: "")
                                focus = .description
                            }
                        }
                        .keyframeAnimator(initialValue: 0.0, trigger: shake) { view, x in
                            view.offset(x: x)
                        } keyframes: { _ in
                            KeyframeTrack {
                                SpringKeyframe(-7, duration: 0.07)
                                SpringKeyframe(7, duration: 0.07)
                                SpringKeyframe(-4, duration: 0.07)
                                SpringKeyframe(0, duration: 0.1)
                            }
                        }
                    TextField("Beschreibung, Kontext, Links…", text: $description, axis: .vertical)
                        .font(.body15)
                        .foregroundStyle(Palette.inkSoft)
                        .lineLimit(isWide ? 3 ... 10 : 2 ... 6)
                        .focused($focus, equals: .description)
                }
                chips
            }
            .padding(.horizontal, isWide ? 24 : 20)
            .padding(.top, isWide ? 20 : 18)
            .padding(.bottom, 20)

            footer
        }
        .frame(maxWidth: isWide ? 700 : .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.panel))
        .clipShape(.rect(cornerRadius: Radius.panel))
        .overlay(RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Palette.rim))
        .floatingShadow(1.6)
        .padding(isWide ? 24 : 8)
        .onAppear(perform: setUp)
        .onDisappear(perform: keepDraft)
        .task { await workspace.loadDirectoriesIfNeeded() }
    }

    // MARK: - Parts

    private var topRow: some View {
        HStack(spacing: 10) {
            Button { menu = .project } label: {
                HStack(spacing: 7) {
                    Circle().fill(Color(css: project?.color)).frame(width: 8, height: 8)
                    Text(project?.name ?? "Projekt wählen")
                        .font(.geist(14, .semibold))
                        .foregroundStyle(project == nil ? Palette.secondary : Palette.ink)
                        .lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.secondary)
                }
                .padding(.horizontal, 13)
                .frame(height: 36)
                .background(Palette.fill, in: .capsule)
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.project), width: 320) {
                SearchPicker(
                    items: projects,
                    isSelected: { $0?.key == projectKey },
                    title: \.name,
                    searchText: \.key,
                    placeholder: "Projekt suchen",
                    emptyText: "Kein Projekt gefunden"
                ) { project in
                    Circle().fill(Color(css: project.color)).frame(width: 8, height: 8).frame(width: 18)
                } pick: { project in
                    guard let project else { return }
                    menu = nil
                    animate {
                        projectKey = project.key
                        // Keep only people who are members of the new project.
                        let ids = Set(people.map(\.id))
                        assignees = assignees.filter(ids.contains)
                    }
                }
            }

            Text("Neue Aufgabe").font(.geist(13)).foregroundStyle(Palette.secondary)
            Spacer()
            IconButton(systemImage: "xmark", size: 36, label: "Schließen") { close() }
        }
    }

    private var chips: some View {
        FlowLayout(spacing: 8) {
            Button { menu = .status } label: {
                FieldChip(title: status.label, isSet: true) {
                    Circle().fill(status.tint.dot ?? status.color).frame(width: 7, height: 7)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.status), width: 230) {
                PopupList(title: "Status", options: TaskStatus.workflowOrder, isSelected: { $0 == status }, label: \.label) { s in
                    Circle().fill(s.tint.dot ?? s.color).frame(width: 8, height: 8).frame(width: 18)
                } select: { s in
                    menu = nil
                    animate { status = s }
                }
            }

            Button { menu = .priority } label: {
                FieldChip(title: priority == .none ? "Priorität" : priority.label, isSet: priority != .none) {
                    PriorityBars(priority: priority)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.priority), width: 220) {
                PopupList(title: "Priorität", options: TaskPriority.allCases.reversed(), isSelected: { $0 == priority },
                          label: \.label) { PriorityBars(priority: $0).frame(width: 18) } select: { p in
                    menu = nil
                    animate { priority = p }
                }
            }

            Button { menu = .people } label: {
                FieldChip(title: peopleTitle, isSet: !assignees.isEmpty) {
                    if assignees.isEmpty {
                        Image(systemName: "person").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
                    } else {
                        AvatarStack(users: assignees.map(displayUser), size: 22, ring: Palette.fill)
                    }
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.people), width: 280) {
                PeoplePopup(candidates: people, selected: assignees) { ids in animate { assignees = ids } }
            }

            Button { menu = .due } label: {
                FieldChip(title: Format.day(due) ?? "Fällig am", isSet: due != nil) {
                    Image(systemName: "calendar").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(due == nil ? Palette.secondary : Palette.ink)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.due), width: 300) {
                CalendarPopup(day: due) { day in
                    menu = nil
                    animate { due = day }
                }
            }

            Button { menu = .estimate } label: {
                FieldChip(title: estimate.map { Format.duration(minutes: $0) } ?? "Schätzung", isSet: estimate != nil) {
                    Image(systemName: "clock").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(estimate == nil ? Palette.secondary : Palette.ink)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.estimate), width: 290) {
                DurationPopup(minutes: estimate) { minutes in
                    menu = nil
                    animate { estimate = minutes }
                }
            }

            Button { menu = .tags } label: {
                FieldChip(title: tags.isEmpty ? "Tags" : tags.joined(separator: ", "), isSet: !tags.isEmpty) {
                    Image(systemName: "bookmark").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(tags.isEmpty ? Palette.secondary : Palette.ink)
                }
            }
            .buttonStyle(.press)
            .popup(isPresented: binding(.tags), width: 290) {
                TagsPopup(tags: tags, suggestions: knownTags) { tags = $0 }
            }

            FilePickerButton(pick: { picked in animate { files += picked } }) {
                FieldChip(title: files.isEmpty ? "Dateien" : Format.count(files.count, "Datei", "Dateien"), isSet: !files.isEmpty, showsChevron: false) {
                    Image(systemName: "paperclip").font(.system(size: 12, weight: .medium))
                        .foregroundStyle(files.isEmpty ? Palette.secondary : Palette.ink)
                }
            }

            ForEach(files) { file in
                Button {
                    animate { files.removeAll { $0.id == file.id } }
                } label: {
                    Pill(text: file.name, trailingIcon: "xmark")
                        .frame(maxWidth: 220)
                }
                .buttonStyle(.press)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: files)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if isRestored { DraftRestoredNote(clear: clearDraft) }
            Spacer()
            SoftButton(title: "Abbrechen", height: 46) { cancel() }
            InkButton(title: "Aufgabe erstellen", trailingIcon: "arrow.right", isBusy: isCreating, height: 46) { create() }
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

    /// Assignable people: the project's members (plus me).
    private var people: [API.PickerUser] {
        var list = (project?.members ?? []).map {
            API.PickerUser(id: $0.id, name: $0.name, color: workspace.tasks.users[$0.id]?.color ?? "")
        }
        if let me = workspace.me?.user, !list.contains(where: { $0.id == me.id }) {
            list.insert(API.PickerUser(id: me.id, name: me.name, color: workspace.tasks.users[me.id]?.color ?? ""), at: 0)
        }
        return list
    }

    private func displayUser(_ id: String) -> API.DisplayUser? {
        if let user = workspace.tasks.users[id] { return user }
        return people.first { $0.id == id }.map { API.DisplayUser(name: $0.name, color: $0.color) }
    }

    private var peopleTitle: String {
        switch assignees.count {
        case 0: "Verantwortlich"
        case 1: displayUser(assignees[0])?.name ?? "1 Person"
        default: "\(assignees.count) Personen"
        }
    }

    private var knownTags: [String] {
        Array(Set(workspace.tasks.tasks.flatMap { $0.tags ?? [] })).sorted()
    }

    private var canCreate: Bool {
        !isCreating && projectKey != nil && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func binding(_ which: Menu) -> Binding<Bool> {
        Binding(get: { menu == which }, set: { if $0 { menu = which } else if menu == which { menu = nil } })
    }

    // MARK: - Actions

    private func setUp() {
        resetFields()
        if let draft = shell.drafts.take(Draft.self, for: draftKey) {
            restore(draft)
            isRestored = true
        }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            focus = .title
        }
    }

    /// The fresh form for this opening (the request's presets applied).
    private func resetFields() {
        title = request.title ?? ""
        description = ""
        status = request.status ?? .todo
        priority = .medium
        projectKey = request.projectKey
            ?? projects.first { $0.key == lastProject }?.key
            ?? (projects.count == 1 ? projects.first?.key : nil)
        assignees = workspace.me.map { [$0.user.id] } ?? []
        due = nil
        estimate = nil
        tags = []
        files = []
    }

    private func restore(_ draft: Draft) {
        title = draft.title
        description = draft.description
        projectKey = draft.projectKey
        status = draft.status
        priority = draft.priority
        assignees = draft.assignees
        due = draft.due
        estimate = draft.estimate
        tags = draft.tags
        files = draft.files
    }

    /// Anything worth keeping beyond the presets?
    private var hasInput: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines) != (request.title ?? "")
            || !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || due != nil || estimate != nil || !tags.isEmpty || !files.isEmpty
    }

    private func keepDraft() {
        guard !isFinished, hasInput else { return }
        shell.drafts.stash(Draft(title: title, description: description, projectKey: projectKey, status: status,
                                 priority: priority, assignees: assignees, due: due, estimate: estimate,
                                 tags: tags, files: files), for: draftKey)
    }

    private func clearDraft() {
        animate(Motion.snappy) {
            resetFields()
            isRestored = false
        }
        focus = .title
    }

    /// "Abbrechen": closes and forgets what was typed.
    private func cancel() {
        isFinished = true
        close()
    }

    private func close() {
        focus = nil
        animate(Motion.panel) { shell.newTask = nil }
    }

    private func create() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            shake += 1
            focus = .title
            return
        }
        guard let projectKey else {
            menu = .project
            return
        }
        guard !isCreating else { return }
        isCreating = true
        lastProject = projectKey
        let draft = NewTask(
            title: trimmed, projectKey: projectKey,
            description: description.isEmpty ? nil : description,
            status: status, priority: priority,
            due: due, estimate: estimate,
            tags: tags.isEmpty ? nil : tags,
            assigneeIds: assignees.isEmpty ? nil : assignees,
            sourceNoteId: request.sourceNoteID
        )
        Task {
            defer { isCreating = false }
            do {
                let created = try await workspace.tasks.create(draft, files: files)
                isFinished = true
                focus = nil
                animate(Motion.panel) {
                    shell.newTask = nil
                    shell.selectedTaskID = created.id // open it right away
                }
                overlays.toast("\(created.displayId) erstellt", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}
