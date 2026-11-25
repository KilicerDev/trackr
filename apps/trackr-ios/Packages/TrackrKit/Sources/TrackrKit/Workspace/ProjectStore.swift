import Foundation
import Observation

/// The projects the user can see. Small and read-only — loaded with the
/// workspace and used as a directory (names, colors, icons by key) by every
/// screen that shows a project key.
@Observable @MainActor
public final class ProjectStore {
    public private(set) var projects: [API.Project] = []
    public private(set) var state: LoadState = .idle

    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    public func project(key: String) -> API.Project? {
        projects.first { $0.key == key }
    }

    /// Key → display name, for grouping titles.
    public var names: [String: String] {
        Dictionary(projects.map { ($0.key, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    public func load() async {
        let previous = state
        state = .loading
        do {
            projects = try await client.projects().projects
            state = .loaded
        } catch where error.isCancellation {
            state = previous
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
