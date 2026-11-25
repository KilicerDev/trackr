import Foundation
import Observation

/// The workspace's tickets for the current segment, plus edits and replies.
/// Same shape as TaskStore.
@Observable @MainActor
public final class TicketStore {
    public private(set) var tickets: [API.Ticket] = []
    /// Display directory for assignee/customer ids in `tickets`.
    public private(set) var users: [String: API.DisplayUser] = [:]
    public private(set) var state: LoadState = .idle
    public private(set) var segment: TicketSegment = .mine

    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    public func ticket(id: String) -> API.Ticket? {
        tickets.first { $0.id == id }
    }

    /// Org id → name, from the loaded tickets (the API embeds it).
    public var organizationNames: [String: String] {
        Dictionary(tickets.map { ($0.orgId, $0.orgName ?? $0.orgSlug ?? $0.orgId) }, uniquingKeysWith: { first, _ in first })
    }

    /// Org id → `#rrggbb`, for organization markers.
    public var organizationColors: [String: String] {
        Dictionary(tickets.compactMap { t in t.orgColor.map { (t.orgId, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Loading

    public func load(segment: TicketSegment? = nil) async {
        if let segment { self.segment = segment }
        let previous = state
        state = .loading
        do {
            let list = try await client.tickets(segment: self.segment)
            tickets = list.tickets
            users = list.users
            state = .loaded
        } catch where error.isCancellation {
            state = previous
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    public func detail(id: String) async throws -> API.TicketDetail {
        try await client.ticket(id: id)
    }

    // MARK: - Edits

    public func setStatus(_ status: TicketStatus, for id: String) async throws {
        try await update(id, TicketPatch(status: status)) { $0.status = status.rawValue }
    }

    public func setPriority(_ priority: TaskPriority, for id: String) async throws {
        try await update(id, TicketPatch(priority: priority)) { $0.priority = priority.rawValue }
    }

    public func setCategory(_ category: TicketCategory, for id: String) async throws {
        try await update(id, TicketPatch(category: category)) { $0.category = category.rawValue }
    }

    /// Posts a reply or internal note, then refreshes the list so counts and
    /// "last activity" (and server-side status changes) are current.
    public func reply(to id: String, body: String, internal: Bool) async throws {
        _ = try await client.postTicketMessage(id: id, body: body, internal: `internal`)
        await load()
    }

    private func update(_ id: String, _ patch: TicketPatch, apply: (inout API.Ticket) -> Void) async throws {
        guard let index = tickets.firstIndex(where: { $0.id == id }) else { return }
        let previous = tickets[index]
        apply(&tickets[index])
        do {
            try await client.updateTicket(id: id, patch)
        } catch {
            if let index = tickets.firstIndex(where: { $0.id == id }) { tickets[index] = previous }
            throw error
        }
    }
}
