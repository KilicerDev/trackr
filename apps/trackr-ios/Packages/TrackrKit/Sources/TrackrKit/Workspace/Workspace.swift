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
    public let tickets: TicketStore
    public let projects: ProjectStore
    public let savedViews: SavedViewStore
    public let timer: TaskTimer
    public let week: WeekStore
    public let inbox: InboxStore
    public let projectDetails: ProjectDetailStore
    /// Notes, meetings and the wiki ("Wissen").
    public let wissen: WissenStore
    public private(set) var me: API.Me?
    public private(set) var loadError: String?

    @ObservationIgnored private var live: LiveUpdates?
    /// One JavaScriptCore engine for every open document (loading it costs
    /// more than opening a document in it).
    @ObservationIgnored private var engine: CollabEngine?

    public nonisolated var host: URL { client.baseURL }
    public nonisolated var id: URL { host }

    public init(client: APIClient) {
        self.client = client
        tasks = TaskStore(client: client)
        tickets = TicketStore(client: client)
        projects = ProjectStore(client: client)
        savedViews = SavedViewStore(client: client)
        timer = TaskTimer(host: client.baseURL, tasks: tasks)
        week = WeekStore(client: client, tasks: tasks)
        inbox = InboxStore(client: client)
        projectDetails = ProjectDetailStore(client: client, tasks: tasks, projects: projects)
        wissen = WissenStore(client: client)
    }

    // MARK: - Documents

    /// A live session for a wiki page's or note's document (`documentId`).
    /// Call `start()` on it to connect; `stop()` when the document closes.
    public func collabSession(documentID: String) throws -> CollabSession {
        if engine == nil { engine = try CollabEngine() }
        let client = client
        guard let socket = client.collabSocketURL() else { throw URLError(.badURL) }
        return CollabSession(
            engine: engine!,
            documentName: documentID,
            token: { try await client.collabToken().token },
            connect: { WebSocketCollabTransport(url: socket) }
        )
    }

    // MARK: - Live updates

    /// Listen for server changes while the app is in the foreground.
    public func startLiveUpdates() {
        if live == nil {
            live = LiveUpdates(client: client) { [weak self] batch in await self?.apply(batch) }
        }
        live?.start()
    }

    /// Disconnect (app in background): no open connection, no traffic.
    public func stopLiveUpdates() {
        live?.stop()
    }

    private func apply(_ batch: LiveUpdates.Batch) async {
        if batch.inbox {
            if let fresh = try? await client.me() { me = fresh }
            if inbox.state != .idle { await inbox.load() }
        }
        // Only lists the user has opened; the others load fresh when opened.
        if tasks.state != .idle {
            for id in batch.tasks { try? await tasks.refreshDetail(id: id) }
        }
        if tickets.state != .idle {
            for id in batch.tickets { try? await tickets.refreshDetail(id: id, insertIfNew: true) }
        }
    }

    /// Loads the shared directories (projects) if they're missing — e.g. the
    /// server was unreachable at launch. Screens call this when they reload.
    public func loadDirectoriesIfNeeded() async {
        async let views: Void = savedViews.state == .loaded ? () : savedViews.load()
        if projects.state != .loaded { await projects.load() }
        await views
    }

    /// Refreshes `me` and the shared directories (projects). Failures keep
    /// the last known values.
    public func refresh() async {
        async let directories: Void = projects.load()
        async let views: Void = savedViews.load()
        do {
            me = try await client.me()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
        await directories
        await views
    }
}
