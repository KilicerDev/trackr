import Foundation

// MARK: - Shapes

extension API {
    public struct Ticket: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        /// Human key, e.g. "SIWEB-7".
        public let key: String
        public let orgId: String
        public let orgSlug: String?
        public let orgName: String?
        /// `#rrggbb`.
        public let orgColor: String?
        public var subject: String
        public var description: String?
        // var: stores apply optimistic edits to their copy.
        public var status: String
        public var priority: String
        public var category: String?
        public let channel: String?
        public let customerId: String?
        public var assignees: [String]?
        public var tags: [String]?
        public var checklist: [ChecklistEntry]?
        public let messageCount: Int?
        /// ISO 8601 instant.
        public let lastMessageAt: String?
        /// When staff first replied (ISO 8601); nil = still awaiting one.
        public let firstResponseAt: String?
        public let createdAt: String?
        public let updatedAt: String?

        enum CodingKeys: String, CodingKey {
            case id, key = "displayId"
            case orgId, orgSlug, orgName, orgColor, subject, description, status, priority, category,
                 channel, customerId, assignees, tags, checklist, messageCount, lastMessageAt,
                 firstResponseAt, createdAt, updatedAt
        }

        public var ticketStatus: TicketStatus { TicketStatus(rawValue: status) ?? .open }
        public var ticketPriority: TaskPriority { TaskPriority(rawValue: priority) ?? .medium }
        public var ticketCategory: TicketCategory { category.flatMap(TicketCategory.init(rawValue:)) ?? .general }
    }

    public struct TicketMessage: Codable, Sendable, Hashable, Identifiable {
        /// System events: what changed (`status_changed`, `priority_changed`,
        /// `assigned`, …) with raw before/after values.
        public struct Meta: Codable, Sendable, Hashable {
            public let event: String?
            public let from: String?
            public let to: String?
        }

        public let id: String
        public let authorId: String?
        public let body: String
        /// "comment" or "system" (status/priority/assignee changes).
        public let kind: String
        public let meta: Meta?
        public let isInternalNote: Bool
        public let createdAt: String
        /// Files sent with this message.
        public let attachments: [Attachment]?

        public var isSystem: Bool { kind == "system" }
    }

    public struct LinkedTask: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let displayId: String
        public let title: String
        public let status: String
    }

    public struct TicketList: Codable, Sendable {
        public let tickets: [Ticket]
        public let users: [String: DisplayUser]
    }

    public struct TicketDetail: Codable, Sendable {
        public let ticket: Ticket
        /// Oldest first.
        public let messages: [TicketMessage]
        /// Files on the ticket itself (newest first).
        public let attachments: [Attachment]?
        public let authors: [String: DisplayUser]
        public let assignableUsers: [PickerUser]
        /// The ticket's notify audience for @-mentions; `internal` marks
        /// staff (the only ones offered in an internal note).
        public let mentionUsers: [MentionUser]?
        public let canEdit: Bool
        public let canComment: Bool
        public let canInternalNote: Bool
        public let linkedTasks: [LinkedTask]
        /// Pinned by me (the "Beobachtet" segment); nil from older servers.
        public let pinned: Bool?
    }

    public struct Created: Codable, Sendable {
        public let id: String
    }

    /// `{id, displayId}` — returned for new tasks and new tickets.
    public struct CreatedTask: Codable, Sendable {
        /// UUID.
        public let id: String
        public let displayId: String
    }
}

// MARK: - Endpoints

public enum TicketSegment: String, CaseIterable, Sendable {
    /// Customer, creator or assignee.
    case mine
    /// Pinned.
    case watched
    case all
}

/// PATCH body — only set fields are sent. (Checklist: `setTicketChecklist`.)
public struct TicketPatch: Encodable, Sendable {
    public var subject: String?
    public var description: String?
    public var status: TicketStatus.RawValue?
    public var priority: TaskPriority.RawValue?
    public var category: TicketCategory.RawValue?
    public var assigneeIds: [String]?
    public var tags: [String]?

    public init(
        subject: String? = nil, description: String? = nil,
        status: TicketStatus? = nil, priority: TaskPriority? = nil, category: TicketCategory? = nil,
        assigneeIds: [String]? = nil, tags: [String]? = nil
    ) {
        self.subject = subject
        self.description = description
        self.status = status?.rawValue
        self.priority = priority?.rawValue
        self.category = category?.rawValue
        self.assigneeIds = assigneeIds
        self.tags = tags
    }
}

