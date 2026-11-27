//
//  The open ticket: key, subject, pills, description, properties,
//  checklist, linked tasks, the conversation and the reply composer
//  (reply or internal note). Same frame as the task panel.
//

import SwiftUI
import TrackrKit

struct TicketPanel: View {
    let ticketID: API.Ticket.ID
    let close: () -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @State private var isNote = false

    private var store: TicketStore { workspace.tickets }
    private var extras: API.TicketDetail? { store.details[ticketID] }
    private var canEdit: Bool { extras?.canEdit ?? false }

    var body: some View {
        if let ticket = store.ticket(id: ticketID) {
            VStack(spacing: 0) {
                topRow(ticket)
                    .padding(.horizontal, 22)
                    .padding(.top, 20)
                    .padding(.bottom, 12)

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            TicketPanelHeader(ticket: ticket, canEdit: canEdit, edit: edit)
                            properties(ticket)
                            if !(ticket.checklist ?? []).isEmpty || canEdit {
                                TaskChecklist(items: ticket.checklist ?? [], canEdit: canEdit || extras?.canComment == true) { items in
                                    Task {
                                        do { try await store.setChecklist(items, for: ticketID) }
                                        catch { overlays.error(error) }
                                    }
                                }
                            }
                            if let extras {
                                AttachmentsSection(
                                    attachments: extras.attachments ?? [],
                                    canAdd: extras.canEdit || extras.canComment,
                                    canDelete: { canEdit || $0.uploadedBy == workspace.me?.user.id },
                                    upload: { try await store.attach($0, to: ticketID) },
                                    delete: { try await store.deleteAttachment($0.id, from: ticketID) }
                                )
                                // Sits close under the checklist, like one block.
                                .padding(.top, -12)
                            }
                            if let extras, !extras.linkedTasks.isEmpty || extras.canInternalNote {
                                LinkedTasks(ticket: ticket, linked: extras.linkedTasks, canConvert: extras.canInternalNote)
                            }
                            TicketConversation(messages: extras?.messages ?? [], user: user)
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding(.horizontal, 22)
                        .padding(.bottom, 20)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if extras?.canComment == true {
                            // Customer-visible thread: `!` offers only this org's
                            // tickets (web parity) — no internal tasks/projects.
                            CommentComposer(placeholder: "Antwort schreiben…",
                                            internalNote: extras?.canInternalNote == true ? $isNote : nil,
                                            mentions: MentionScope(users: extras?.mentionUsers ?? [],
                                                                   refTypes: [.ticket], refOrgId: ticket.orgId)) { text, files in
                                try await store.reply(to: ticketID, body: text, internal: isNote, files: files)
                                animate(Motion.panel) { proxy.scrollTo("bottom", anchor: .bottom) }
                            }
                        }
                    }
                }
            }
            .opensReferences()
            .task(id: ticketID) {
                do { try await store.loadDetail(id: ticketID) }
                catch where error.isCancellation {}
                catch { overlays.error(error) }
            }
        } else {
            VStack { Spacer(); BusyDots(); Spacer() }.frame(maxWidth: .infinity)
        }
    }

    // MARK: - Top row

    private func topRow(_ ticket: API.Ticket) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Circle().fill(Color(css: ticket.orgColor)).frame(width: 7, height: 7)
                Text(ticket.key).font(.geist(13.5, .medium)).foregroundStyle(Palette.inkSoft)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Palette.fill, in: .capsule)
            Spacer()
            let isPinned = store.pinned.contains(ticket.id)
            IconButton(systemImage: isPinned ? "pin.fill" : "pin", size: 40, isActive: isPinned,
                       label: isPinned ? "Nicht mehr anpinnen" : "Anpinnen") {
                Task {
                    do {
                        try await store.setPinned(!isPinned, for: ticket.id)
                        overlays.toast(isPinned ? "Nicht mehr angepinnt" : "Angepinnt – unter „Beobachtet“", tone: .success)
                    } catch {
                        overlays.error(error)
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: isPinned)
            IconButton(systemImage: "link", size: 40, label: "Link kopieren") {
                UIPasteboard.general.url = workspace.host.appending(path: "tickets").appending(path: ticket.id)
                overlays.toast("Link kopiert", tone: .success)
            }
            IconButton(systemImage: "xmark", size: 40, label: "Schließen", action: close)
        }
    }

    // MARK: - Properties

    private func properties(_ ticket: API.Ticket) -> some View {
        VStack(spacing: 2) {
            PropertyRow(label: "Organisation") {
                HStack(spacing: 8) {
                    Circle().fill(Color(css: ticket.orgColor)).frame(width: 8, height: 8)
                    Text(ticket.orgName ?? "—").font(.body15).foregroundStyle(Palette.ink).lineLimit(1)
                }
            }
            PropertyRow(label: "Kunde") {
                if let id = ticket.customerId {
                    HStack(spacing: 8) {
                        Avatar(user: user(id), size: 26)
                        Text(user(id)?.name ?? "Unbekannt").font(.geist(15, .medium)).foregroundStyle(Palette.ink).lineLimit(1)
                    }
                } else {
                    Text("—").font(.body15).foregroundStyle(Palette.tertiary)
                }
            }
            PropertyRow(label: "Verantwortlich") {
                AssigneeValue(ids: ticket.assignees ?? [], candidates: extras?.assignableUsers ?? [], user: user, canEdit: canEdit) { ids in
                    edit(TicketPatch(assigneeIds: ids)) { $0.assignees = ids }
                }
            }
            PropertyRow(label: "Eingang") {
                Text(channelLabel(ticket.channel)).font(.body15).foregroundStyle(Palette.ink)
            }
            PropertyRow(label: "Erstellt") {
                Text(Timestamp.date(from: ticket.createdAt).map { Format.day($0, withYear: true) } ?? "—")
                    .font(.body15).foregroundStyle(Palette.ink)
            }
            PropertyRow(label: "Erste Antwort") {
                if let answered = Timestamp.date(from: ticket.firstResponseAt) {
                    Text(Format.day(answered, withYear: true)).font(.body15).foregroundStyle(Palette.ink)
                } else if ticket.awaitsFirstResponse {
                    HStack(spacing: 8) {
                        Circle().fill(Palette.waiting).frame(width: 8, height: 8)
                        Text(["Ausstehend", TicketFacts.relative(Timestamp.date(from: ticket.createdAt))]
                            .compactMap(\.self).joined(separator: " · "))
                            .font(.body15).foregroundStyle(Palette.ink).lineLimit(1)
                    }
                } else {
                    Text("—").font(.body15).foregroundStyle(Palette.tertiary)
                }
            }
        }
    }

    private func channelLabel(_ channel: String?) -> String {
        switch channel {
        case "email": "E-Mail"
        case "web_form": "Webformular"
        case "chat": "Chat"
        case "api": "API"
        case let other?: other.replacingOccurrences(of: "_", with: " ").capitalized
        case nil: "—"
        }
    }

    // MARK: - Helpers

    private func edit(_ patch: TicketPatch, apply: @escaping (inout API.Ticket) -> Void) {
        Task {
            do { try await store.edit(ticketID, patch, apply: apply) }
            catch { overlays.error(error) }
        }
    }

    private func user(_ id: String) -> API.DisplayUser? {
        extras?.displayUser(id) ?? store.users[id]
    }
}

