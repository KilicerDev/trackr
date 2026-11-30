//
//  The open task: key, title, pills, description, the time card,
//  properties, checklist, activity and the comment composer. Floats in
//  from the right on wide windows, slides up as a sheet on phones.
//  Everything editable is edited in place.
//

import SwiftUI
import TrackrKit

struct TaskPanel: View {
    let taskID: API.Task.ID
    let close: () -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @Environment(ShellModel.self) private var shell

    private var store: TaskStore { workspace.tasks }
    /// Permissions + full author directory; the task itself comes from the
    /// store so board and panel never disagree.
    private var extras: API.TaskDetail? { store.details[taskID] }
    private var canEdit: Bool { extras?.canEdit ?? false }

    var body: some View {
        if let task = store.task(id: taskID) {
            VStack(spacing: 0) {
                topRow(task)
                    .padding(.horizontal, 22)
                    .padding(.top, 20)
                    .padding(.bottom, 12)

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            TaskPanelHeader(task: task, canEdit: canEdit, edit: edit)
                            TimeCard(task: task, canEdit: canEdit, edit: edit)
                            properties(task)
                            TaskDependencies(task: task, canEdit: canEdit, edit: edit)
                            TaskChecklist(items: task.checklist ?? [], canEdit: canEdit) { items in
                                edit(TaskPatch(checklist: items)) { $0.checklist = items }
                            }
                            if let extras {
                                AttachmentsSection(
                                    attachments: extras.attachments ?? [],
                                    canAdd: extras.canEdit || extras.canComment,
                                    canDelete: { canEdit || $0.uploadedBy == workspace.me?.user.id },
                                    upload: { try await store.attach($0, to: taskID) },
                                    delete: { try await store.deleteAttachment($0.id, from: taskID) }
                                ) {
                                    // A meeting about this task, linked to it.
                                    Button {
                                        let projectID = workspace.projects.project(key: task.project)?.id
                                        animate(Motion.panel) {
                                            shell.newMeeting = NewMeetingRequest(projectID: projectID, taskID: task.id)
                                        }
                                    } label: {
                                        PanelActionLabel(icon: "doc.text", title: "Meeting-Notiz")
                                    }
                                    .buttonStyle(.pressSoft)
                                }
                                // Sits close under the checklist, like one block.
                                .padding(.top, -12)
                            }
                            TaskActivityList(task: task, user: user)
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding(.horizontal, 22)
                        .padding(.bottom, 20)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if extras?.canComment == true {
                            CommentComposer(mentions: MentionScope(users: extras?.mentionUsers ?? [],
                                                                   refTypes: [.task, .ticket, .project])) { text, files in
                                try await store.comment(on: taskID, body: text, files: files)
                                animate(Motion.panel) { proxy.scrollTo("bottom", anchor: .bottom) }
                            }
                        }
                    }
                }
            }
            .opensReferences()
            .task(id: taskID) {
                // From memory if this task was opened within the last minute.
                do { try await store.loadDetail(id: taskID) }
                catch where error.isCancellation {}
                catch { overlays.error(error) }
            }
        } else {
            VStack { Spacer(); BusyDots(); Spacer() }.frame(maxWidth: .infinity)
        }
    }

    // MARK: - Top row

    private func topRow(_ task: API.Task) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Circle().fill(Color(css: workspace.projects.project(key: task.project)?.color)).frame(width: 7, height: 7)
                Text(task.key).font(.geist(13.5, .medium)).foregroundStyle(Palette.inkSoft)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Palette.fill, in: .capsule)
            if let source = task.sourceTicket {
                // Made from a ticket ("Aufgabe daraus machen"): say so, and go there.
                Button { openTicket(source.id) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "ticket").font(.system(size: 11.5, weight: .semibold))
                        Text(source.displayId).font(.geist(13.5, .medium))
                        Image(systemName: "arrow.up.right").font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Palette.tertiary)
                    }
                    .foregroundStyle(Palette.inkSoft)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .overlay(Capsule().strokeBorder(Palette.cardBorder))
                    .contentShape(.capsule)
                }
                .buttonStyle(.press)
                .help("Ticket \(source.displayId) öffnen")
                .accessibilityLabel("Aus Ticket \(source.displayId), öffnen")
            }
            Spacer()
            IconButton(systemImage: "link", size: 40, label: "Link kopieren") {
                let url = workspace.host.appending(path: "tasks").appending(queryItems: [URLQueryItem(name: "task", value: task.key)])
                UIPasteboard.general.url = url
                overlays.toast("Link kopiert", tone: .success)
            }
            IconButton(systemImage: "xmark", size: 40, label: "Schließen", action: close)
        }
    }

    private func openTicket(_ id: String) {
        Task {
            do {
                if workspace.tickets.ticket(id: id) == nil {
                    try await workspace.tickets.refreshDetail(id: id, insertIfNew: true)
                }
                shell.showTicket(id)
            } catch {
                overlays.error(error)
            }
        }
    }

    // MARK: - Properties

    private func properties(_ task: API.Task) -> some View {
        VStack(spacing: 2) {
            PropertyRow(label: "Verantwortlich") {
                AssigneeValue(ids: task.assignees ?? [], candidates: extras?.assignableUsers ?? [], user: user, canEdit: canEdit) { ids in
                    edit(TaskPatch(assigneeIds: ids)) { $0.assignees = ids }
                }
            }
            PropertyRow(label: "Projekt") {
                HStack(spacing: 8) {
                    Circle().fill(Color(css: workspace.projects.project(key: task.project)?.color)).frame(width: 8, height: 8)
                    Text(workspace.projects.project(key: task.project)?.name ?? task.project)
                        .font(.body15).foregroundStyle(Palette.ink).lineLimit(1)
                }
            }
            PropertyRow(label: "Start") {
                Text(Format.day(task.startDate, withYear: true) ?? "—")
                    .font(.body15)
                    .foregroundStyle(task.startDate == nil ? Palette.tertiary : Palette.ink)
            }
            PropertyRow(label: "Fällig") {
                DueValue(task: task, canEdit: canEdit) { change in
                    edit(TaskPatch(due: change)) {
                        if case .set(let day) = change { $0.due = day } else { $0.due = nil }
                    }
                }
            }
            PropertyRow(label: "Wiederholen") {
                RepeatValue(taskID: task.id, canEdit: canEdit)
            }
        }
    }

    // MARK: - Helpers

    /// Optimistic store edit; a refusal rolls back and shows a toast.
    private func edit(_ patch: TaskPatch, apply: @escaping (inout API.Task) -> Void) {
        Task {
            do { try await store.edit(taskID, patch, apply: apply) }
            catch { overlays.error(error) }
        }
    }

    private func user(_ id: String) -> API.DisplayUser? {
        extras?.displayUser(id) ?? store.users[id]
    }
}

