//
//  The user's recent notifications. Loaded once, refreshed when the live
//  stream says the inbox changed; anything that arrives unread after the
//  first load is announced through `arrival` (the island shows it).
//

import Foundation
import Observation

@Observable @MainActor
public final class InboxStore {
    public private(set) var items: [API.Notification] = []
    public private(set) var actors: [String: API.DisplayUser] = [:]
    public private(set) var state: LoadState = .idle
    /// The newest notification that came in while the app was open.
    public private(set) var arrival: API.Notification?

    private let client: APIClient
    @ObservationIgnored private let flight = SingleFlight()
    @ObservationIgnored private var seen: Set<String> = []

    init(client: APIClient) {
        self.client = client
    }

    public var unreadCount: Int { items.count { $0.isUnread } }

    public func load() async {
        await flight.run { [self] in
            let first = state == .idle
            if first { state = .loading }
            do {
                let page = try await client.inbox(limit: 20)
                if !first, let fresh = page.items.first(where: { $0.isUnread && !seen.contains($0.id) }) {
                    arrival = fresh
                }
                seen.formUnion(page.items.map(\.id))
                items = page.items
                actors.merge(page.actors) { _, new in new }
                state = .loaded
            } catch where error.isCancellation {
                if first { state = .idle }
            } catch {
                if first { state = .failed(error.localizedDescription) }
            }
        }
    }

    public func markRead(_ id: String) async {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].isUnread else { return }
        items[index].readAt = ISO8601DateFormatter().string(from: .now)
        do {
            try await client.markNotificationRead(id: id)
        } catch {
            if let index = items.firstIndex(where: { $0.id == id }) { items[index].readAt = nil }
        }
    }

    public func markAllRead() async {
        let previous = items
        let now = ISO8601DateFormatter().string(from: .now)
        for index in items.indices where items[index].isUnread { items[index].readAt = now }
        do {
            try await client.markAllNotificationsRead()
        } catch {
            items = previous
        }
    }
}