typealias TicketEdit = (TicketPatch, @escaping (inout API.Ticket) -> Void) -> Void

// MARK: - Header

/// Subject, pills (status, priority, category, tags) and description.
struct TicketPanelHeader: View {
    let ticket: API.Ticket
    let canEdit: Bool
    let edit: TicketEdit

    @Environment(Workspace.self) private var workspace
    @State private var subject = ""
    /// Field text: mention/reference tokens shown as their display runs.
    @State private var description = ""
    @State private var descriptionPicks = MentionDraft()
    @State private var menu: Menu?
    @FocusState private var focus: Field?

    private enum Field { case subject, description }
    private enum Menu { case status, priority, category, tags }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Betreff", text: $subject, axis: .vertical)
                .font(.panelTitle)
                .tracking(-0.4)
                .foregroundStyle(Palette.ink)
                .focused($focus, equals: .subject)
                .disabled(!canEdit)
                .submitLabel(.done)
                .onChange(of: subject) {
                    if subject.contains("\n") {
                        subject = subject.replacingOccurrences(of: "\n", with: "")
                        focus = nil
                    }
                }

            FlowLayout(spacing: 6) {
                Button { menu = .status } label: {
                    Pill(text: ticket.ticketStatus.label, tint: ticket.ticketStatus.tint)
                }
                .buttonStyle(.press)
                .disabled(!canEdit)
                .popup(isPresented: binding(.status), width: 250) {
                    PopupList(title: "Status", options: TicketStatus.allCases, isSelected: { $0 == ticket.ticketStatus },
                              label: \.label) { status in
                        Circle().fill(status.tint.dot ?? status.color).frame(width: 8, height: 8).frame(width: 18)
                    } select: { status in
                        menu = nil
                        edit(TicketPatch(status: status)) { $0.status = status.rawValue }
                    }
                }

                Button { menu = .priority } label: {
                    Pill(text: ticket.ticketPriority.label, tint: ticket.isPressing ? .danger : .neutral)
                }
                .buttonStyle(.press)
                .disabled(!canEdit)
                .popup(isPresented: binding(.priority), width: 220) {
                    PopupList(title: "Priorität", options: TaskPriority.ticketCases.reversed(), isSelected: { $0 == ticket.ticketPriority },
                              label: \.label) { PriorityBars(priority: $0).frame(width: 18) } select: { priority in
                        menu = nil
                        edit(TicketPatch(priority: priority)) { $0.priority = priority.rawValue }
                    }
                }

                Button { menu = .category } label: {
                    Pill(text: ticket.ticketCategory.label)
                }
                .buttonStyle(.press)
                .disabled(!canEdit)
                .popup(isPresented: binding(.category), width: 240) {
                    PopupList(title: "Kategorie", options: TicketCategory.allCases, isSelected: { $0 == ticket.ticketCategory },
                              label: \.label) { category in
                        Image(systemName: category.icon).font(.system(size: 12, weight: .medium)).frame(width: 18)
                    } select: { category in
                        menu = nil
                        edit(TicketPatch(category: category)) { $0.category = category.rawValue }
                    }
                }

                ForEach(ticket.tags ?? [], id: \.self) { tag in
                    Pill(text: tag).transition(.scale.combined(with: .opacity))
                }

                if canEdit {
                    Button { menu = .tags } label: {
                        Image(systemName: (ticket.tags ?? []).isEmpty ? "tag" : "plus")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.secondary)
                            .frame(width: 27, height: 27)
                            .overlay(Circle().strokeBorder(Palette.tertiary, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("Tags bearbeiten")
                    .popup(isPresented: binding(.tags), width: 290) {
                        TagsPopup(tags: ticket.tags ?? [], suggestions: knownTags) { tags in
                            edit(TicketPatch(tags: tags)) { $0.tags = tags }
                        }
                    }
                }
            }
            .animation(Motion.snappy, value: ticket.tags ?? [])

            descriptionView
        }
        .onAppear(perform: syncDrafts)
        .onChange(of: ticket.id) { syncDrafts() }
        .onChange(of: ticket.subject) { if focus != .subject { subject = ticket.subject } }
        .onChange(of: ticket.description) { if focus != .description { restoreDescription() } }
        .onChange(of: focus) { old, _ in commit(old) }
    }

