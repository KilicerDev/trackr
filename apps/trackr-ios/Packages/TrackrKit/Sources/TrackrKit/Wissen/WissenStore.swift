//
//  The "Wissen" section: my notes, meetings and the wiki — the three views of
//  one document system (see API/Wissen.swift). Lists only; an open document
//  lives in a CollabSession.
//

import Foundation
import Observation

@Observable @MainActor
public final class WissenStore {
    public enum Scope: String, CaseIterable, Sendable { case notes, meetings, wiki }

    public private(set) var quickNotes: [API.NoteItem] = []
    public private(set) var sharedNotes: [API.NoteItem] = []
    public private(set) var meetings: [API.NoteItem] = []
    public private(set) var wiki: [API.WikiNode] = []
    public private(set) var templates: [API.NoteTemplate] = []
    public private(set) var state: LoadState = .idle

    private let client: APIClient
    private let now: @Sendable () -> Date
    private let flight = SingleFlight()

    public init(client: APIClient, now: @escaping @Sendable () -> Date = { .now }) {
        self.client = client
        self.now = now
    }

    // MARK: Derived

    /// My quick notes as the sidebar tree.
    public var noteTree: [OutlineNode<API.NoteItem>] {
        Outline.build(quickNotes, parent: \.parentId, order: API.NoteItem.sidebarOrder)
    }

    public var pinnedNotes: [API.NoteItem] {
        quickNotes.filter(\.pinned).sorted { $0.updatedAt > $1.updatedAt }
    }

    public var meetingSections: [MeetingSection] {
        MeetingSections.group(meetings, now: now())
    }

    public func meetings(forProject projectID: String) -> [API.NoteItem] {
        meetings.filter { $0.projectId == projectID }
    }

    public func meetings(forTask taskID: String) -> [API.NoteItem] {
        meetings.filter { $0.taskId == taskID }
    }

    /// Meetings on a calendar day (`yyyy-MM-dd`) — for "Meine Woche".
    public func meetings(onDay day: String) -> [API.NoteItem] {
        meetings.filter { $0.meetingDate == day }
    }

    public var wikiTree: [OutlineNode<API.WikiNode>] {
        Outline.build(wiki, parent: \.parentId, order: API.WikiNode.sidebarOrder)
    }

    /// Folders a page can go into, with their depth, in tree order.
    public var wikiFolders: [(folder: API.WikiNode, depth: Int)] {
        func walk(_ nodes: [OutlineNode<API.WikiNode>], depth: Int) -> [(API.WikiNode, Int)] {
            nodes.flatMap { node -> [(API.WikiNode, Int)] in
                guard node.item.isFolder else { return [] }
                return [(node.item, depth)] + walk(node.children, depth: depth + 1)
            }
        }
        return walk(wikiTree, depth: 0).map { (folder: $0.0, depth: $0.1) }
    }

    /// The note and its sub-notes — what "Ins Wiki übernehmen" will move.
    public func subtree(ofNote id: String) -> [API.NoteItem] {
        func find(_ nodes: [OutlineNode<API.NoteItem>]) -> OutlineNode<API.NoteItem>? {
            for node in nodes {
                if node.id == id { return node }
                if let hit = find(node.children) { return hit }
            }
            return nil
        }
        return find(noteTree)?.flattened ?? []
    }

    // MARK: Loading

    /// Lists and the wiki tree, one request each (never two loads at once).
    /// Writes below patch the lists in place instead of reloading them.
    public func load() async {
        await flight.run { await self.fetch() }
    }

