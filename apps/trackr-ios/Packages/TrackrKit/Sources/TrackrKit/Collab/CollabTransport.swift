//
//  The byte pipe under a collab session. Production uses a WebSocket to the
//  server's /collab endpoint; tests plug in an in-memory server.
//

import Foundation

public protocol CollabTransport: Sendable {
    func send(_ data: Data) async throws
    /// Next binary frame; throws when the connection is gone.
    func receive() async throws -> Data
    func close() async
}

/// Opens a fresh transport per connection attempt.
public typealias CollabTransportFactory = @Sendable () async throws -> any CollabTransport

public final class WebSocketCollabTransport: CollabTransport {
    private let task: URLSessionWebSocketTask

    public init(url: URL, session: URLSession = .shared) {
        task = session.webSocketTask(with: url)
        task.maximumMessageSize = 64 * 1024 * 1024
        task.resume()
    }

    public func send(_ data: Data) async throws {
        try await task.send(.data(data))
    }

    public func receive() async throws -> Data {
        switch try await task.receive() {
        case .data(let data): return data
        case .string(let string): return Data(string.utf8)
        @unknown default: return Data()
        }
    }

    public func close() async {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
