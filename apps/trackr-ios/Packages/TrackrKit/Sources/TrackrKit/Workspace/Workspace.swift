//
//  Everything that belongs to the one active server: its API client, the
//  signed-in user and their capabilities. A fresh Workspace is created on
//  every sign-in / switch, so nothing can leak between servers. Domain
//  stores (tasks, tickets, …) hang off this object as they get built.
//

import Foundation
import Observation

@Observable @MainActor
public final class Workspace: Identifiable {
    public let client: APIClient
    public let tasks: TaskStore
    public private(set) var me: API.Me?
    public private(set) var loadError: String?

    public nonisolated var host: URL { client.baseURL }
    public nonisolated var id: URL { host }

    public init(client: APIClient) {
        self.client = client
        tasks = TaskStore(client: client)
    }

    /// Refreshes `me`. Failures keep the last known value.
    public func refresh() async {
        do {
            me = try await client.me()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}
