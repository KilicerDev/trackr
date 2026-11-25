//
//  The workspace's tasks: the list for the current scope, details, edits.
//  Template for every domain store (tickets, projects, …):
//    • one store per domain, owned by Workspace
//    • `load()` replaces the list (one request at a time); failures keep
//      the last good data; an explicit reload also expires the details
//    • details are kept for a minute, reopening one costs no request
//    • after a write, only the touched item is refetched — never the list
//    • edits are optimistic and roll back if the server refuses
//

import Foundation
import Observation

@Observable @MainActor
public final class TaskStore {
    public private(set) var tasks: [API.Task] = []
    /// Display directory for user ids in `tasks`.
    public private(set) var users: [String: API.DisplayUser] = [:]
    /// Detail extras (permissions, authors, assignable people) by task id.
    public private(set) var details: [String: API.TaskDetail] = [:]
    public private(set) var state: LoadState = .idle
    public private(set) var scope: TaskScope = .mine

    private let client: APIClient
    @ObservationIgnored private let listFlight = SingleFlight()
    @ObservationIgnored private var detailTimes = FetchTimes(maxAge: 60)

    init(client: APIClient) {
        self.client = client
    }

    public func task(id: String) -> API.Task? {
        tasks.first { $0.id == id }
    }

    // MARK: - Loading

    /// The list. A call while one is in flight joins it.
    public func load(scope: TaskScope? = nil) async {
        if let scope { self.scope = scope }
        await listFlight.run { [self] in
            let previous = state
            state = .loading
            do {
                let list = try await client.tasks(scope: self.scope)
                tasks = list.tasks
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

    /// Fetches one task (detail endpoint) and puts it into the list —
    /// replacing the old copy, or adding it if it's new.
    public func refreshDetail(id: String) async throws {
        let detail = try await client.task(id: id)
        details[id] = detail
        detailTimes.mark(id)
        users.merge(detail.authors) { current, _ in current }
        if let index = tasks.firstIndex(where: { $0.id == id }) {
            tasks[index] = detail.task
        } else {
            tasks.append(detail.task)
        }
    }

    // MARK: - Edits

    public func setStatus(_ status: TaskStatus, for id: String) async throws {
        try await edit(id, TaskPatch(status: status)) { $0.status = status.rawValue }
    }

    public func setPriority(_ priority: TaskPriority, for id: String) async throws {
        try await edit(id, TaskPatch(priority: priority)) { $0.priority = priority.rawValue }
    }

    /// Any change: `apply` updates the local copy right away (optimistic),
    /// the patch goes to the server, a refusal rolls the copy back.
    public func edit(_ id: String, _ patch: TaskPatch, apply: (inout API.Task) -> Void) async throws {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        let previous = tasks[index]
        apply(&tasks[index])
        if let checklist = tasks[index].checklist, patch.checklist != nil {
            tasks[index].checklistTotal = checklist.count
            tasks[index].checklistDone = checklist.count { $0.done }
        }
        if let ids = patch.assigneeIds { rememberNames(of: ids, from: details[id]) }
        do {
            try await client.updateTask(id: id, patch)
        } catch {
            // The list may have reloaded meanwhile — roll back by id.
            if let index = tasks.firstIndex(where: { $0.id == id }) { tasks[index] = previous }
            throw error
        }
    }

    /// Creates a task (its checklist goes as a PATCH right after — the
    /// create endpoint has none) and fetches just that task onto the board.
    public func create(_ task: NewTask, checklist: [API.ChecklistEntry] = []) async throws -> API.CreatedTask {
        let created = try await client.createTask(task)
        if !checklist.isEmpty {
            try await client.updateTask(id: created.id, TaskPatch(checklist: checklist))
        }
        try await refreshDetail(id: created.id)
        return created
    }

    /// Posts a comment and refetches only that task (its thread).
    public func comment(on id: String, body: String) async throws {
        try await client.commentOnTask(id: id, body: body)
        try await refreshDetail(id: id)
    }

    // MARK: - Private

    /// Board cards need names for newly assigned people; the detail's
    /// assignable people already have them — no request needed.
    private func rememberNames(of ids: [String], from detail: API.TaskDetail?) {
        for id in ids where users[id] == nil {
            if let user = detail?.displayUser(id) { users[id] = user }
        }
    }
}
