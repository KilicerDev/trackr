import Foundation

extension API {
    /// One hint from GET /api/v1/events (server-sent events). Hints only —
    /// "this entity changed", "your inbox changed" — never data: the client
    /// refetches through the normal endpoints.
    public struct Event: Codable, Sendable, Hashable {
        /// "entity" or "inbox".
        public let type: String
        /// "task", "ticket", "project", "thread", … for entity events.
        public let entityType: String?
        public let entityId: String?
    }
}

extension APIClient {
    /// Opens the event stream and yields its events until the server or the
    /// network ends it (then the stream finishes or throws; reconnecting is
    /// the caller's job). A 401 throws `APIError.unauthorized`.
    public func events() async throws -> AsyncThrowingStream<API.Event, Error> {
        var request = URLRequest(url: baseURL.appending(path: "/api/v1/events"))
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let token = currentToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        // The server pings every 25s; this is the idle limit between bytes.
        config.timeoutIntervalForRequest = 90
        let session = URLSession(configuration: config)

        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw APIError.unauthorized }
        guard status == 200 else { throw APIError.server(status: status, message: "Event stream unavailable.") }

        return AsyncThrowingStream { continuation in
            let reader = Task {
                do {
                    for try await line in bytes.lines {
                        // "data: {...}" frames; ": ping" comments and "retry:" skipped.
                        guard line.hasPrefix("data:") else { continue }
                        let payload = Data(line.dropFirst(5).trimmingCharacters(in: .whitespaces).utf8)
                        if let event = try? JSONDecoder().decode(API.Event.self, from: payload) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                session.invalidateAndCancel()
            }
            continuation.onTermination = { _ in reader.cancel() }
        }
    }
}
