import Foundation

public enum APIError: LocalizedError, Equatable {
    case invalidURL
    case notATrackrServer
    case unauthorized
    case server(status: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL: "That doesn't look like a valid server address."
        case .notATrackrServer: "No trackr server found at that address."
        case .unauthorized: "Your session has expired. Please sign in again."
        case .server(_, let message): message
        }
    }
}

extension Error {
    /// A request that was abandoned (the view that started it went away or
    /// restarted its task) — not something to show the user.
    public var isCancellation: Bool {
        if self is CancellationError { return true }
        if let url = self as? URLError, url.code == .cancelled { return true }
        return false
    }
}
