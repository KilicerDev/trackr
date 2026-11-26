//
//  Wissen — notes, meetings and the wiki as three views of one place.
//  Wide windows: the list on the left, the open document beside it.
//  Phones: the list, and the document as its own page (back to return).
//

import SwiftUI
import TrackrKit

struct WissenSection: View {
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide

    var body: some View {
        Group {
            if isWide {
                HStack(alignment: .top, spacing: 16) {
                    WissenList()
                        .frame(width: 360)
                    documentPane
                        .padding(.trailing, 24)
                        .padding(.bottom, 24)
                }
            } else {
                ZStack {
                    if let ref = shell.openDocument {
                        DocumentScreen(ref: ref, showsBack: true)
                            .id(ref)
                            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                    removal: .opacity))
                    } else {
                        WissenList().transition(.opacity)
                    }
                }
                .animation(Motion.respecting(Motion.panel), value: shell.openDocument)
            }
        }
        .task { if workspace.wissen.state == .idle { await workspace.wissen.load() } }
    }

    private var documentPane: some View {
        ZStack {
            if let ref = shell.openDocument {
                DocumentScreen(ref: ref)
                    .id(ref)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            } else {
                EmptyState(icon: "books.vertical", title: "Nichts geöffnet",
                           message: "Wähle links eine Notiz, ein Meeting oder eine Wiki-Seite.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.raised, in: .rect(cornerRadius: Radius.board))
        .clipShape(.rect(cornerRadius: Radius.board))
        .overlay(RoundedRectangle(cornerRadius: Radius.board).strokeBorder(Palette.hairline.opacity(0.7)))
        .animation(Motion.respecting(Motion.snappy), value: shell.openDocument)
    }
}

// MARK: - The list column

struct WissenList: View {
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide
    @AppStorage("wissen.scope") private var scope: WissenScope = .notes
    @AppStorage("wissen.collapsed") private var collapsedRaw = ""
    @State private var addMenu = false
    @State private var creating = false

    private var store: WissenStore { workspace.wissen }

    var body: some View {
        VStack(alignment: .leading, spacing: isWide ? 18 : 14) {
            header
                .padding(.horizontal, isWide ? 8 : 16)
            ScrollView {
                Group {
                    switch scope {
                    case .notes: notesList
                    case .meetings: meetingsList
                    case .wiki: wikiList
                    }
                }
                .padding(.horizontal, isWide ? 0 : 16)
                .padding(.leading, isWide ? 0 : 0)
                .padding(.bottom, isWide ? 24 : dockClearance + 12)
                .animation(Motion.respecting(Motion.snappy), value: store.quickNotes.map(\.id) + store.meetings.map(\.id) + store.wiki.map(\.id))
            }
            .scrollIndicators(.hidden)
            .refreshable { await store.load() }
            .overlay { stateOverlay }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                ScreenHeader(title: "Wissen", subtitle: subtitle)
                Spacer(minLength: 8)
                addButton
            }
            SegmentedSwitch(options: WissenScope.allCases, selection: $scope) { $0.title }
                .fixedSize()
        }
    }

    private var subtitle: String {
        switch scope {
        case .notes: Format.count(store.quickNotes.count, "Notiz", "Notizen")
        case .meetings: Format.count(store.meetings.count, "Meeting", "Meetings")
        case .wiki: Format.count(store.wiki.filter { !$0.isFolder }.count, "Seite", "Seiten")
        }
    }

    private var addButton: some View {
        Button {
            switch scope {
            case .notes: newNote()
            case .meetings: animate(Motion.panel) { shell.newMeeting = NewMeetingRequest() }
            case .wiki: addMenu.toggle()
            }
        } label: {
            Group {
                if creating { BusyDots(color: Palette.surface) } else {
                    Image(systemName: "plus").font(.system(size: 16, weight: .semibold))
                }
            }
            .foregroundStyle(Palette.surface)
            .frame(width: 44, height: 44)
            .background(Palette.ink, in: .circle)
        }
        .buttonStyle(.press)
        .accessibilityLabel(scope == .notes ? "Neue Notiz" : scope == .meetings ? "Neues Meeting" : "Neu im Wiki")
        .popup(isPresented: $addMenu, edge: .trailing, width: 240) {
            VStack(alignment: .leading, spacing: 2) {
                PopupRow(title: "Neue Seite") {
                    Image(systemName: "doc.text").font(.system(size: 13, weight: .medium)).frame(width: 20)
                } action: {
                    addMenu = false
                    animate(Motion.panel) { shell.nameRequest = NameRequest(purpose: .newWikiPage, folderID: currentFolder) }
                }
                PopupRow(title: "Neuer Ordner") {
                    Image(systemName: "folder").font(.system(size: 13, weight: .medium)).frame(width: 20)
                } action: {
                    addMenu = false
                    animate(Motion.panel) { shell.nameRequest = NameRequest(purpose: .newWikiFolder, folderID: currentFolder) }
                }
            }
            .padding(6)
        }
    }

    /// The folder of the open wiki page — new items land next to it.
    private var currentFolder: String? {
        guard case .wiki(let id) = shell.openDocument, let node = store.wiki.first(where: { $0.id == id }) else { return nil }
        return node.isFolder ? node.id : node.parentId
    }

    private func newNote() {
        guard !creating else { return }
        creating = true
        Task {
            defer { creating = false }
            do {
                let created = try await store.createNote(title: WissenFacts.untitled)
                shell.freshDocument = .note(created.id)
                shell.showDocument(.note(created.id))
            } catch {
                overlays.error(error)
            }
        }
    }

    // MARK: Notes

    private var notesList: some View {
        let query = searchQuery
        return VStack(alignment: .leading, spacing: 18) {
            if query.isEmpty, !store.pinnedNotes.isEmpty {
                group("Angepinnt") {
                    ForEach(store.pinnedNotes) { note in
                        row(.note(note.id), icon: "pin", title: note.title, detail: WissenFacts.edited(note.updatedAt))
                    }
                }
            }
            group(query.isEmpty ? "Meine Notizen" : "Treffer") {
                if store.quickNotes.isEmpty, store.state == .loaded {
                    hint("Noch keine Notizen. Mit + legst du die erste an.")
                }
                ForEach(flatten(store.noteTree, matching: query), id: \.node.id) { entry in
                    let note = entry.node.item
                    row(.note(note.id), icon: WissenFacts.symbol(note.icon), title: note.title,
                        detail: WissenFacts.edited(note.updatedAt), depth: entry.depth,
                        disclosure: entry.node.children.isEmpty || !query.isEmpty ? nil : !collapsed.contains(note.id)) {
                        toggleCollapsed(note.id)
                    }
                }
            }
            if !store.sharedNotes.isEmpty {
                group("Mit mir geteilt") {
                    ForEach(store.sharedNotes.filter { matches($0.title, query) }) { note in
                        row(.note(note.id), icon: "person.2", title: note.title, detail: WissenFacts.edited(note.updatedAt))
                    }
                }
            }
        }
    }

    // MARK: Meetings

    private var meetingsList: some View {
        let query = searchQuery
        let sections = MeetingSections.group(store.meetings.filter { matches($0.title, query) || matches(projectName($0.projectId), query) })
        return VStack(alignment: .leading, spacing: 18) {
            if sections.isEmpty, store.state == .loaded {
                hint(query.isEmpty ? "Noch keine Meetings. Mit + legst du eins an." : "Keine Treffer.")
            }
            ForEach(sections) { section in
                group(WissenFacts.title(section.period)) {
                    ForEach(section.meetings) { meeting in
                        meetingRow(meeting)
                    }
                }
            }
        }
    }

    private func meetingRow(_ meeting: API.NoteItem) -> some View {
        let ref = DocumentRef.note(meeting.id)
        let isOn = shell.openDocument == ref
        let project = workspace.projects.projects.first { $0.id == meeting.projectId }
        return Button { open(ref) } label: {
            HStack(spacing: 12) {
                VStack(spacing: 0) {
                    Text(meeting.meetingDate.map(WeekFacts.weekday) ?? "–")
                        .font(.geist(10.5, .semibold)).foregroundStyle(Palette.secondary).textCase(.uppercase)
                    Text(meeting.meetingDate.map(WeekFacts.dayNumber) ?? "")
                        .font(.geist(17, .semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                }
                .frame(width: 44, height: 44)
                .background(isOn ? Palette.lime : Palette.fill, in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(WissenFacts.displayTitle(meeting.title)).font(.geist(15, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    HStack(spacing: 6) {
                        if let project {
                            Circle().fill(Color(css: project.color)).frame(width: 7, height: 7)
                            Text(project.name).lineLimit(1)
                        } else {
                            Text(Format.day(meeting.meetingDate) ?? "Ohne Datum")
                        }
                    }
                    .font(.geist(12.5)).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 6)
            }
            .padding(10)
            .background(rowBackground(isOn), in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isOn ? Palette.limeDeep : .clear, lineWidth: 1.5))
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
    }

    private func projectName(_ id: String?) -> String {
        workspace.projects.projects.first { $0.id == id }?.name ?? ""
    }

    // MARK: Wiki

    private var wikiList: some View {
        let query = searchQuery
        let entries = flatten(store.wikiTree, matching: query)
        return VStack(alignment: .leading, spacing: 2) {
            if entries.isEmpty, store.state == .loaded {
                hint(query.isEmpty ? "Das Wiki ist noch leer. Mit + legst du die erste Seite an." : "Keine Treffer.")
            }
            ForEach(entries, id: \.node.id) { entry in
                let node = entry.node.item
                if node.isFolder {
                    folderRow(node, depth: entry.depth, count: entry.node.children.count, expanded: !collapsed.contains(node.id) || !query.isEmpty)
                } else {
                    row(.wiki(node.id), icon: WissenFacts.symbol(node.icon), title: node.title, detail: nil, depth: entry.depth)
                }
            }
        }
    }

    /// Same geometry as a document row (disclosure column, icon box,
    /// title), so folder and page icons line up in one column.
    private func folderRow(_ node: API.WikiNode, depth: Int, count: Int, expanded: Bool) -> some View {
        Button { toggleCollapsed(node.id) } label: {
            HStack(spacing: 0) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Palette.tertiary)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .frame(width: 24, height: 44)
                HStack(spacing: 10) {
                    Image(systemName: expanded ? "folder" : "folder.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.inkSoft)
                        .frame(width: 30, height: 30)
                    Text(node.title).font(.geist(15, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    Spacer(minLength: 6)
                    Text("\(count)").font(.geist(12.5)).foregroundStyle(Palette.tertiary)
                }
                .padding(.horizontal, 8)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
        .padding(.leading, CGFloat(depth) * 18)
        .padding(.top, depth == 0 ? 6 : 0)
        .accessibilityLabel("Ordner \(node.title), \(count) Einträge, \(expanded ? "geöffnet" : "zu")")
    }

    // MARK: Rows & groups

    private func row(
        _ ref: DocumentRef, icon: String, title: String, detail: String?, depth: Int = 0,
        disclosure: Bool? = nil, toggle: @escaping () -> Void = {}
    ) -> some View {
        let isOn = shell.openDocument == ref
        return HStack(spacing: 0) {
            if let disclosure {
                Button(action: toggle) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.tertiary)
                        .rotationEffect(.degrees(disclosure ? 90 : 0))
                        .frame(width: 24, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityLabel(disclosure ? "Unternotizen ausblenden" : "Unternotizen zeigen")
            } else {
                Color.clear.frame(width: 24, height: 1)
            }
            Button { open(ref) } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isOn ? Palette.limeInk : Palette.inkSoft)
                        .frame(width: 30, height: 30)
                        .background(isOn ? Palette.lime : Palette.fill, in: .rect(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(WissenFacts.displayTitle(title))
                            .font(.geist(15, .medium))
                            .foregroundStyle(title.isEmpty ? Palette.secondary : Palette.ink)
                            .lineLimit(1)
                        if let detail, !detail.isEmpty {
                            Text(detail).font(.geist(12)).foregroundStyle(Palette.tertiary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 6)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(rowBackground(isOn), in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(isOn ? Palette.limeDeep : .clear, lineWidth: 1.5))
                .contentShape(.rect)
            }
            .buttonStyle(.pressSoft)
        }
        .padding(.leading, CGFloat(depth) * 18)
    }

    private func rowBackground(_ isOn: Bool) -> Color {
        isOn ? Palette.lime.opacity(0.18) : .clear
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.geist(12.5, .semibold))
                .foregroundStyle(Palette.tertiary)
                .padding(.leading, isWide ? 8 : 4)
                .padding(.bottom, 4)
            content()
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.geist(14))
            .foregroundStyle(Palette.tertiary)
            .padding(.horizontal, isWide ? 8 : 4)
            .padding(.vertical, 6)
    }

    @ViewBuilder
    private var stateOverlay: some View {
        switch store.state {
        case .failed(let message) where store.quickNotes.isEmpty && store.wiki.isEmpty && store.meetings.isEmpty:
            EmptyState(icon: "wifi.exclamationmark", title: "Wissen nicht geladen", message: message,
                       action: ("Erneut versuchen", { Task { await store.load() } }))
        case .loading where store.quickNotes.isEmpty && store.wiki.isEmpty && store.meetings.isEmpty:
            LoadingBoard()
        default:
            EmptyView()
        }
    }

    // MARK: Tree state & search

    private var collapsed: Set<String> {
        Set(collapsedRaw.split(separator: ",").map(String.init))
    }

    private func toggleCollapsed(_ id: String) {
        var set = collapsed
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        animate(Motion.snappy) { collapsedRaw = set.sorted().joined(separator: ",") }
    }

    private var searchQuery: String {
        shell.search.trimmingCharacters(in: .whitespaces)
    }

    private func matches(_ title: String, _ query: String) -> Bool {
        query.isEmpty || title.localizedStandardContains(query)
    }

    /// Visible rows of a tree: collapsed branches hide their children; a
    /// search shows every match with the folders leading to it.
    private func flatten<Item>(_ nodes: [OutlineNode<Item>], matching query: String, depth: Int = 0)
        -> [(node: OutlineNode<Item>, depth: Int)] where Item: Identifiable & Hashable & Sendable, Item.ID == String {
        nodes.flatMap { node -> [(node: OutlineNode<Item>, depth: Int)] in
            let title = (node.item as? API.NoteItem)?.title ?? (node.item as? API.WikiNode)?.title ?? ""
            if query.isEmpty {
                let children = collapsed.contains(node.id) ? [] : flatten(node.children, matching: query, depth: depth + 1)
                return [(node, depth)] + children
            }
            let children = flatten(node.children, matching: query, depth: depth + 1)
            return matches(title, query) || !children.isEmpty ? [(node, depth)] + children : []
        }
    }

    private func open(_ ref: DocumentRef) {
        animate(Motion.panel) { shell.openDocument = ref }
    }
}
