import Foundation
import Observation

/// The user's saved views (web "Views" menu). Small and rarely changed:
/// loaded with the workspace like the project directory, then applied
/// locally — choosing a view sends no request.
@Observable @MainActor
public final class SavedViewStore {
    public private(set) var taskViews: [API.SavedTaskView] = []
    public private(set) var state: LoadState = .idle

    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    public func taskView(id: String) -> API.SavedTaskView? {
        taskViews.first { $0.id == id }
    }

    public func load() async {
        state = .loading
        do {
            taskViews = try await client.savedTaskViews()
            state = .loaded
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
