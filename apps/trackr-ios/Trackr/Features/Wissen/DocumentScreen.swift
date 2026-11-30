//
//  One document, full height: back (phones), live status and actions on
//  top, then kind and title (editable in place), meeting facts (day,
//  project, task) and the body. The reading column stays at a comfortable
//  measure on wide windows.
//

import SwiftUI
import TrackrKit

struct DocumentScreen: View {
    let ref: DocumentRef
    var showsBack = false

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide
    @State private var doc: OpenDocument
    @State private var titleDraft = ""
    @FocusState private var titleFocused: Bool
    @State private var menu = false
    @State private var dayMenu = false
    /// Created a moment ago with "+": the placeholder title isn't shown as text.
    @State private var isFresh = false
    @State private var editor = EditorState()
    @State private var editorHeight: CGFloat = 120

    init(ref: DocumentRef, showsBack: Bool = false) {
        self.ref = ref
        self.showsBack = showsBack
        _doc = State(initialValue: OpenDocument(ref: ref))
    }

    private var store: WissenStore { workspace.wissen }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                topRow.padding(.bottom, isWide ? 26 : 18)
                switch doc.status {
                case .failed(let message):
                    EmptyState(icon: "doc.questionmark", title: "Dokument nicht geladen", message: message,
                               action: ("Erneut versuchen", { reopen() }))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                default:
                    header.padding(.bottom, 26)
                    content
                }
            }
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, isWide ? 40 : 20)
            .padding(.top, isWide ? 22 : 6)
            .padding(.bottom, isWide ? 60 : dockClearance + 24)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        #if targetEnvironment(macCatalyst)
        // The iOS toolbar rides on the keyboard; the Mac has none, so it stays put.
        .safeAreaInset(edge: .bottom) {
            if doc.isWritable {
                EditorToolbar(state: editor)
                    .frame(maxWidth: 700)
                    .padding(.bottom, 8)
            }
        }
        #endif
        .task { await doc.open(in: workspace) }
        .onAppear {
            // A note just made with "+": empty title, cursor in it.
            if shell.freshDocument == ref {
                shell.freshDocument = nil
                isFresh = true
            }
        }
        .onDisappear {
            commitTitle()
            doc.close()
        }
        .onChange(of: doc.title, initial: true) {
            if !titleFocused { titleDraft = isFresh && doc.title == WissenFacts.untitled ? "" : doc.title }
        }
        .onChange(of: titleFocused) { if !titleFocused { commitTitle() } }
        // Menus and cards close the keyboard (and save the title).
        .onChange(of: menu || dayMenu) { if menu || dayMenu { titleFocused = false } }
        // The title unlocks once the note's rights are known; then the cursor goes in.
        .onChange(of: canRename) { if canRename, isFresh, titleDraft.isEmpty { titleFocused = true } }
        // Autosave the title a moment after typing stops, like the web.
        .task(id: titleDraft) {
            guard titleFocused else { return }
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            commitTitle()
        }
    }

    // MARK: - Top row

    private var topRow: some View {
        HStack(spacing: 10) {
            if showsBack {
                Button {
                    animate(Motion.panel) { shell.openDocument = nil }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                        Text("Wissen")
                    }
                    .font(.geist(13.5, .medium))
                    .foregroundStyle(Palette.secondary)
                    .frame(height: 36)
                }
                .buttonStyle(.press)
            }
            LiveBadge(status: doc.status)
            Spacer(minLength: 8)
            if isMineQuickNote {
                IconButton(systemImage: isPinned ? "pin.fill" : "pin", size: 38, isActive: isPinned,
                           label: isPinned ? "Nicht mehr anpinnen" : "Anpinnen") { togglePin() }
            }
            IconButton(systemImage: "ellipsis", size: 38, isActive: menu, label: "Mehr") { menu.toggle() }
                .popup(isPresented: $menu, edge: .trailing, width: 290) {
                    DocumentMenu(ref: ref, doc: doc, editor: editor, isMineQuickNote: isMineQuickNote, canDelete: canDelete) {
                        menu = false
                    }
                }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(kicker)
                .font(.geist(12.5, .semibold))
                .tracking(0.4)
                .foregroundStyle(Palette.tertiary)
                .textCase(.uppercase)

            TextField("Ohne Titel", text: $titleDraft, axis: .vertical)
                .font(.geist(isWide ? 34 : 29, .semibold, relativeTo: .largeTitle))
                .tracking(-0.8)
                .foregroundStyle(Palette.ink)
                .focused($titleFocused)
                .disabled(!canRename)
                .submitLabel(.done)
                .onChange(of: titleDraft) {
                    // One line on the server: Return ends the title.
                    if titleDraft.contains("\n") {
                        titleDraft = titleDraft.replacingOccurrences(of: "\n", with: "")
                        titleFocused = false
                    }
                }

            facts
        }
    }

    private var kicker: String {
        switch ref {
        case .wiki: (["Wiki"] + folderPath).joined(separator: " / ")
        case .note: doc.note?.kind == .meeting ? "Meeting" : isSharedWithMe ? "Mit mir geteilt" : "Notiz"
        }
    }

    @ViewBuilder
    private var facts: some View {
        if let note = doc.note, note.kind == .meeting {
            FlowLayout(spacing: 8) {
                Button { dayMenu.toggle() } label: {
                    FieldChip(title: meetingDayLabel(note) ?? "Datum wählen", isSet: note.meetingDate != nil) {
                        Image(systemName: "calendar").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                    }
                }
                .buttonStyle(.press)
                .disabled(note.role != .write)
                .popup(isPresented: $dayMenu, width: 300) {
                    CalendarPopup(day: note.meetingDate.map { String($0.prefix(10)) }) { picked in
                        dayMenu = false
                        if let picked { moveMeeting(to: picked) }
                    }
                }

                if let project = workspace.projects.projects.first(where: { $0.id == note.projectId }) {
                    Button {
                        animate(Motion.panel) {
                            shell.openProjectID = project.id
                            shell.section = .projects
                        }
                    } label: {
                        FieldChip(title: project.name, isSet: true, showsChevron: false) {
                            Circle().fill(Color(css: project.color)).frame(width: 8, height: 8)
                        }
                    }
                    .buttonStyle(.press)
                }

                if let taskID = note.taskId {
                    Button { shell.showTask(taskID) } label: {
                        FieldChip(title: workspace.tasks.tasks.first { $0.id == taskID }?.title ?? "Aufgabe", isSet: true, showsChevron: false) {
                            Image(systemName: "checkmark.square").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink)
                        }
                    }
                    .buttonStyle(.press)
                }
            }
        } else if let updated = doc.updatedAt, let when = TicketFacts.relative(Timestamp.date(from: updated)) {
            Text("Zuletzt bearbeitet \(when)")
                .font(.geist(13.5))
                .foregroundStyle(Palette.secondary)
        }
    }

    private func meetingDayLabel(_ note: API.NoteDocument) -> String? {
        guard let iso = note.meetingDate else { return nil }
        return WissenFacts.meetingDay(String(iso.prefix(10)))
    }

    // MARK: - Body

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            if case .offline(let reason) = doc.status {
                HStack(spacing: 8) {
                    Image(systemName: "wifi.slash").font(.system(size: 12, weight: .semibold))
                    Text("Ohne Live-Verbindung – das ist der zuletzt gespeicherte Stand.")
                        .font(.geist(13.5, .medium))
                }
                .foregroundStyle(Palette.noteInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Palette.note, in: .rect(cornerRadius: 12))
                .accessibilityHint(reason)
            }
            if doc.isWritable, let document = doc.document ?? Optional(DocumentNode(type: "doc")) {
                DocumentEditor(doc: doc, initial: document, state: editor, height: $editorHeight)
                    .frame(minHeight: editorHeight, alignment: .top)
                    .overlay(alignment: .topLeading) {
                        if editor.isEmpty {
                            Text("Schreib los…")
                                .font(.geist(DocumentType.bodySize))
                                .foregroundStyle(Palette.tertiary)
                                .allowsHitTesting(false)
                        }
                    }
                    .transition(.opacity)
            } else if doc.document != nil, !doc.blocks.isEmpty {
                DocumentBody(blocks: doc.blocks, canToggle: doc.canEdit) { block in
                    Task {
                        do { try await doc.toggleTask(block) } catch { overlays.error(error) }
                    }
                }
            } else if doc.status == .loading {
                DocumentSkeleton().transition(.opacity)
            } else {
                Text("Dieses Dokument ist leer.")
                    .font(.body15)
                    .foregroundStyle(Palette.tertiary)
            }
        }
    }

    // MARK: - Facts about the document

    private var isMineQuickNote: Bool {
        guard case .note(let id) = ref else { return false }
        return store.quickNotes.contains { $0.id == id }
    }

    private var isSharedWithMe: Bool {
        guard case .note(let id) = ref else { return false }
        return store.sharedNotes.contains { $0.id == id }
    }

    private var isPinned: Bool {
        guard case .note(let id) = ref else { return false }
        return store.quickNotes.first { $0.id == id }?.pinned ?? false
    }

    private var canRename: Bool {
        switch ref {
        case .wiki: doc.page != nil
        case .note: doc.note?.role == .write
        }
    }

    private var canDelete: Bool {
        switch ref {
        case .wiki: doc.page != nil
        case .note: doc.note?.isOwner == true
        }
    }

    private var folderPath: [String] {
        guard case .wiki(let id) = ref else { return [] }
        var path: [String] = []
        var parent = store.wiki.first { $0.id == id }?.parentId
        while let p = parent, let node = store.wiki.first(where: { $0.id == p }), path.count < 8 {
            path.insert(node.title, at: 0)
            parent = node.parentId
        }
        return path
    }

    // MARK: - Actions

    private func reopen() {
        doc.close()
        doc = OpenDocument(ref: ref)
        Task { await doc.open(in: workspace) }
    }

    private func commitTitle() {
        var new = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        // Left empty on a fresh note: it keeps its placeholder title.
        if new.isEmpty, isFresh { new = doc.title }
        guard doc.status != .loading, canRename, new != doc.title else { return }
        guard !new.isEmpty || ref.isNote else {
            titleDraft = doc.title
            return
        }
        doc.renamed(to: new)
        Task {
            do {
                switch ref {
                case .note(let id): try await store.renameNote(id, to: new)
                case .wiki(let id): try await store.renameWikiPage(id, to: new)
                }
            } catch {
                overlays.error(error)
            }
        }
    }

    private func togglePin() {
        guard case .note(let id) = ref else { return }
        let pinned = !isPinned
        Task {
            do {
                try await store.setPinned(id, pinned)
                overlays.toast(pinned ? "Angepinnt" : "Nicht mehr angepinnt", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }

    private func moveMeeting(to day: String) {
        guard case .note(let id) = ref, let date = Day.date(from: day) else { return }
        doc.moved(toDay: day)
        Task {
            do { try await store.setMeetingDay(id, day: date) } catch { overlays.error(error) }
        }
    }
}

extension DocumentRef {
    var isNote: Bool { if case .note = self { true } else { false } }
}

// MARK: - Live badge

private struct LiveBadge: View {
    let status: OpenDocument.Status
    @State private var pulse = false

    var body: some View {
        let (label, color): (String, Color) = switch status {
        case .loading: ("Verbinde…", Palette.tertiary)
        case .live: ("Live", Palette.limeDeep)
        case .reconnecting: ("Verbindet neu…", Color(hex: 0xD9A22E))
        case .offline: ("Gespeicherter Stand", Palette.tertiary)
        case .failed: ("Nicht geladen", Palette.danger)
        }
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
                .scaleEffect(status == .live && pulse ? 1.25 : 1)
                .animation(status == .live ? Motion.respecting(.easeInOut(duration: 1.2).repeatForever()) : .default, value: pulse)
            Text(label).font(.geist(12.5, .medium)).foregroundStyle(Palette.secondary)
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Palette.fill.opacity(0.7), in: .capsule)
        .onAppear { pulse = true }
        .animation(Motion.respecting(Motion.snappy), value: label)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The "…" menu

/// Link, move to the wiki / another folder, delete (with a second step when
/// more than the document itself would go).
private struct DocumentMenu: View {
    let ref: DocumentRef
    let doc: OpenDocument
    let editor: EditorState
    let isMineQuickNote: Bool
    let canDelete: Bool
    let dismiss: () -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @State private var stage: Stage = .main
    @State private var busy = false

    private enum Stage { case main, move, confirmDelete }

    /// The meeting's project, preset for tasks made from it.
    private var noteProjectKey: String? {
        doc.note?.projectId.flatMap { id in workspace.projects.projects.first { $0.id == id }?.key }
    }

    private var store: WissenStore { workspace.wissen }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch stage {
            case .main: main
            case .move: move
            case .confirmDelete: confirm
            }
        }
        .padding(6)
        .animation(Motion.respecting(Motion.snappy), value: stage)
    }

    @ViewBuilder
    private var main: some View {
        PopupRow(title: "Link kopieren") { icon("link") } action: {
            UIPasteboard.general.url = WissenFacts.webURL(ref, host: workspace.host)
            overlays.toast("Link kopiert", tone: .success)
            dismiss()
        }
        if case .note(let noteID) = ref, doc.canEdit {
            PopupRow(title: "Aufgabe erstellen…") { icon("checklist") } action: {
                animate(Motion.panel) { shell.newTask = NewTaskRequest(projectKey: noteProjectKey, sourceNoteID: noteID) }
                dismiss()
            }
            PopupRow(title: "Offene To-dos als Aufgaben…") { icon("checklist.checked") } action: {
                let todos = editor.openTodos()
                dismiss()
                guard !todos.isEmpty else {
                    overlays.toast("Keine offenen To-dos im Dokument")
                    return
                }
                let editor = editor
                animate(Motion.panel) {
                    shell.todoTasks = TodoTasksRequest(noteID: noteID, projectKey: noteProjectKey, todos: todos) {
                        editor.completeTodos($0)
                    }
                }
            }
        }
        if isMineQuickNote {
            PopupRow(title: "Ins Wiki übernehmen…") { icon("books.vertical") } action: {
                if case .note(let id) = ref { animate(Motion.panel) { shell.publish = PublishRequest(noteID: id) } }
                dismiss()
            }
        }
        if case .wiki = ref {
            PopupRow(title: "In Ordner verschieben…") { icon("folder") } action: { stage = .move }
        }
        if canDelete {
            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 8)
            PopupRow(title: "Löschen", tone: Palette.danger) { icon("trash", tone: Palette.danger) } action: {
                if consequences.isEmpty { delete() } else { stage = .confirmDelete }
            }
        }
    }

    @ViewBuilder
    private var move: some View {
        PopupHeader(title: "Verschieben nach")
        let current = store.wiki.first { $0.id == ref.id }?.parentId
        FittingScroll {
            VStack(alignment: .leading, spacing: 2) {
                PopupRow(title: "Oberste Ebene", isSelected: current == nil) { icon("books.vertical") } action: { moveWiki(to: nil) }
                ForEach(store.wikiFolders.filter { !descendants.contains($0.folder.id) && $0.folder.id != ref.id }, id: \.folder.id) { entry in
                    PopupRow(title: entry.folder.title, isSelected: current == entry.folder.id) {
                        icon("folder").padding(.leading, CGFloat(entry.depth) * 14)
                    } action: { moveWiki(to: entry.folder.id) }
                }
            }
        }
    }

    @ViewBuilder
    private var confirm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wirklich löschen?").font(.geist(15, .semibold)).foregroundStyle(Palette.ink)
            Text(consequences).font(.geist(13.5)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                SoftButton(title: "Abbrechen", height: 38) { stage = .main }
                Button(action: delete) {
                    HStack(spacing: 6) {
                        if busy { BusyDots(color: .white) } else { Text("Löschen").font(.geist(14.5, .semibold)) }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 38)
                    .background(Palette.danger, in: .capsule)
                }
                .buttonStyle(.press)
            }
        }
        .padding(10)
    }

    /// What else would go: sub-notes, or a folder's pages.
    private var consequences: String {
        switch ref {
        case .note(let id):
            let below = store.subtree(ofNote: id).count - 1
            return below > 0 ? "\(Format.count(below, "Unternotiz geht", "Unternotizen gehen")) mit." : ""
        case .wiki:
            let below = descendants.count
            return below > 0 ? "\(Format.count(below, "Seite darin geht", "Seiten darin gehen")) mit." : ""
        }
    }

    private var descendants: Set<String> {
        var found: Set<String> = []
        var frontier: Set<String> = [ref.id]
        while !frontier.isEmpty {
            let next = Set(store.wiki.filter { $0.parentId.map(frontier.contains) == true }.map(\.id))
            frontier = next.subtracting(found)
            found.formUnion(next)
        }
        return found
    }

    private func icon(_ name: String, tone: Color = Palette.inkSoft) -> some View {
        Image(systemName: name).font(.system(size: 13, weight: .medium)).foregroundStyle(tone).frame(width: 20)
    }

    // The popup (and with it this view) is gone the moment it closes, so the
    // actions below hold on to what they need before closing it.

    private func moveWiki(to folder: String?) {
        let store = store, overlays = overlays, id = ref.id
        dismiss()
        Task {
            do {
                try await store.moveWikiPage(id, into: folder)
                overlays.toast("Verschoben", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }

    private func delete() {
        guard !busy else { return }
        busy = true
        let store = store, shell = shell, overlays = overlays, ref = ref, dismiss = dismiss
        Task {
            do {
                switch ref {
                case .note(let id): try await store.deleteNote(id)
                case .wiki(let id): try await store.deleteWikiPage(id)
                }
                animate(Motion.panel) { if shell.openDocument == ref { shell.openDocument = nil } }
                dismiss()
                overlays.toast("Gelöscht", tone: .success)
            } catch {
                busy = false
                overlays.error(error)
            }
        }
    }
}

// MARK: - Inline

/// A document's body inside another screen (a project's meetings): live,
/// checkboxes work, no header of its own.
struct InlineDocument: View {
    let ref: DocumentRef

    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @State private var doc: OpenDocument

    init(ref: DocumentRef) {
        self.ref = ref
        _doc = State(initialValue: OpenDocument(ref: ref))
    }

    var body: some View {
        Group {
            if !doc.blocks.isEmpty {
                DocumentBody(blocks: doc.blocks, canToggle: doc.canEdit) { block in
                    Task {
                        do { try await doc.toggleTask(block) } catch { overlays.error(error) }
                    }
                }
            } else if doc.status == .loading {
                DocumentSkeleton()
            } else if case .failed(let message) = doc.status {
                Text(message).font(.geist(14)).foregroundStyle(Palette.tertiary)
            } else {
                Text("Diese Notiz ist leer.").font(.body15).foregroundStyle(Palette.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.respecting(Motion.fade), value: doc.status)
        .task { await doc.open(in: workspace) }
        .onDisappear { doc.close() }
    }
}
