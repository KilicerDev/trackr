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
}

// MARK: - Endpoints

extension APIClient {
    public func projects() async throws -> API.ProjectList {
        try await get("/api/v1/projects")
    }
}
