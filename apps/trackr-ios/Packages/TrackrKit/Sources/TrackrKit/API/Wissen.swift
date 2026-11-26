//
//  Wissen: quick notes, meeting notes and the wiki. Lists and metadata go
//  through /api/v1; document bodies are edited live over /collab (see
//  Collab/), the `bodyHtml` here is only the read model for a first paint.
//

import Foundation

// MARK: - Shapes

extension API {
    public enum NoteKind: String, Codable, Sendable { case quick, meeting }
    public enum NoteRole: String, Codable, Sendable { case read, write }

    public struct NoteItem: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let kind: NoteKind
        public let title: String
        public let icon: String
        public let pinned: Bool
        public let parentId: String?
        public let sortOrder: Int
        /// ISO-8601 timestamp.
        public let updatedAt: String
        /// `yyyy-MM-dd`, meetings only.
        public let meetingDate: String?
        public let projectId: String?
        public let taskId: String?
    }

    public struct NoteLists: Codable, Sendable {
        /// My quick notes (a tree via `parentId`).
        public let quick: [NoteItem]
        /// Every meeting note, newest meeting first.
        public let meetings: [NoteItem]
        /// Quick notes others shared with me.
        public let shared: [NoteItem]
    }

    /// A note with everything the Wissen screens need (role, documentId).
    /// Named apart from the project workspace's lighter `NoteDetail`.
    public struct NoteDocument: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let kind: NoteKind
        public let title: String
        public let icon: String
        public let pinned: Bool
        public let bodyHtml: String
        public let documentId: String?
        public let role: NoteRole?
        /// Only the owner may delete, pin or move it to the wiki.
        public let isOwner: Bool?
        /// ISO-8601 timestamp, meetings only.
        public let meetingDate: String?
        public let projectId: String?
        public let taskId: String?
        public let updatedAt: String
    }

    struct NoteDocumentEnvelope: Codable, Sendable { let note: NoteDocument }

    public struct NoteTemplate: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let icon: String
        public let isSystem: Bool
        public let ownerId: String?
    }

    public struct NoteTemplateList: Codable, Sendable { public let templates: [NoteTemplate] }

    public struct WikiNode: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let parentId: String?
        public let title: String
        public let icon: String
        public let isFolder: Bool
        public let sortOrder: Int
    }

    public struct WikiTree: Codable, Sendable { public let pages: [WikiNode] }

    public struct WikiPage: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let title: String
        public let icon: String
        public let isFolder: Bool
        public let bodyHtml: String
        /// Nil for folders.
        public let documentId: String?
        public let updatedAt: String
    }

    public struct WikiPageDetail: Codable, Sendable { public let page: WikiPage }

    public struct CreatedDocument: Codable, Sendable, Hashable {
        public let id: String
        public let documentId: String?
    }

    public struct PublishResult: Codable, Sendable, Hashable {
        /// The wiki page holding the note's own content.
        public let pageId: String
        /// Set when sub-notes turned it into a folder.
        public let folderId: String?
        public let moved: Int
    }

    /// PATCH body for a note — nil fields are left out of the JSON.
    public struct NotePatch: Encodable, Sendable {
        public var title: String?
        public var icon: String?
        public var pinned: Bool?
        /// `yyyy-MM-dd` or ISO-8601.
        public var meetingDate: String?
        public var projectId: String?
        /// `.some(nil)` clears the task.
        public var taskId: String??

        public init(
            title: String? = nil, icon: String? = nil, pinned: Bool? = nil,
            meetingDate: String? = nil, projectId: String? = nil, taskId: String?? = nil
        ) {
            self.title = title
            self.icon = icon
            self.pinned = pinned
            self.meetingDate = meetingDate
            self.projectId = projectId
            self.taskId = taskId
        }

        private enum CodingKeys: String, CodingKey { case title, icon, pinned, meetingDate, projectId, taskId }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(title, forKey: .title)
            try c.encodeIfPresent(icon, forKey: .icon)
            try c.encodeIfPresent(pinned, forKey: .pinned)
            try c.encodeIfPresent(meetingDate, forKey: .meetingDate)
            try c.encodeIfPresent(projectId, forKey: .projectId)
            if let taskId { try c.encode(taskId, forKey: .taskId) }
        }
    }
}

// MARK: - Endpoints

extension APIClient {
    private struct Move: Encodable { let parentId: String?; let orderedIds: [String] }

