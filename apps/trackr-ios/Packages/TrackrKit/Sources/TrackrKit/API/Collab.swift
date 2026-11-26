//
//  Collab: the short-lived token that opens the Hocuspocus socket for wiki
//  pages and notes. Valid for a few minutes — fetch one per connection.
//

import Foundation

extension API {
    public struct CollabToken: Codable, Sendable {
        public let token: String
        /// Socket path on the same host, e.g. "/collab".
        public let path: String
    }
}

extension APIClient {
    public func collabToken() async throws -> API.CollabToken {
        try await get("/api/v1/collab-token")
    }

    /// ws(s)://<host>/collab — the server shares its HTTP port with the socket.
    public nonisolated func collabSocketURL(path: String = "/collab") -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = components.scheme == "http" ? "ws" : "wss"
        components.path = path
        components.query = nil
        return components.url
    }
}
