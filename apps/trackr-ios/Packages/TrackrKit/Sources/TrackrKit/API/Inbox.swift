import Foundation

// MARK: - Shapes

extension API {
    /// One notification (GET /api/v1/inbox): a mention, a ticket reply, an
    /// assignment, something due…
    public struct Notification: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let kind: String
        public let title: String
        public let body: String?
        /// In-app web route ("/tickets/…", "/tasks?task=…").
        public let url: String?
        public let actorId: String?
        /// "task", "ticket", "thread", …
        public let entityType: String?
        public let entityId: String?
        public var readAt: String?
        public let createdAt: String

        public var isUnread: Bool { readAt == nil }
    }

    public struct InboxPage: Codable, Sendable {
        public let items: [Notification]
        /// Display directory for `actorId`s.
        public let actors: [String: DisplayUser]
        public let nextCursor: String?
    }
}

// MARK: - Endpoints

extension APIClient {
    /// Newest first.
    public func inbox(limit: Int = 30, unreadOnly: Bool = false) async throws -> API.InboxPage {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if unreadOnly { query.append(URLQueryItem(name: "filter", value: "unread")) }
        return try await get("/api/v1/inbox", query: query)
    }

    public func markNotificationRead(id: String) async throws {
        struct Body: Encodable { let id: String }
        let _: API.OK = try await post("/api/v1/inbox/read", body: Body(id: id))
    }

    public func markAllNotificationsRead() async throws {
        struct Body: Encodable { let all = true }
        let _: API.OK = try await post("/api/v1/inbox/read", body: Body())
    }
}
