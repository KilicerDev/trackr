import Foundation

// MARK: - Shapes

extension API {
    /// Name + color only — the server's display directory for user ids.
    public struct DisplayUser: Codable, Sendable, Hashable {
        public let name: String
        public let color: String

        public init(name: String, color: String) {
            self.name = name
            self.color = color
        }
    }

    public struct PickerUser: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let color: String

        public init(id: String, name: String, color: String) {
            self.id = id
            self.name = name
            self.color = color
        }
    }

    public struct ChecklistEntry: Codable, Sendable, Hashable {
        /// nil for items created on this device; the server assigns one.
        public var id: String?
        public var text: String
        public var done: Bool

        public init(id: String? = nil, text: String, done: Bool = false) {
            self.id = id
            self.text = text
            self.done = done
        }
    }

    public struct TaskComment: Codable, Sendable, Hashable {
        public let id: String?
        public let user: String
        public let date: String
        public let text: String
        public let createdAt: String?
        /// Files attached to this comment.
        public let files: [Attachment]?
    }

    /// One time-log entry: minutes on a calendar day.
    public struct TimeLog: Codable, Sendable, Hashable {
        public let user: String
        /// Day, "yyyy-MM-dd".
        public let date: String
        public let minutes: Int
        public let note: String?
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
        public var title: String
        // var: stores apply optimistic edits to their copy.
        public var status: String
        public var priority: String
        public var type: String?
        /// Project key.
        public let project: String
        /// Day, "yyyy-MM-dd".
        public var due: String?
        /// Minutes.
        public var estimate: Int?
        public var assignees: [String]?
        public var tags: [String]?
        public let createdBy: String?
        public let createdAt: String?
        public let updated: String?
        public var description: String?
        public var checklist: [ChecklistEntry]?
        public let comments: [TaskComment]?
        /// Some prerequisite isn't done yet.
        public var blocked: Bool?
        /// Prerequisites (same project), by key.
        public var dependsOn: [TaskLink]?
        /// Tasks waiting on this one (detail only).
        public let dependents: [TaskLink]?
        public let loggedMinutes: Int?
        public var checklistDone: Int?
        public var checklistTotal: Int?
        /// Day this task is planned into the caller's week, "yyyy-MM-dd".
        public var plannedFor: String?
        /// Day, "yyyy-MM-dd".
        public let startDate: String?
        /// Detail only.
        public let timeLogs: [TimeLog]?
        public let sourceTicket: SourceTicket?

        enum CodingKeys: String, CodingKey {
            case id = "uuid", key = "id"
            case title, status, priority, type, project, due, estimate, assignees, tags,
                 createdBy, createdAt, updated, description, checklist, comments, blocked,
                 dependsOn, dependents, loggedMinutes, checklistDone, checklistTotal, plannedFor, startDate, timeLogs, sourceTicket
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
        /// Files on the task itself (newest first); comment files ride on
        /// `task.comments[].files`.
        public let attachments: [Attachment]?
        /// Display directory for creator, assignees, commenters.
        public let authors: [String: DisplayUser]
        public let assignableUsers: [PickerUser]
        /// Who an @-mention in a comment can reach (project readers the
        /// viewer may know about). Nil from servers that predate mentions.
        public let mentionUsers: [MentionUser]?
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

/// A field change in a PATCH: a new value, or clearing it (sent as null).
public enum FieldChange<Value: Encodable & Sendable>: Encodable, Sendable {
    case set(Value)
    case clear

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .set(let value): try container.encode(value)
        case .clear: try container.encodeNil()
        }
    }
}

extension API {
    /// Another task this one depends on (or that depends on it).
    public struct TaskLink: Codable, Sendable, Hashable, Identifiable {
        /// UUID.
        public let id: String
        /// Human key, e.g. "WEB-12".
        public let key: String
        public let title: String
        public let status: String

        enum CodingKeys: String, CodingKey { case id = "uuid", key = "id", title, status }

        public init(id: String, key: String, title: String, status: String) {
            self.id = id
            self.key = key
            self.title = title
            self.status = status
        }

        public var taskStatus: TaskStatus { TaskStatus(rawValue: status) ?? .todo }
    }
}

/// PATCH body — only set fields are sent.
public struct TaskPatch: Encodable, Sendable {
    public var status: TaskStatus.RawValue?
    public var priority: TaskPriority.RawValue?
    public var type: TaskType.RawValue?
    public var title: String?
    public var description: String?
    /// Day, "yyyy-MM-dd".
    public var due: FieldChange<String>?
    /// Minutes.
    public var estimate: FieldChange<Int>?
    public var tags: [String]?
    public var checklist: [API.ChecklistEntry]?
    public var assigneeIds: [String]?
    /// Plans the task into the caller's week (day), or takes it out.
    public var plannedFor: FieldChange<String>?
    /// The full prerequisite set (task UUIDs, same project); [] clears.
    public var dependsOnIds: [String]?

