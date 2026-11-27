import Foundation
import Observation

/// The workspace's tickets for the current segment, details, edits and
/// replies. Same request rules as TaskStore: one list request at a time,
/// details kept for a minute, writes refetch only the touched ticket.
@Observable @MainActor
public final class TicketStore {
    public private(set) var tickets: [API.Ticket] = []
    /// Display directory for assignee/customer ids in `tickets`.
    public private(set) var users: [String: API.DisplayUser] = [:]
    /// Detail (messages, permissions, authors) by ticket id.
    public private(set) var details: [String: API.TicketDetail] = [:]
    /// Tickets I pinned, as far as their details told us.
    public private(set) var pinned: Set<String> = []
    public private(set) var state: LoadState = .idle
    public private(set) var segment: TicketSegment = .mine

    private let client: APIClient
    @ObservationIgnored private let listFlight = SingleFlight()
    @ObservationIgnored private var detailTimes = FetchTimes(maxAge: 60)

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

    /// The list. A call while one is in flight joins it.
    public func load(segment: TicketSegment? = nil) async {
        if let segment { self.segment = segment }
        await listFlight.run { [self] in
            let previous = state
            state = .loading
            do {
                let list = try await client.tickets(segment: self.segment)
                tickets = list.tickets
                users = list.users
                detailTimes.reset() // an explicit reload refreshes details too
                state = .loaded
            } catch where error.isCancellation {
                state = previous
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// The detail, from memory if fetched within the last minute.
    public func loadDetail(id: String) async throws {
        guard !detailTimes.isFresh(id) || details[id] == nil else { return }
        try await refreshDetail(id: id)
    }

    /// Fetches one ticket with its conversation and updates its list entry
    /// (message count, last activity, status the server may have changed).
    /// `insertIfNew`: a ticket that just appeared for this user (live event).
    public func refreshDetail(id: String, insertIfNew: Bool = false) async throws {
        let detail = try await client.ticket(id: id)
        details[id] = detail
        detailTimes.mark(id)
        if let isPinned = detail.pinned {
            if isPinned { pinned.insert(id) } else { pinned.remove(id) }
        }
        users.merge(detail.authors) { current, _ in current }
        if let index = tickets.firstIndex(where: { $0.id == id }) {
            tickets[index] = detail.ticket
        } else if insertIfNew {
            tickets.append(detail.ticket)
        }
    }

    // MARK: - Edits

    public func setStatus(_ status: TicketStatus, for id: String) async throws {
        try await edit(id, TicketPatch(status: status)) { $0.status = status.rawValue }
    }

    public func setPriority(_ priority: TaskPriority, for id: String) async throws {
        try await edit(id, TicketPatch(priority: priority)) { $0.priority = priority.rawValue }
    }

    public func setCategory(_ category: TicketCategory, for id: String) async throws {
        try await edit(id, TicketPatch(category: category)) { $0.category = category.rawValue }
    }

    /// Any field change, optimistic with rollback (see TaskStore.edit).
    public func edit(_ id: String, _ patch: TicketPatch, apply: (inout API.Ticket) -> Void) async throws {
        if let ids = patch.assigneeIds { rememberNames(of: ids, from: details[id]) }
        try await optimistically(id, apply: apply) { try await self.client.updateTicket(id: id, patch) }
    }

    /// Pins or unpins for me, optimistic. In the "Beobachtet" segment the
    /// list follows at once.
    public func setPinned(_ isPinned: Bool, for id: String) async throws {
        let wasPinned = pinned.contains(id)
        let listed = ticket(id: id) ?? details[id]?.ticket
        apply(pinned: isPinned, id: id, ticket: listed)
        do {
            try await client.setTicketPinned(id: id, isPinned)
        } catch {
            apply(pinned: wasPinned, id: id, ticket: listed)
            throw error
        }
    }

    private func apply(pinned isPinned: Bool, id: String, ticket: API.Ticket?) {
        if isPinned { pinned.insert(id) } else { pinned.remove(id) }
        guard segment == .watched else { return }
        if isPinned {
            if let ticket, self.ticket(id: id) == nil { tickets.append(ticket) }
        } else {
            tickets.removeAll { $0.id == id }
        }
    }

    public func setChecklist(_ checklist: [API.ChecklistEntry], for id: String) async throws {
        try await optimistically(id, apply: { $0.checklist = checklist }) {
            try await self.client.setTicketChecklist(id: id, checklist)
        }
    }

    /// Opens a ticket and puts it into the list right away.
    public func create(_ ticket: NewTicket, files: [UploadFile] = []) async throws -> API.CreatedTask {
        let created = try await client.createTicket(ticket, files: files)
        try await refreshDetail(id: created.id, insertIfNew: true)
        return created
    }

    /// Posts a reply or internal note, then refetches only this ticket.
    public func reply(to id: String, body: String, internal: Bool, files: [UploadFile] = []) async throws {
        _ = try await client.postTicketMessage(id: id, body: body, internal: `internal`, files: files)
        try await refreshDetail(id: id)
    }

    /// Adds files to the ticket, one upload each, then refetches it once —
    /// also after a failed upload, so the ones that made it show up.
    public func attach(_ files: [UploadFile], to id: String) async throws {
        var failure: Error?
        for file in files {
            do { _ = try await client.uploadAttachment(file, to: .ticket, id: id) }
            catch { failure = error; break }
        }
        try? await refreshDetail(id: id)
        if let failure { throw failure }
    }

    public func deleteAttachment(_ attachmentID: String, from id: String) async throws {
        try await client.deleteAttachment(id: attachmentID)
        try await refreshDetail(id: id)
    }

    /// Converts the ticket into a task, then refetches the ticket (linked
    /// task, internal note). The caller adds the task to the task store.
    public func createTask(from id: String, _ draft: TaskFromTicket) async throws -> API.CreatedTask {
        let created = try await client.createTask(fromTicket: id, draft)
        try await refreshDetail(id: id)
        return created
    }

    // MARK: - Private

    private func rememberNames(of ids: [String], from detail: API.TicketDetail?) {
        for id in ids where users[id] == nil {
            if let user = detail?.displayUser(id) { users[id] = user }
        }
    }

    private func optimistically(
        _ id: String,
        apply: (inout API.Ticket) -> Void,
        send: () async throws -> Void
    ) async throws {
        guard let index = tickets.firstIndex(where: { $0.id == id }) else { return }
        let previous = tickets[index]
        apply(&tickets[index])
        do {
            try await send()
        } catch {
            if let index = tickets.firstIndex(where: { $0.id == id }) { tickets[index] = previous }
            throw error
        }
    }
}
