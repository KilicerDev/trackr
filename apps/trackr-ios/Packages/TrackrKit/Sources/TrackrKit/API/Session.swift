import Foundation

// MARK: - Shapes

extension API {
    /// GET /api/v1/instance — unauthenticated probe for a typed-in server.
    public struct Instance: Codable, Sendable {
        public struct Branding: Codable, Sendable {
            public let name: String?
            public let logoUrl: String?
        }

        public let name: String
        public let version: String?
        public let api: Int?
        public let branding: Branding?
    }

    /// GET /api/v1/me — the signed-in user, what they may see, unread count.
    public struct Me: Codable, Sendable {
        public struct User: Codable, Sendable {
            public let id: String
            public let name: String
            public let email: String
            public let image: String?
        }

        public struct Surfaces: Codable, Sendable {
            public let tickets: Bool
            public let chat: Bool
            public let tasks: Bool
            public let projects: Bool
            public let wiki: Bool
            public let notes: Bool
            public let admin: Bool
        }

        public struct QuickCreate: Codable, Sendable {
            public let ticket: Bool
            public let task: Bool
            public let note: Bool
        }

        public struct Capabilities: Codable, Sendable {
            public let userType: String
            public let isAdmin: Bool
            public let surfaces: Surfaces
            public let quickCreate: QuickCreate
            /// Global permissions (role grants not tied to an org or project).
            public let global: [String]?

            /// "Neues Projekt" — the server checks `project.create` again.
            public var canCreateProjects: Bool { global?.contains("project.create") ?? false }
        }

        public struct Org: Codable, Sendable, Hashable, Identifiable {
            public let id: String
            public let slug: String
            public let name: String
            public let color: String?
        }

        public let user: User
        public let capabilities: Capabilities
        public let orgs: [Org]
        public let unreadCount: Int
    }
}

// MARK: - Endpoints

extension APIClient {
    public func instance() async throws -> API.Instance {
        try await get("/api/v1/instance", authenticated: false)
    }

    /// better-auth get-session: 200 with a literal `null` body means the
    /// token is dead. Must NOT trip the global 401 hook — this is the probe
    /// deciding whether we're signed in at all.
    public func validateSession(timeout: TimeInterval? = nil) async throws -> Bool {
        let (data, _) = try await raw("GET", "/api/auth/get-session", allowUnauthorized: true, timeout: timeout)
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && text != "null"
    }

    /// Best effort — the local wipe happens regardless.
    public func signOutRemote() async {
        struct Empty: Encodable {}
        let _: API.OK? = try? await post("/api/auth/sign-out", body: Empty())
    }

    public func me() async throws -> API.Me {
        try await get("/api/v1/me")
    }
}
