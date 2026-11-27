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

    /// Published project templates; loaded when "Neues Projekt" opens.
    public private(set) var templates: [API.ProjectTemplate] = []

    public func loadTemplates() async {
        if let fresh = try? await client.projectTemplates() { templates = fresh }
    }

    /// Create it, then fetch just that one into the list (not the whole list).
    @discardableResult
    public func create(_ project: API.NewProject) async throws -> API.Project {
        let created = try await client.createProject(project)
        let fresh = try await client.project(id: created.id)
        projects.removeAll { $0.id == fresh.id }
        projects.insert(fresh, at: 0)
        return fresh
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
