/// Shared load status for every domain store.
public enum LoadState: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case failed(String)

    public var errorMessage: String? {
        if case .failed(let message) = self { message } else { nil }
    }
}
