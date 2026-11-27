import Foundation

// MARK: - Shapes

/// What a block on the week grid is.
public enum ScheduleBlockKind: String, Codable, CaseIterable, Sendable {
    /// A task placed at a time (a task may have several blocks).
    case task
    /// A meeting / appointment of the user's own.
    case event
    /// Lunch and other breaks.
    case `break`
    /// Focus time, no meetings.
    case focus
}

extension API {
    /// One block on the caller's week grid. Times are wall-clock minutes
    /// from midnight on `date`.
    public struct ScheduleBlock: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public var kind: ScheduleBlockKind
        public var taskId: String?
        public var title: String?
        public var location: String?
        /// Day, "yyyy-MM-dd".
        public var date: String
        public var startMinute: Int
        public var durationMinutes: Int
        /// Task blocks: when the session was finished (time logged); nil = open.
        public var finishedAt: String?

        public var endMinute: Int { startMinute + durationMinutes }
        public var isFinished: Bool { finishedAt != nil }

        public init(
            id: String, kind: ScheduleBlockKind, taskId: String? = nil, title: String? = nil,
            location: String? = nil, date: String, startMinute: Int, durationMinutes: Int, finishedAt: String? = nil
        ) {
            self.finishedAt = finishedAt
            self.id = id
            self.kind = kind
            self.taskId = taskId
            self.title = title
            self.location = location
            self.date = date
            self.startMinute = startMinute
            self.durationMinutes = durationMinutes
        }
    }

    /// GET /api/v1/week.
    public struct WeekPlan: Codable, Sendable {
        public struct Capacity: Codable, Sendable, Hashable {
            public let minutesPerDay: Int
            /// ISO weekdays that count (1 = Monday … 7 = Sunday).
            public let workDays: [Int]
        }

        /// Monday, "yyyy-MM-dd".
        public let start: String
        /// The seven days, Monday first.
        public let dates: [String]
        public let blocks: [ScheduleBlock]
        /// The tasks the blocks point at (full shape).
        public let tasks: [Task]
        public let capacity: Capacity
    }
}

/// POST body for a new block.
public struct NewScheduleBlock: Encodable, Sendable {
    public var kind: ScheduleBlockKind
    public var taskId: String?
    public var title: String?
    public var location: String?
    public var date: String
    public var startMinute: Int
    public var durationMinutes: Int

    public init(kind: ScheduleBlockKind, taskId: String? = nil, title: String? = nil, location: String? = nil,
                date: String, startMinute: Int, durationMinutes: Int) {
        self.kind = kind
        self.taskId = taskId
        self.title = title
        self.location = location
        self.date = date
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
    }
}

/// PATCH body — only set fields are sent.
public struct ScheduleBlockPatch: Encodable, Sendable {
    public var date: String?
    public var startMinute: Int?
    public var durationMinutes: Int?
    public var title: String?
    public var location: String?

    public init(date: String? = nil, startMinute: Int? = nil, durationMinutes: Int? = nil,
                title: String? = nil, location: String? = nil) {
        self.date = date
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
        self.title = title
        self.location = location
    }
}

/// What happens with the rest of a task when one of its blocks is finished.
public enum FinishRest: String, Encodable, Sendable {
    /// A block for the rest on the next work day.
    case carry
    /// The task stays planned without a day ("Nicht eingeplant").
    case pool
    /// The task is done (its blocks after today go).
    case done
}

// MARK: - Endpoints

extension APIClient {
    /// The week containing `day` ("yyyy-MM-dd"; the server snaps to Monday).
    public func week(containing day: String) async throws -> API.WeekPlan {
        try await get("/api/v1/week", query: [URLQueryItem(name: "start", value: day)])
    }

    public func createBlock(_ block: NewScheduleBlock) async throws -> API.ScheduleBlock {
        struct Response: Decodable { let block: API.ScheduleBlock }
        let response: Response = try await post("/api/v1/week/blocks", body: block)
        return response.block
    }

    public func updateBlock(id: String, _ change: ScheduleBlockPatch) async throws -> API.ScheduleBlock {
        struct Response: Decodable { let block: API.ScheduleBlock }
        let response: Response = try await patch("/api/v1/week/blocks/\(id)", body: change)
        return response.block
    }

    /// Finishes a task block: logs `minutes`, then handles the rest.
    public func finishBlock(
        id: String, minutes: Int, rest: FinishRest, restMinutes: Int? = nil
    ) async throws -> (block: API.ScheduleBlock, created: API.ScheduleBlock?) {
        struct Body: Encodable { let minutes: Int; let rest: FinishRest; let restMinutes: Int? }
        struct Response: Decodable { let block: API.ScheduleBlock; let created: API.ScheduleBlock? }
        let response: Response = try await post(
            "/api/v1/week/blocks/\(id)/finish", body: Body(minutes: minutes, rest: rest, restMinutes: restMinutes)
        )
        return (response.block, response.created)
    }

    public func deleteBlock(id: String) async throws {
        let _: API.OK = try await delete("/api/v1/week/blocks/\(id)")
    }
}
