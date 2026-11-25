import Foundation

// MARK: - Shapes

extension API {
    /// Name + color only — the server's display directory for user ids.
    public struct DisplayUser: Codable, Sendable, Hashable {
        public let name: String
        public let color: String
    }

    public struct PickerUser: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let color: String
    }

    public struct ChecklistEntry: Codable, Sendable, Hashable {
        public let id: String?
        public let text: String
        public let done: Bool
    }

    public struct TaskComment: Codable, Sendable, Hashable {
        public let id: String?
        public let user: String
        public let date: String
        public let text: String
        public let createdAt: String?
    }

    public struct SourceTicket: Codable, Sendable, Hashable {
        public let id: String
        public let displayId: String
    }

    public struct Task: Codable, Sendable, Hashable, Identifiable {
        /// Task UUID — what every endpoint takes.
        public let id: String
        /// Human key, e.g. "SIWEB-55".
        public let key: String
        public let title: String
        // var: stores apply optimistic edits to their copy.
        public var status: String
        public var priority: String
        public let type: String?
        /// Project key.
        public let project: String
        /// Day, "yyyy-MM-dd".
        public let due: String?
        /// Minutes.
        public let estimate: Int?
        public let assignees: [String]?
        public let tags: [String]?
        public let createdBy: String?
        public let createdAt: String?
        public let updated: String?
        public let description: String?
        public let checklist: [ChecklistEntry]?
        public let comments: [TaskComment]?
        public let blocked: Bool?
        public let loggedMinutes: Int?
        public let checklistDone: Int?
        public let checklistTotal: Int?
        public let plannedFor: String?
        public let sourceTicket: SourceTicket?

        enum CodingKeys: String, CodingKey {
            case id = "uuid", key = "id"
            case title, status, priority, type, project, due, estimate, assignees, tags,
                 createdBy, createdAt, updated, description, checklist, comments, blocked,
                 loggedMinutes, checklistDone, checklistTotal, plannedFor, sourceTicket
        }

        // Typed views; unknown server values fall back instead of failing
        // the whole list decode.
        public var taskStatus: TaskStatus { TaskStatus(rawValue: status) ?? .todo }
        public var taskPriority: TaskPriority { TaskPriority(rawValue: priority) ?? .none }
        public var taskType: TaskType { type.flatMap(TaskType.init(rawValue:)) ?? .task }
    }

    public struct TaskList: Codable, Sendable {
        public let tasks: [Task]
        public let users: [String: DisplayUser]
    }

    public struct TaskDetail: Codable, Sendable {
        public let task: Task
        /// Display directory for creator, assignees, commenters.
        public let authors: [String: DisplayUser]
        public let assignableUsers: [PickerUser]
        public let canEdit: Bool
        public let canComment: Bool
    }
}

// MARK: - Endpoints

public enum TaskScope: String, CaseIterable, Sendable {
    /// Assigned to or created by me.
    case mine
    case all
}

/// PATCH body — only non-nil fields are sent.
public struct TaskPatch: Encodable, Sendable {
    public var status: String?
    public var priority: String?
    public var title: String?

    public init(status: TaskStatus? = nil, priority: TaskPriority? = nil, title: String? = nil) {
        self.status = status?.rawValue
        self.priority = priority?.rawValue
        self.title = title
    }
}

extension APIClient {
    public func tasks(scope: TaskScope) async throws -> API.TaskList {
        try await get("/api/v1/tasks", query: [URLQueryItem(name: "scope", value: scope.rawValue)])
    }

    public func task(id: String) async throws -> API.TaskDetail {
        try await get("/api/v1/tasks/\(id)")
    }

    public func commentOnTask(id: String, body: String) async throws {
        struct Body: Encodable { let body: String }
        struct Ignored: Decodable {}
        let _: Ignored = try await post("/api/v1/tasks/\(id)/comments", body: Body(body: body))
    }

    public func updateTask(id: String, _ change: TaskPatch) async throws {
        let _: API.OK = try await patch("/api/v1/tasks/\(id)", body: change)
    }
}