typealias TaskEdit = (TaskPatch, @escaping (inout API.Task) -> Void) -> Void

// MARK: - Header

/// Title, pills (status, overdue, priority, tags) and description.
struct TaskPanelHeader: View {
    let task: API.Task
    let canEdit: Bool
    let edit: TaskEdit

    @Environment(Workspace.self) private var workspace
    @State private var title = ""
    /// Field text: mention/reference tokens shown as their display runs.
    @State private var description = ""
    @State private var descriptionPicks = MentionDraft()
    /// The description is being edited (the field shows, then takes focus).
    @State private var editingDescription = false
    @State private var statusMenu = false
    @State private var priorityMenu = false
    @State private var tagMenu = false
    @FocusState private var focus: Field?

    private enum Field { case title, description }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Titel", text: $title, axis: .vertical)
                .font(.panelTitle)
                .tracking(-0.4)
                .foregroundStyle(Palette.ink)
                .focused($focus, equals: .title)
                .disabled(!canEdit)
                .submitLabel(.done)
                .onChange(of: title) {
                    // Return ends the title (it's one line on the server).
                    if title.contains("\n") {
                        title = title.replacingOccurrences(of: "\n", with: "")
                        focus = nil
                    }
                }

            FlowLayout(spacing: 6) {
                Button { statusMenu.toggle() } label: {
                    Pill(text: task.taskStatus.label, tint: task.taskStatus.tint)
                }
                .buttonStyle(.press)
                .disabled(!canEdit)
                .popup(isPresented: $statusMenu, width: 230) {
                    PopupList(title: "Status", options: TaskStatus.workflowOrder, isSelected: { $0 == task.taskStatus },
                              label: \.label) { status in
                        Circle().fill(status.tint.dot ?? status.color).frame(width: 8, height: 8).frame(width: 18)
                    } select: { status in
                        statusMenu = false
                        edit(TaskPatch(status: status)) { $0.status = status.rawValue }
                    }
                }

                if let days = task.overdueDays {
                    Pill(text: "Überfällig · \(Format.count(days, "Tag", "Tage"))", tint: Tint(background: Palette.dangerSoft, dot: nil, text: Palette.dangerInk))
                        .transition(.scale.combined(with: .opacity))
                }

                Button { priorityMenu.toggle() } label: {
                    Pill(text: task.taskPriority == .none ? "Keine Priorität" : task.taskPriority.label)
                }
                .buttonStyle(.press)
                .disabled(!canEdit)
                .popup(isPresented: $priorityMenu, width: 220) {
                    PopupList(title: "Priorität", options: TaskPriority.allCases.reversed(), isSelected: { $0 == task.taskPriority },
                              label: \.label) { PriorityBars(priority: $0).frame(width: 18) } select: { priority in
                        priorityMenu = false
                        edit(TaskPatch(priority: priority)) { $0.priority = priority.rawValue }
                    }
                }

                ForEach(task.tags ?? [], id: \.self) { tag in
                    Pill(text: tag).transition(.scale.combined(with: .opacity))
                }

                if canEdit {
                    Button { tagMenu.toggle() } label: {
                        Image(systemName: (task.tags ?? []).isEmpty ? "tag" : "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.secondary)
                            .frame(width: 27, height: 27)
                            .overlay(Circle().strokeBorder(Palette.tertiary, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("Tags bearbeiten")
                    .popup(isPresented: $tagMenu, width: 290) {
                        TagsPopup(tags: task.tags ?? [], suggestions: knownTags) { tags in
                            edit(TaskPatch(tags: tags)) { $0.tags = tags }
                        }
                    }
                }
            }
            .animation(Motion.snappy, value: task.tags ?? [])

            descriptionView
        }
        .onAppear(perform: syncDrafts)
        .onChange(of: task.id) { editingDescription = false; syncDrafts() }
        .onChange(of: task.title) { if focus != .title { title = task.title } }
        .onChange(of: task.description) { if focus != .description { restoreDescription() } }
        .onChange(of: focus) { old, new in
            commit(old)
            if new != .description { editingDescription = false }
        }
    }

    @ViewBuilder
    private var descriptionView: some View {
        let text = task.description ?? ""
        if editingDescription || focus == .description || (text.isEmpty && canEdit) {
            TextField("Beschreibung hinzufügen…", text: $description, axis: .vertical)
                .font(.body15)
                .foregroundStyle(Palette.inkSoft)
                .focused($focus, equals: .description)
                .lineLimit(1 ... 14)
                .onAppear {
                    // Focus only once the field exists — setting it from the
                    // tap on the text below is dropped (no such field yet).
                    if editingDescription { Task { @MainActor in focus = .description } }
                }
        } else if !text.isEmpty {
            RichBodyText(text: text, size: 15, onTap: canEdit ? { editingDescription = true } : nil, name: userName)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func syncDrafts() {
        title = task.title
        restoreDescription()
    }

    private func restoreDescription() {
        (description, descriptionPicks) = MentionDraft.restoring(task.description ?? "", name: userName)
    }

    private func userName(_ id: String) -> String? {
        workspace.tasks.details[task.id]?.displayUser(id)?.name ?? workspace.tasks.users[id]?.name
    }

    private func commit(_ field: Field?) {
        switch field {
        case .title:
            let new = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !new.isEmpty else { title = task.title; return }
            if new != task.title { edit(TaskPatch(title: new)) { $0.title = new } }
        case .description:
            let new = descriptionPicks.serialized(description).trimmingCharacters(in: .whitespacesAndNewlines)
            if new != (task.description ?? "") { edit(TaskPatch(description: new)) { $0.description = new } }
        case nil:
            break
        }
    }

    private var knownTags: [String] {
        Array(Set(workspace.tasks.tasks.flatMap { $0.tags ?? [] })).sorted()
    }
}

// MARK: - Time card

/// "Erfasst 7h 30m / 6h", the timer pill, the logged-vs-estimate track.
struct TimeCard: View {
    let task: API.Task
    let canEdit: Bool
    let edit: TaskEdit

    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @State private var estimateMenu = false
    @State private var logMenu = false

    var body: some View {
        let running = workspace.timer.isRunning(task.id)
        TimelineView(.periodic(from: .now, by: running ? 1 : 3600)) { context in
            let tracked = task.trackedMinutes(timer: workspace.timer, now: context.date)
            let estimate = task.estimate ?? 0
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(running ? "Läuft seit \(Format.clock(seconds: workspace.timer.elapsed(for: task.id, now: context.date)))" : "Erfasst")
                            .font(.geist(13))
                            .monospacedDigit()
                            .foregroundStyle(Palette.secondary)
                            .contentTransition(.numericText())
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(Format.duration(minutes: tracked))
                                .font(.geist(26, .semibold))
                                .tracking(-0.5)
                                .monospacedDigit()
                                .foregroundStyle(Palette.ink)
                                .contentTransition(.numericText(value: Double(tracked)))
                            if estimate > 0 {
                                Text("/ \(Format.duration(minutes: estimate))").font(.geist(14)).foregroundStyle(Palette.secondary)
                            }
                        }
                    }
                    Spacer(minLength: 8)
                    Button { logMenu.toggle() } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 40, height: 40)
                            .background(Palette.raised, in: .circle)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("Zeit nachtragen")
                    .popup(isPresented: $logMenu, edge: .trailing, width: 290) {
                        DurationPopup(title: "Zeit nachtragen (heute)", minutes: nil, allowsClear: false) { minutes in
                            logMenu = false
                            guard let minutes else { return }
                            Task {
                                do {
                                    try await workspace.tasks.logTime(on: task.id, minutes: minutes, day: Day.string(from: .now))
                                    overlays.toast("\(Format.duration(minutes: minutes)) erfasst", tone: .success)
                                } catch { overlays.error(error) }
                            }
                        }
                    }
                    TimerPill(taskID: task.id)
                }

                ProgressTrack(logged: Double(tracked), estimate: Double(estimate))

                HStack {
                    Button { estimateMenu.toggle() } label: {
                        HStack(spacing: 4) {
                            Text(estimate > 0 ? "Geschätzt \(Format.duration(minutes: estimate))" : "Keine Schätzung")
                            if canEdit { Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) }
                        }
                        .font(.geist(13))
                        .foregroundStyle(Palette.secondary)
                    }
                    .buttonStyle(.press)
                    .disabled(!canEdit)
                    .popup(isPresented: $estimateMenu, width: 290) {
                        DurationPopup(title: "Schätzung", minutes: task.estimate) { minutes in
                            estimateMenu = false
                            let change: FieldChange<Int> = minutes.map { .set($0) } ?? .clear
                            edit(TaskPatch(estimate: change)) { $0.estimate = minutes }
                        }
                    }
                    Spacer()
                    if estimate > 0 {
                        let diff = tracked - estimate
                        Text(diff > 0 ? "+\(Format.duration(minutes: diff))" : "noch \(Format.duration(minutes: -diff))")
                            .font(.geist(13, diff > 0 ? .medium : .regular))
                            .monospacedDigit()
                            .foregroundStyle(diff > 0 ? Palette.danger : Palette.secondary)
                            .contentTransition(.numericText(value: Double(diff)))
                    }
                }
            }
            .padding(16)
            .background(Palette.fill.opacity(0.75), in: .rect(cornerRadius: 20))
        }
    }
}