    // Notes

    public func noteLists() async throws -> API.NoteLists {
        try await get("/api/v1/notes/list")
    }

    public func noteDocument(id: String) async throws -> API.NoteDocument {
        let envelope: API.NoteDocumentEnvelope = try await get("/api/v1/notes/\(id)")
        return envelope.note
    }

    public func createQuickNote(title: String, body: String? = nil, parentId: String? = nil) async throws -> API.CreatedDocument {
        struct Body: Encodable { let kind = "quick"; let title: String; let body: String?; let parentId: String? }
        return try await post("/api/v1/notes", body: Body(title: title, body: body, parentId: parentId))
    }

    public func createMeeting(
        title: String, projectId: String, meetingDate: String, taskId: String? = nil, templateId: String? = nil
    ) async throws -> API.CreatedDocument {
        struct Body: Encodable {
            let kind = "meeting"
            let title: String, projectId: String, meetingDate: String
            let taskId: String?, templateId: String?
        }
        return try await post("/api/v1/notes", body: Body(
            title: title, projectId: projectId, meetingDate: meetingDate, taskId: taskId, templateId: templateId
        ))
    }

    public func updateNote(id: String, _ changes: API.NotePatch) async throws {
        let _: API.OK = try await patch("/api/v1/notes/\(id)", body: changes)
    }

    public func deleteNote(id: String) async throws {
        let _: API.OK = try await delete("/api/v1/notes/\(id)")
    }

    public func moveNote(id: String, parentId: String?, orderedIds: [String]) async throws {
        let _: API.OK = try await post("/api/v1/notes/\(id)/move", body: Move(parentId: parentId, orderedIds: orderedIds))
    }

    /// "Ins Wiki übernehmen" — the note (and its sub-notes) become wiki pages.
    public func publishNote(id: String, toFolder folderId: String?) async throws -> API.PublishResult {
        struct Body: Encodable { let parentId: String? }
        return try await post("/api/v1/notes/\(id)/publish", body: Body(parentId: folderId))
    }

    public func noteTemplates() async throws -> [API.NoteTemplate] {
        let list: API.NoteTemplateList = try await get("/api/v1/notes/templates")
        return list.templates
    }

    // Wiki

    public func wikiTree() async throws -> [API.WikiNode] {
        let tree: API.WikiTree = try await get("/api/v1/wiki")
        return tree.pages
    }

    public func wikiPage(id: String) async throws -> API.WikiPage {
        let detail: API.WikiPageDetail = try await get("/api/v1/wiki/\(id)")
        return detail.page
    }

    public func createWikiPage(title: String, parentId: String?, isFolder: Bool = false) async throws -> API.CreatedDocument {
        struct Body: Encodable { let title: String; let parentId: String?; let isFolder: Bool }
        return try await post("/api/v1/wiki", body: Body(title: title, parentId: parentId, isFolder: isFolder))
    }

    public func renameWikiPage(id: String, title: String) async throws {
        struct Body: Encodable { let title: String }
        let _: API.OK = try await patch("/api/v1/wiki/\(id)", body: Body(title: title))
    }

    public func deleteWikiPage(id: String) async throws {
        let _: API.OK = try await delete("/api/v1/wiki/\(id)")
    }

    public func moveWikiPage(id: String, parentId: String?, orderedIds: [String]) async throws {
        let _: API.OK = try await post("/api/v1/wiki/\(id)/move", body: Move(parentId: parentId, orderedIds: orderedIds))
    }
}

// MARK: - Local updates

extension API.NoteDocument {
    /// A copy after a successful rename or date change (keeps screens in step without a refetch).
    public func with(title: String? = nil, meetingDate: String? = nil, pinned: Bool? = nil) -> Self {
        Self(
            id: id, kind: kind, title: title ?? self.title, icon: icon, pinned: pinned ?? self.pinned,
            bodyHtml: bodyHtml, documentId: documentId, role: role, isOwner: isOwner,
            meetingDate: meetingDate ?? self.meetingDate,
            projectId: projectId, taskId: taskId, updatedAt: updatedAt
        )
    }
}

extension API.WikiPage {
    public func with(title: String) -> Self {
        Self(
            id: id, title: title, icon: icon, isFolder: isFolder, bodyHtml: bodyHtml,
            documentId: documentId, updatedAt: updatedAt
        )
    }
}
