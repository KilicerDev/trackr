import Foundation

// MARK: - Shapes

extension API {
    public struct Project: Codable, Sendable, Hashable, Identifiable {
        public struct Member: Codable, Sendable, Hashable {
            public let id: String
            public let name: String
        }

        public let id: String
        public let key: String
        public let name: String
        public let description: String?
        /// `#rrggbb`.
        public let color: String?
        /// Single character shown in the project tile.
        public let icon: String?
        public let status: String
        public let tags: [String]?
        public let leadId: String?
        public let members: [Member]?
        public let updatedAt: String?

        public var projectStatus: ProjectStatus { ProjectStatus(rawValue: status) ?? .active }
    }

    public struct ProjectList: Codable, Sendable {
        public let projects: [Project]
    }

    /// POST /api/v1/projects — nil fields are left to the server's defaults.
    public struct NewProject: Encodable, Sendable {
        public var name: String
        public var key: String
        public var description: String?
        public var color: String?
        public var status: String?
        public var orgId: String?
        /// A published template whose starter tasks seed the project.
        public var templateId: String?

        public init(name: String, key: String, description: String? = nil, color: String? = nil,
                    status: ProjectStatus? = nil, orgId: String? = nil, templateId: String? = nil) {
            self.name = name
            self.key = key
            self.description = description
            self.color = color
            self.status = status?.rawValue
            self.orgId = orgId
            self.templateId = templateId
        }
    }

    /// A published project template (authored on the web, admin area).
    public struct ProjectTemplate: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let description: String?
        /// `#rrggbb`.
        public let color: String?
        public let icon: String?
        public let taskCount: Int
    }

    struct ProjectTemplateList: Codable, Sendable { let templates: [ProjectTemplate] }

    public struct CreatedProject: Codable, Sendable, Hashable {
        public let id: String
        public let key: String
    }

    struct ProjectEnvelope: Codable, Sendable { let project: Project }
}

// MARK: - Endpoints

extension APIClient {
    public func projects() async throws -> API.ProjectList {
        try await get("/api/v1/projects")
    }

    public func createProject(_ project: API.NewProject) async throws -> API.CreatedProject {
        try await post("/api/v1/projects", body: project)
    }

    /// Published templates for "Neues Projekt".
    public func projectTemplates() async throws -> [API.ProjectTemplate] {
        let list: API.ProjectTemplateList = try await get("/api/v1/projects/templates")
        return list.templates
    }

    /// One project in the list's shape.
    public func project(id: String) async throws -> API.Project {
        let envelope: API.ProjectEnvelope = try await get("/api/v1/projects/\(id)")
        return envelope.project
    }
}