/// "Läuft ⏸" (black) ↔ "Start ▶" (white).
struct TimerPill: View {
    let taskID: String
    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays

    var body: some View {
        let running = workspace.timer.isRunning(taskID)
        Button {
            TimerActions.toggle(taskID, workspace: workspace, overlays: overlays)
        } label: {
            HStack(spacing: 10) {
                Text(running ? "Läuft" : "Start")
                    .font(.geist(15, .semibold))
                    .foregroundStyle(running ? Palette.surface : Palette.ink)
                    .contentTransition(.interpolate)
                Image(systemName: running ? "pause.fill" : "play.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(running ? Palette.ink : Palette.surface)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30, height: 30)
                    .background(running ? Palette.surface : Palette.ink, in: .circle)
            }
            .padding(.leading, 16)
            .padding(.trailing, 5)
            .frame(height: 40)
            .background(running ? Palette.ink : Palette.raised, in: .capsule)
        }
        .buttonStyle(.press)
        .animation(Motion.respecting(Motion.pop), value: running)
        .sensoryFeedback(.impact(weight: .medium), trigger: running)
        .accessibilityLabel(running ? "Timer stoppen" : "Timer starten")
    }
}

// MARK: - Property rows

struct PropertyRow<Value: View>: View {
    let label: String
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.geist(14))
                .foregroundStyle(Palette.secondary)
                .frame(width: 118, alignment: .leading)
            value
            Spacer(minLength: 0)
        }
        .frame(minHeight: 36)
    }
}