    private func fetch() async {
        let previous = state
        state = .loading
        do {
            async let lists = client.noteLists()
            async let tree = client.wikiTree()
            let (l, t) = try await (lists, tree)
            apply(lists: l, wiki: t)
            state = .loaded
        } catch where error.isCancellation {
            state = previous
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func apply(lists: API.NoteLists, wiki: [API.WikiNode]) {
        quickNotes = lists.quick
        sharedNotes = lists.shared
        meetings = lists.meetings
        self.wiki = wiki
    }

    /// Templates for "Neues Meeting" — fetched once per session.
    public func loadTemplatesIfNeeded() async throws {
        guard templates.isEmpty else { return }
        templates = try await client.noteTemplates()
    }

    // MARK: Notes

    @discardableResult
    public func createNote(title: String, body: String? = nil, parentID: String? = nil) async throws -> API.CreatedDocument {
        let created = try await client.createQuickNote(title: title, body: body, parentId: parentID)
        let order = (quickNotes.filter { $0.parentId == parentID }.map(\.sortOrder).max() ?? -1) + 1
        quickNotes.append(API.NoteItem(
            id: created.id, kind: .quick, title: title, icon: "file", pinned: false, parentId: parentID,
            sortOrder: order, updatedAt: Self.stamp(now()), meetingDate: nil, projectId: nil, taskId: nil
        ))
        return created
    }

    @discardableResult
    public func createMeeting(
        title: String, projectID: String, day: Date, taskID: String? = nil, templateID: String? = nil
    ) async throws -> API.CreatedDocument {
        let dayString = Day.string(from: day)
        let created = try await client.createMeeting(
            title: title, projectId: projectID, meetingDate: dayString, taskId: taskID, templateId: templateID
        )
        meetings.append(API.NoteItem(
            id: created.id, kind: .meeting, title: title, icon: "users", pinned: false, parentId: nil,
            sortOrder: 0, updatedAt: Self.stamp(now()), meetingDate: dayString, projectId: projectID, taskId: taskID
        ))
        return created
    }

    public func renameNote(_ id: String, to title: String) async throws {
        try await client.updateNote(id: id, API.NotePatch(title: title))
        patchNote(id) { $0.with(title: title, updatedAt: Self.stamp(now())) }
    }

    public func setPinned(_ id: String, _ pinned: Bool) async throws {
        patchNote(id) { $0.with(pinned: pinned) }
        do {
            try await client.updateNote(id: id, API.NotePatch(pinned: pinned))
        } catch {
            patchNote(id) { $0.with(pinned: !pinned) }
            throw error
        }
    }

    /// Move a meeting to another day.
    public func setMeetingDay(_ id: String, day: Date) async throws {
        let dayString = Day.string(from: day)
        try await client.updateNote(id: id, API.NotePatch(meetingDate: dayString))
        if let i = meetings.firstIndex(where: { $0.id == id }) {
            let m = meetings[i]
            meetings[i] = API.NoteItem(
                id: m.id, kind: m.kind, title: m.title, icon: m.icon, pinned: m.pinned, parentId: m.parentId,
                sortOrder: m.sortOrder, updatedAt: Self.stamp(now()), meetingDate: dayString,
                projectId: m.projectId, taskId: m.taskId
            )
        }
    }

    /// The note (and, for quick notes, everything under it) is gone.
    public func deleteNote(_ id: String) async throws {
        try await client.deleteNote(id: id)
        let gone = Set(subtree(ofNote: id).map(\.id) + [id])
        quickNotes.removeAll { gone.contains($0.id) }
        meetings.removeAll { $0.id == id }
        sharedNotes.removeAll { $0.id == id }
    }

    /// "Ins Wiki übernehmen". Afterwards the note is gone from my notes and
    /// visible to the whole team in the wiki.
    @discardableResult
    public func publishNote(_ id: String, toFolder folderID: String?) async throws -> API.PublishResult {
        let moving = subtree(ofNote: id)
        let result = try await client.publishNote(id: id, toFolder: folderID)
        let gone = Set(moving.map(\.id))
        quickNotes.removeAll { gone.contains($0.id) }
        if moving.count > 1 {
            // Sub-notes got new page ids we don't know — the tree is one small request.
            if let tree = try? await client.wikiTree() { wiki = tree }
        } else if let root = moving.first {
            let order = (wiki.filter { $0.parentId == folderID }.map(\.sortOrder).max() ?? -1) + 1
            wiki.append(API.WikiNode(
                id: result.pageId, parentId: folderID, title: root.title.isEmpty ? "Untitled" : root.title,
                icon: root.icon == "file" ? "book" : root.icon, isFolder: false, sortOrder: order
            ))
        }
        return result
    }

    private func patchNote(_ id: String, _ change: (API.NoteItem) -> API.NoteItem) {
        if let i = quickNotes.firstIndex(where: { $0.id == id }) { quickNotes[i] = change(quickNotes[i]) }
        if let i = meetings.firstIndex(where: { $0.id == id }) { meetings[i] = change(meetings[i]) }
        if let i = sharedNotes.firstIndex(where: { $0.id == id }) { sharedNotes[i] = change(sharedNotes[i]) }
    }

    // MARK: Wiki

    @discardableResult
    public func createWikiPage(title: String, in folderID: String?, isFolder: Bool = false) async throws -> API.CreatedDocument {
        let created = try await client.createWikiPage(title: title, parentId: folderID, isFolder: isFolder)
        let order = (wiki.filter { $0.parentId == folderID }.map(\.sortOrder).max() ?? -1) + 1
        wiki.append(API.WikiNode(
            id: created.id, parentId: folderID, title: title, icon: isFolder ? "folder" : "book",
            isFolder: isFolder, sortOrder: order
        ))
        return created
    }

    public func renameWikiPage(_ id: String, to title: String) async throws {
        try await client.renameWikiPage(id: id, title: title)
        if let i = wiki.firstIndex(where: { $0.id == id }) { wiki[i] = wiki[i].with(title: title) }
    }

    /// A folder goes with everything in it.
    public func deleteWikiPage(_ id: String) async throws {
        try await client.deleteWikiPage(id: id)
        var gone: Set<String> = [id]
        var grew = true
        while grew {
            let before = gone.count
            for node in wiki where node.parentId.map(gone.contains) == true { gone.insert(node.id) }
            grew = gone.count > before
        }
        wiki.removeAll { gone.contains($0.id) }
    }

    /// Move into `folderID` (nil = top level), after its current children.
    public func moveWikiPage(_ id: String, into folderID: String?) async throws {
        let siblings = wiki.filter { $0.parentId == folderID && $0.id != id }.sorted(by: API.WikiNode.sidebarOrder)
        let ordered = siblings.map(\.id) + [id]
        try await client.moveWikiPage(id: id, parentId: folderID, orderedIds: ordered)
        for (order, sid) in ordered.enumerated() {
            if let i = wiki.firstIndex(where: { $0.id == sid }) {
                wiki[i] = wiki[i].with(parentId: .some(folderID), sortOrder: order)
            }
        }
    }

    // MARK: Helpers

    nonisolated static func stamp(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted))
    }
}

extension API.NoteItem {
    func with(title: String? = nil, pinned: Bool? = nil, updatedAt: String? = nil) -> Self {
        Self(
            id: id, kind: kind, title: title ?? self.title, icon: icon, pinned: pinned ?? self.pinned,
            parentId: parentId, sortOrder: sortOrder, updatedAt: updatedAt ?? self.updatedAt,
            meetingDate: meetingDate, projectId: projectId, taskId: taskId
        )
    }
}

extension API.WikiNode {
    func with(title: String? = nil, parentId: String?? = nil, sortOrder: Int? = nil) -> Self {
        Self(
            id: id, parentId: parentId ?? self.parentId, title: title ?? self.title, icon: icon,
            isFolder: isFolder, sortOrder: sortOrder ?? self.sortOrder
        )
    }
}