    @ViewBuilder
    private var descriptionView: some View {
        let text = ticket.description ?? ""
        if focus == .description || (text.isEmpty && canEdit) {
            TextField("Beschreibung hinzufügen…", text: $description, axis: .vertical)
                .font(.body15)
                .foregroundStyle(Palette.inkSoft)
                .focused($focus, equals: .description)
                .lineLimit(1 ... 14)
        } else if !text.isEmpty {
            RichBodyText(text: text, size: 15, name: userName)
                .font(.body15)
                .foregroundStyle(Palette.inkSoft)
                .tint(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                .onTapGesture { if canEdit { focus = .description } }
        }
    }

    private func binding(_ which: Menu) -> Binding<Bool> {
        Binding(get: { menu == which }, set: { if $0 { menu = which } else if menu == which { menu = nil } })
    }

    private func syncDrafts() {
        subject = ticket.subject
        restoreDescription()
    }

    private func restoreDescription() {
        (description, descriptionPicks) = MentionDraft.restoring(ticket.description ?? "", name: userName)
    }

    private func userName(_ id: String) -> String? {
        workspace.tickets.details[ticket.id]?.displayUser(id)?.name ?? workspace.tickets.users[id]?.name
    }

    private func commit(_ field: Field?) {
        switch field {
        case .subject:
            let new = subject.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !new.isEmpty else { subject = ticket.subject; return }
            if new != ticket.subject { edit(TicketPatch(subject: new)) { $0.subject = new } }
        case .description:
            let new = descriptionPicks.serialized(description).trimmingCharacters(in: .whitespacesAndNewlines)
            if new != (ticket.description ?? "") { edit(TicketPatch(description: new)) { $0.description = new } }
        case nil:
            break
        }
    }

    private var knownTags: [String] {
        Array(Set(workspace.tickets.tickets.flatMap { $0.tags ?? [] })).sorted()
    }
}

// MARK: - Linked tasks

/// Tasks made from this ticket; staff can make another one in a project.
struct LinkedTasks: View {
    let ticket: API.Ticket
    let linked: [API.LinkedTask]
    let canConvert: Bool

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @State private var projectMenu = false
    @State private var isCreating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Aufgaben").font(.label14).foregroundStyle(Palette.ink)
                if !linked.isEmpty {
                    Text("\(linked.count)").font(.geist(13)).monospacedDigit().foregroundStyle(Palette.secondary)
                }
                Spacer()
                if canConvert {
                    Button { projectMenu.toggle() } label: {
                        HStack(spacing: 6) {
                            if isCreating { BusyDots() } else {
                                Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                                Text("Aufgabe daraus machen").font(.geist(13.5, .medium))
                            }
                        }
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(Palette.fill, in: .capsule)
                    }
                    .buttonStyle(.press)
                    .disabled(isCreating)
                    .popup(isPresented: $projectMenu, edge: .trailing, width: 280) {
                        PopupList(title: "In Projekt anlegen", options: projects, isSelected: { _ in false }, label: \.name) { project in
                            Circle().fill(Color(css: project.color)).frame(width: 8, height: 8).frame(width: 18)
                        } select: { project in
                            projectMenu = false
                            convert(into: project)
                        }
                    }
                }
            }