    public init(
        status: TaskStatus? = nil, priority: TaskPriority? = nil, type: TaskType? = nil,
        title: String? = nil, description: String? = nil,
        due: FieldChange<String>? = nil, estimate: FieldChange<Int>? = nil,
        tags: [String]? = nil, checklist: [API.ChecklistEntry]? = nil, assigneeIds: [String]? = nil,
        plannedFor: FieldChange<String>? = nil, dependsOnIds: [String]? = nil
    ) {
        self.dependsOnIds = dependsOnIds
        self.status = status?.rawValue
        self.priority = priority?.rawValue
        self.type = type?.rawValue
        self.title = title
        self.description = description
        self.due = due
        self.estimate = estimate
        self.tags = tags
        self.checklist = checklist
        self.assigneeIds = assigneeIds
        self.plannedFor = plannedFor
    }
}

/// POST body for a new task. (No checklist on create: TaskStore.create
/// sends it as a PATCH right after.)
public struct NewTask: Encodable, Sendable {
    public var title: String
    public var projectKey: String
    public var description: String?
    public var status: TaskStatus.RawValue?
    public var priority: TaskPriority.RawValue?
    public var type: TaskType.RawValue?
    /// Days, "yyyy-MM-dd".
    public var due: String?
    public var plannedFor: String?
    /// Minutes.
    public var estimate: Int?
    public var tags: [String]?
    public var assigneeIds: [String]?
    /// The note (meeting) the task comes from.
    public var sourceNoteId: String?

    public init(
        title: String, projectKey: String, description: String? = nil,
        status: TaskStatus? = nil, priority: TaskPriority? = nil, type: TaskType? = nil,
        due: String? = nil, plannedFor: String? = nil, estimate: Int? = nil,
        tags: [String]? = nil, assigneeIds: [String]? = nil, sourceNoteId: String? = nil
    ) {
        self.sourceNoteId = sourceNoteId
        self.title = title
        self.projectKey = projectKey
        self.description = description
        self.status = status?.rawValue
        self.priority = priority?.rawValue
        self.type = type?.rawValue
        self.due = due
        self.plannedFor = plannedFor
        self.estimate = estimate
        self.tags = tags
        self.assigneeIds = assigneeIds
    }
}

extension APIClient {
    public func createTask(_ task: NewTask) async throws -> API.CreatedTask {
        try await post("/api/v1/tasks", body: task)
    }

    /// Creates a task with files attached (multipart: the task as `payload`,
    /// each file as an `attachments` part).
    public func createTask(_ task: NewTask, files: [UploadFile]) async throws -> API.CreatedTask {
        guard !files.isEmpty else { return try await createTask(task) }
        var form = MultipartForm()
        form.add(name: "payload", value: String(decoding: try JSONEncoder().encode(task), as: UTF8.self))
        for file in files { form.add(name: "attachments", file: file) }
        let (data, _) = try await multipart("/api/v1/tasks", form: form)
        return try JSONDecoder().decode(API.CreatedTask.self, from: data)
    }

    /// Logs minutes on a calendar day ("yyyy-MM-dd").
    public func logTime(taskID: String, minutes: Int, day: String, note: String? = nil) async throws {
        struct Body: Encodable { let minutes: Int; let date: String; let note: String? }
        let _: API.OK = try await post("/api/v1/tasks/\(taskID)/time", body: Body(minutes: minutes, date: day, note: note))
    }

    public func tasks(scope: TaskScope) async throws -> API.TaskList {
        try await get("/api/v1/tasks", query: [URLQueryItem(name: "scope", value: scope.rawValue)])
    }

    public func task(id: String) async throws -> API.TaskDetail {
        try await get("/api/v1/tasks/\(id)")
    }

    /// A comment, with files as multipart (`payload` + `attachments`).
    public func commentOnTask(id: String, body: String, files: [UploadFile] = []) async throws {
        struct Body: Encodable { let body: String }
        struct Ignored: Decodable {}
        guard !files.isEmpty else {
            let _: Ignored = try await post("/api/v1/tasks/\(id)/comments", body: Body(body: body))
            return
        }
        var form = MultipartForm()
        form.add(name: "payload", value: String(decoding: try JSONEncoder().encode(Body(body: body)), as: UTF8.self))
        for file in files { form.add(name: "attachments", file: file) }
        _ = try await multipart("/api/v1/tasks/\(id)/comments", form: form)
    }

    public func updateTask(id: String, _ change: TaskPatch) async throws {
        let _: API.OK = try await patch("/api/v1/tasks/\(id)", body: change)
    }
}