struct AssigneeValue: View {
    let ids: [String]
    let candidates: [API.PickerUser]
    let user: (String) -> API.DisplayUser?
    let canEdit: Bool
    let change: ([String]) -> Void

    @State private var menu = false

    var body: some View {
        Button { menu.toggle() } label: {
            HStack(spacing: 8) {
                if ids.isEmpty {
                    Text("Niemand").font(.body15).foregroundStyle(Palette.tertiary)
                } else if ids.count == 1 {
                    Avatar(user: user(ids[0]), size: 26)
                    Text(user(ids[0])?.name ?? "Unbekannt").font(.geist(15, .medium)).foregroundStyle(Palette.ink).lineLimit(1)
                } else {
                    AvatarStack(users: ids.map(user), size: 26, ring: Palette.raised)
                    Text(ids.compactMap { user($0)?.name.split(separator: " ").first.map(String.init) }.joined(separator: ", "))
                        .font(.geist(15, .medium)).foregroundStyle(Palette.ink).lineLimit(1)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
        .disabled(!canEdit)
        .popup(isPresented: $menu, width: 280) {
            PeoplePopup(candidates: candidates, selected: ids, change: change)
        }
    }
}

/// Multi-select people list; stays open while picking.
struct PeoplePopup: View {
    let candidates: [API.PickerUser]
    let selected: [String]
    let change: ([String]) -> Void

    @State private var picked: [String] = []
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if candidates.count > 7 {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.tertiary)
                    TextField("Person suchen…", text: $query).font(.geist(14.5)).autocorrectionDisabled()
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Palette.fill, in: .capsule)
                .padding(.bottom, 4)
            }
            CappedHeight(max: 320) {
            FittingScroll {
                VStack(spacing: 2) {
                    ForEach(candidates.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { person in
                        PopupRow(title: person.name, isSelected: picked.contains(person.id)) {
                            Avatar(user: API.DisplayUser(name: person.name, color: person.color), size: 24)
                        } action: {
                            animate(Motion.snappy) {
                                if let index = picked.firstIndex(of: person.id) { picked.remove(at: index) } else { picked.append(person.id) }
                            }
                            change(picked)
                        }
                    }
                    if candidates.isEmpty {
                        Text("Keine Personen verfügbar").font(.meta).foregroundStyle(Palette.tertiary).padding(10)
                    }
                }
            }
            }
        }
        .padding(8)
        .onAppear { picked = selected }
    }
}

struct DueValue: View {
    let task: API.Task
    let canEdit: Bool
    let change: (FieldChange<String>) -> Void

    @State private var menu = false

    var body: some View {
        Button { menu.toggle() } label: {
            Text(Format.day(task.due, withYear: true) ?? "Kein Datum")
                .font(.geist(15, task.overdueDays != nil ? .medium : .regular))
                .foregroundStyle(task.overdueDays != nil ? Palette.danger : task.due == nil ? Palette.tertiary : Palette.ink)
                .contentTransition(.interpolate)
        }
        .buttonStyle(.pressSoft)
        .disabled(!canEdit)
        .popup(isPresented: $menu, width: 300) {
            CalendarPopup(day: task.due) { day in
                menu = false
                change(day.map { .set($0) } ?? .clear)
            }
        }
    }
}