            ForEach(linked) { task in
                Button { open(task) } label: {
                    HStack(spacing: 10) {
                        let status = TaskStatus(rawValue: task.status) ?? .todo
                        Circle().fill(status.tint.dot ?? status.color).frame(width: 8, height: 8)
                        Text(task.displayId).font(.geist(13)).foregroundStyle(Palette.secondary)
                        Text(task.title).font(.geist(14.5, .medium)).foregroundStyle(Palette.ink).lineLimit(1)
                        Spacer(minLength: 6)
                        Pill(text: status.label, tint: status.tint, size: .small)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .background(Palette.fill.opacity(0.75), in: .rect(cornerRadius: 14))
                    .contentShape(.rect)
                }
                .buttonStyle(.pressSoft)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: linked.map(\.id))
        .task { if canConvert { await workspace.loadDirectoriesIfNeeded() } }
    }

    private var projects: [API.Project] {
        workspace.projects.projects
            .filter { ![.archived, .cancelled, .completed].contains($0.projectStatus) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func open(_ task: API.LinkedTask) {
        Task {
            if workspace.tasks.task(id: task.id) == nil {
                do { try await workspace.tasks.refreshDetail(id: task.id) }
                catch { overlays.error(error); return }
            }
            shell.showTask(task.id)
        }
    }

    private func convert(into project: API.Project) {
        isCreating = true
        Task {
            defer { isCreating = false }
            do {
                let created = try await workspace.tickets.createTask(
                    from: ticket.id,
                    TaskFromTicket(title: ticket.subject, projectKey: project.key, priority: ticket.ticketPriority)
                )
                try? await workspace.tasks.refreshDetail(id: created.id)
                overlays.toast("\(created.displayId) erstellt", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}

// MARK: - Conversation

/// Oldest first: replies, internal notes (amber), and quiet system lines.
struct TicketConversation: View {
    let messages: [API.TicketMessage]
    let user: (String) -> API.DisplayUser?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Verlauf").font(.label14).foregroundStyle(Palette.ink).padding(.bottom, 4)
            if messages.isEmpty {
                Text("Noch keine Nachrichten.").font(.geist(14)).foregroundStyle(Palette.tertiary)
            }
            ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                Group {
                    if message.isSystem { systemLine(message) } else { bubble(message) }
                }
                .staggeredAppear(index)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: messages.map(\.id))
    }

    private func bubble(_ message: API.TicketMessage) -> some View {
        let author = message.authorId.flatMap(user)
        return HStack(alignment: .top, spacing: 12) {
            Avatar(user: author, size: 28)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(author?.name ?? "Unbekannt").font(.geist(14, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    if message.isInternalNote {
                        HStack(spacing: 4) {
                            Image(systemName: "lock.fill").font(.system(size: 8, weight: .bold))
                            Text("Intern").font(.geist(11.5, .semibold))
                        }
                        .foregroundStyle(Palette.noteInk)
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(Palette.note, in: .capsule)
                    }
                    Spacer(minLength: 6)
                    Text(date(message)).font(.geist(12.5)).foregroundStyle(Palette.secondary)
                }
                RichBodyText(text: message.body, size: 14.5) { user($0)?.name }
                    .font(.geist(14.5))
                    .foregroundStyle(Palette.inkSoft)
                    .tint(Palette.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let files = message.attachments, !files.isEmpty {
                    AttachmentGrid(attachments: files, tileSize: 64).padding(.top, 4)
                }
            }
        }
        .padding(message.isInternalNote ? 12 : 0)
        .padding(.vertical, message.isInternalNote ? 0 : 6)
        .background(message.isInternalNote ? Palette.note.opacity(0.6) : .clear, in: .rect(cornerRadius: 16))
    }

    private func systemLine(_ message: API.TicketMessage) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.secondary)
                .frame(width: 28, height: 22)
            Text(TicketFacts.describe(message.meta) ?? message.body)
                .font(.geist(13.5))
                .foregroundStyle(Palette.secondary)
                .lineLimit(2)
            Spacer(minLength: 6)
            Text(date(message)).font(.geist(12.5)).foregroundStyle(Palette.tertiary)
        }
        .padding(.vertical, 2)
    }

    private func date(_ message: API.TicketMessage) -> String {
        TicketFacts.relative(Timestamp.date(from: message.createdAt)) ?? ""
    }
}
