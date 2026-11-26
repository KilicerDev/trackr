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

    public func load() async {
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

    public func loadTemplates() async throws {
        templates = try await client.noteTemplates()
    }

    // MARK: Notes

    @discardableResult
    public func createNote(title: String, body: String? = nil, parentID: String? = nil) async throws -> API.CreatedDocument {
        let created = try await client.createQuickNote(title: title, body: body, parentId: parentID)
        await load()
        return created
    }

    @discardableResult
    public func createMeeting(
        title: String, projectID: String, day: Date, taskID: String? = nil, templateID: String? = nil
    ) async throws -> API.CreatedDocument {
        let created = try await client.createMeeting(
            title: title, projectId: projectID, meetingDate: Day.string(from: day), taskId: taskID, templateId: templateID
        )
        await load()
        return created
    }

    public func renameNote(_ id: String, to title: String) async throws {
        try await client.updateNote(id: id, API.NotePatch(title: title))
        await load()
    }

    public func setPinned(_ id: String, _ pinned: Bool) async throws {
        try await client.updateNote(id: id, API.NotePatch(pinned: pinned))
        await load()
    }

    public func deleteNote(_ id: String) async throws {
        try await client.deleteNote(id: id)
        await load()
    }

    /// "Ins Wiki übernehmen". Afterwards the note is gone from my notes and
    /// visible to the whole team in the wiki.
    @discardableResult
    public func publishNote(_ id: String, toFolder folderID: String?) async throws -> API.PublishResult {
        let result = try await client.publishNote(id: id, toFolder: folderID)
        await load()
        return result
    }

    // MARK: Wiki

    @discardableResult
    public func createWikiPage(title: String, in folderID: String?, isFolder: Bool = false) async throws -> API.CreatedDocument {
        let created = try await client.createWikiPage(title: title, parentId: folderID, isFolder: isFolder)
        await load()
        return created
    }

    public func renameWikiPage(_ id: String, to title: String) async throws {
        try await client.renameWikiPage(id: id, title: title)
        await load()
    }

    public func deleteWikiPage(_ id: String) async throws {
        try await client.deleteWikiPage(id: id)
        await load()
    }

    /// Move into `folderID` (nil = top level), appended after its current children.
    public func moveWikiPage(_ id: String, into folderID: String?) async throws {
        let siblings = wiki.filter { $0.parentId == folderID && $0.id != id }.sorted(by: API.WikiNode.sidebarOrder)
        try await client.moveWikiPage(id: id, parentId: folderID, orderedIds: siblings.map(\.id) + [id])
        await load()
    }
}
