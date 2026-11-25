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
