import Foundation

// MARK: - Shapes

extension API {
    /// GET /api/v1/projects/:id/workspace — the project screen in one read.
    public struct ProjectWorkspace: Codable, Sendable {
        public struct Info: Codable, Sendable, Hashable {
            public let id: String
            public let key: String
            public var name: String
            public var description: String?
            public var color: String
            public let icon: String?
            public var status: String
            public let tags: [String]?
            public let orgId: String?
            public let orgName: String?
            public let leadId: String?
            public let createdAt: String?
            public let updatedAt: String?

            public var projectStatus: ProjectStatus { ProjectStatus(rawValue: status) ?? .active }
        }

        public struct Member: Codable, Sendable, Hashable, Identifiable {
            public let id: String
            public let name: String
            /// project.manager | project.member | project.viewer
            public var role: String
        }

        public struct UserMinutes: Codable, Sendable, Hashable {
            public let userId: String
            public let minutes: Int
        }

        public struct WeekMinutes: Codable, Sendable, Hashable {
            /// Monday, "yyyy-MM-dd".
            public let week: String
            public let minutes: Int
        }

        public struct TimeEntry: Codable, Sendable, Hashable, Identifiable {
            public let id: String
            public let taskId: String
            public let userId: String?
            public let minutes: Int
            public let note: String?
            /// Day, "yyyy-MM-dd".
            public let date: String
            /// Not logged: a done task with nothing logged counts as its
            /// estimate, on the day it was closed.
            public let assumed: Bool?

            public var isAssumed: Bool { assumed ?? false }
        }

        public struct Time: Codable, Sendable {
            /// Logged + assumed, per person (busiest first).
            public let byUser: [UserMinutes]
            /// All time on the project (logged + assumed).
            public let totalMinutes: Int?
            /// The assumed part of `totalMinutes`.
            public let assumedMinutes: Int?
            /// Oldest first, this week last.
            public let byWeek: [WeekMinutes]
            /// Newest first.
            public let entries: [TimeEntry]

            public var total: Int { totalMinutes ?? byUser.reduce(0) { $0 + $1.minutes } }
        }

        public struct Meeting: Codable, Sendable, Hashable, Identifiable {
            public let id: String
            public let title: String
            public let meetingDate: String?
            public let updatedAt: String?
            /// Tasks the note produced or is linked to.
            public let taskIds: [String]
        }

        public struct Permissions: Codable, Sendable {
            public let canEdit: Bool
            public let canArchive: Bool
            public let canManageMembers: Bool
            public let isTeam: Bool
        }

        public var project: Info
        public var members: [Member]
        public let users: [String: DisplayUser]
        public let tasks: [Task]
        public let time: Time
        public let meetings: [Meeting]
        public let fileCount: Int
        public let permissions: Permissions
        /// People who can be added as members (managers only).
        public let candidates: [PickerUser]
    }

    /// A file in a project, with the task it hangs on.
    public struct ProjectFile: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let entityType: String
        public let entityId: String
        public let filename: String
        public let mimeType: String
        public let sizeBytes: Int
        public let width: Int?
        public let height: Int?
        public let hasThumbnail: Bool
        public let uploadedBy: String?
        public let createdAt: String?
        public let taskId: String?
        public let taskTitle: String?

        public var attachment: Attachment {
            Attachment(id: id, entityType: entityType, entityId: entityId, filename: filename, mimeType: mimeType,
                       sizeBytes: sizeBytes, width: width, height: height, hasThumbnail: hasThumbnail,
                       uploadedBy: uploadedBy, createdAt: createdAt)
        }
    }

    public struct ProjectFiles: Codable, Sendable {
        public let files: [ProjectFile]
        public let users: [String: DisplayUser]
    }

    /// One line of a project's history.
    public struct ProjectActivityItem: Codable, Sendable, Hashable, Identifiable {
        public struct Actor: Codable, Sendable, Hashable {
            public let id: String?
            public let name: String?
        }

        public let id: String
        public let type: String
        public let taskId: String?
        public let text: String
        public let createdAt: String
        public let actor: Actor?
    }

    public struct ProjectActivity: Codable, Sendable {
        public let items: [ProjectActivityItem]
    }

    /// GET /api/v1/notes/:id.
    public struct NoteDetail: Codable, Sendable {
        public struct Note: Codable, Sendable {
            public let id: String
            public let title: String
            public let bodyHtml: String
            public let meetingDate: String?
            public let updatedAt: String?
        }

        public let note: Note
    }
}

/// PATCH body for a project — only set fields are sent.
public struct ProjectPatch: Encodable, Sendable {
    public var name: String?
    public var description: String?
    public var status: String?
    public var color: String?

    public init(name: String? = nil, description: String? = nil, status: ProjectStatus? = nil, color: String? = nil) {
        self.name = name
        self.description = description
        self.status = status?.rawValue
        self.color = color
    }
}

// MARK: - Endpoints

extension APIClient {
    public func projectWorkspace(id: String) async throws -> API.ProjectWorkspace {
        try await get("/api/v1/projects/\(id)/workspace")
    }

    public func projectFiles(id: String) async throws -> API.ProjectFiles {
        try await get("/api/v1/projects/\(id)/files")
    }

    public func projectActivity(id: String) async throws -> API.ProjectActivity {
        try await get("/api/v1/projects/\(id)/activity")
    }

    public func updateProject(id: String, _ change: ProjectPatch) async throws {
        let _: API.OK = try await patch("/api/v1/projects/\(id)", body: change)
    }

    public func archiveProject(id: String) async throws {
        struct Empty: Encodable {}
        let _: API.OK = try await post("/api/v1/projects/\(id)/archive", body: Empty())
    }

    public func addProjectMember(projectID: String, userID: String, role: String) async throws {
        struct Body: Encodable { let userId: String; let role: String }
        let _: API.OK = try await post("/api/v1/projects/\(projectID)/members", body: Body(userId: userID, role: role))
    }

    public func setProjectMemberRole(projectID: String, userID: String, role: String) async throws {
        struct Body: Encodable { let role: String }
        let _: API.OK = try await patch("/api/v1/projects/\(projectID)/members/\(userID)", body: Body(role: role))
    }

    public func removeProjectMember(projectID: String, userID: String) async throws {
        let _: API.OK = try await delete("/api/v1/projects/\(projectID)/members/\(userID)")
    }

    public func note(id: String) async throws -> API.NoteDetail {
        try await get("/api/v1/notes/\(id)")
    }
}
