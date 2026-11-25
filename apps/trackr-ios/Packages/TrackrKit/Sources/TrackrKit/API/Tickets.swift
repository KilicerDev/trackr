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
        public let createdAt: String?
        public let updatedAt: String?

        enum CodingKeys: String, CodingKey {
            case id, key = "displayId"
            case orgId, orgSlug, orgName, orgColor, subject, description, status, priority, category,
                 channel, customerId, assignees, tags, checklist, messageCount, lastMessageAt,
                 createdAt, updatedAt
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
        public let authors: [String: DisplayUser]
        public let assignableUsers: [PickerUser]
        public let canEdit: Bool
        public let canComment: Bool
        public let canInternalNote: Bool
        public let linkedTasks: [LinkedTask]
    }

    public struct Created: Codable, Sendable {
        public let id: String
    }

    public struct CreatedTask: Codable, Sendable {
        /// Task UUID.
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

    /// A public reply, or a staff-only internal note.
    public func postTicketMessage(id: String, body: String, internal: Bool) async throws -> API.Created {
        struct Body: Encodable {
            let body: String
            let `internal`: Bool
        }
        return try await post("/api/v1/tickets/\(id)/messages", body: Body(body: body, internal: `internal`))
    }
}