/// POST body for a new ticket. The caller becomes its customer; assignees
/// only stick for agents of the organization (the server drops them otherwise).
public struct NewTicket: Encodable, Sendable {
    public var orgId: String
    public var subject: String
    public var description: String?
    public var priority: TaskPriority.RawValue
    public var category: TicketCategory.RawValue
    public var assigneeIds: [String]?

    public init(orgId: String, subject: String, description: String? = nil,
                priority: TaskPriority = .medium, category: TicketCategory = .general,
                assigneeIds: [String]? = nil) {
        self.orgId = orgId
        self.subject = subject
        self.description = description
        self.priority = priority.rawValue
        self.category = category.rawValue
        self.assigneeIds = assigneeIds
    }
}

/// POST body for turning a ticket into a task.
public struct TaskFromTicket: Encodable, Sendable {
    public var title: String
    public var projectKey: String
    public var description: String?
    public var priority: TaskPriority.RawValue?
    public var type: TaskType.RawValue?
    public var assigneeIds: [String]?

    public init(title: String, projectKey: String, description: String? = nil,
                priority: TaskPriority? = nil, type: TaskType? = nil, assigneeIds: [String]? = nil) {
        self.title = title
        self.projectKey = projectKey
        self.description = description
        self.priority = priority?.rawValue
        self.type = type?.rawValue
        self.assigneeIds = assigneeIds
    }
}

extension APIClient {
    public func tickets(segment: TicketSegment) async throws -> API.TicketList {
        try await get("/api/v1/tickets", query: [URLQueryItem(name: "segment", value: segment.rawValue)])
    }

    /// Opens a ticket; with files it goes multipart (`payload` + `attachments`).
    public func createTicket(_ ticket: NewTicket, files: [UploadFile] = []) async throws -> API.CreatedTask {
        guard !files.isEmpty else { return try await post("/api/v1/tickets", body: ticket) }
        var form = MultipartForm()
        form.add(name: "payload", value: String(decoding: try JSONEncoder().encode(ticket), as: UTF8.self))
        for file in files { form.add(name: "attachments", file: file) }
        let (data, _) = try await multipart("/api/v1/tickets", form: form)
        return try JSONDecoder().decode(API.CreatedTask.self, from: data)
    }

    public func ticket(id: String) async throws -> API.TicketDetail {
        try await get("/api/v1/tickets/\(id)")
    }

    public func updateTicket(id: String, _ change: TicketPatch) async throws {
        let _: API.OK = try await patch("/api/v1/tickets/\(id)", body: change)
    }

    /// Converts the ticket into a linked task (team only). The server carries
    /// the checklist over, shares attachments and leaves an internal note.
    public func createTask(fromTicket id: String, _ draft: TaskFromTicket) async throws -> API.CreatedTask {
        try await post("/api/v1/tickets/\(id)/tasks", body: draft)
    }

    /// Whole-array replace; open to every ticket participant.
    public func setTicketChecklist(id: String, _ checklist: [API.ChecklistEntry]) async throws {
        struct Body: Encodable { let checklist: [API.ChecklistEntry] }
        let _: API.OK = try await put("/api/v1/tickets/\(id)/checklist", body: Body(checklist: checklist))
    }

    /// Pins or unpins the ticket for me (the watched segment).
    public func setTicketPinned(id: String, _ pinned: Bool) async throws {
        struct Empty: Encodable {}
        struct Result: Decodable { let pinned: Bool }
        let _: Result = pinned
            ? try await put("/api/v1/tickets/\(id)/pin", body: Empty())
            : try await delete("/api/v1/tickets/\(id)/pin")
    }

    /// A public reply, or a staff-only internal note.
    /// With files it goes multipart (`payload` + `attachments`).
    public func postTicketMessage(id: String, body: String, internal: Bool, files: [UploadFile] = []) async throws -> API.Created {
        struct Body: Encodable {
            let body: String
            let `internal`: Bool
        }
        let payload = Body(body: body, internal: `internal`)
        guard !files.isEmpty else { return try await post("/api/v1/tickets/\(id)/messages", body: payload) }
        var form = MultipartForm()
        form.add(name: "payload", value: String(decoding: try JSONEncoder().encode(payload), as: UTF8.self))
        for file in files { form.add(name: "attachments", file: file) }
        let (data, _) = try await multipart("/api/v1/tickets/\(id)/messages", form: form)
        return try JSONDecoder().decode(API.Created.self, from: data)
    }
}
