//
//  Live updates over the server's event stream (GET /api/v1/events), kept
//  cheap for the server:
//    • connected only while the app is in the foreground
//    • events are hints; a burst is collected for a second and each changed
//      item is refetched once — one detail request, never a whole list
//    • items of a list that was never opened aren't fetched at all (that
//      list loads fresh when it's opened)
//    • reconnects back off: 2s, 4s, … up to 60s
//

import Foundation

@MainActor
final class LiveUpdates {
    private let client: APIClient
    private let apply: (Batch) async -> Void
    private var connection: Task<Void, Never>?
    private var pending = Batch()
    private var flush: Task<Void, Never>?

    /// What changed since the last flush.
    struct Batch {
        var tasks: Set<String> = []
        var tickets: Set<String> = []
        var inbox = false
        var isEmpty: Bool { tasks.isEmpty && tickets.isEmpty && !inbox }
    }

    private static let collectWindow: Duration = .seconds(1)

    init(client: APIClient, apply: @escaping (Batch) async -> Void) {
        self.client = client
        self.apply = apply
    }

    var isRunning: Bool { connection != nil }

    func start() {
        guard connection == nil else { return }
        connection = Task { [weak self] in await self?.run() }
    }

    func stop() {
        connection?.cancel()
        connection = nil
    }

    // MARK: - Private

    private func run() async {
        var failures = 0
        while !Task.isCancelled {
            do {
                for try await event in try await client.events() {
                    failures = 0
                    receive(event)
                }
            } catch APIError.unauthorized {
                return // the session is dead; AuthSession handles sign-out
            } catch {
                // Network drop or server restart — reconnect below.
            }
            if Task.isCancelled { return }
            failures += 1
            try? await Task.sleep(for: .seconds(min(60, 1 << min(failures, 6))))
        }
    }

    private func receive(_ event: API.Event) {
        switch (event.type, event.entityType, event.entityId) {
        case ("inbox", _, _): pending.inbox = true
        case ("entity", "task", let id?): pending.tasks.insert(id)
        case ("entity", "ticket", let id?): pending.tickets.insert(id)
        default: return // chat, projects: no screens yet
        }
        guard flush == nil else { return }
        flush = Task { [weak self] in
            try? await Task.sleep(for: Self.collectWindow)
            guard let self, !Task.isCancelled else { return }
            let batch = pending
            pending = Batch()
            flush = nil
            if !batch.isEmpty { await apply(batch) }
        }
    }
}
