//
//  The workspace's tasks: the list for the current scope plus edits.
//  Template for every domain store (tickets, projects, …):
//    • one store per domain, owned by Workspace
//    • `load()` replaces the list; failures keep the last good data
//    • edits are optimistic and roll back if the server refuses
//

import Foundation
import Observation

@Observable @MainActor
public final class TaskStore {
    public private(set) var tasks: [API.Task] = []
    /// Display directory for assignee ids in `tasks`.
    public private(set) var users: [String: API.DisplayUser] = [:]
    public private(set) var state: LoadState = .idle
    public private(set) var scope: TaskScope = .mine

    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    public func task(id: String) -> API.Task? {
        tasks.first { $0.id == id }
    }

    // MARK: - Loading

    public func load(scope: TaskScope? = nil) async {
        if let scope { self.scope = scope }
        let previous = state
        state = .loading
        do {
            let list = try await client.tasks(scope: self.scope)
            tasks = list.tasks
            users = list.users
            state = .loaded
        } catch where error.isCancellation {
            state = previous
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Detail extras (permissions, full author directory). Not cached —
    /// the list already carries the task itself.
    public func detail(id: String) async throws -> API.TaskDetail {
        try await client.task(id: id)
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
        do {
            try await client.updateTask(id: id, patch)
            // A newly assigned person isn't in the list's user directory yet.
            if patch.assigneeIds != nil { await load() }
        } catch {
            // The list may have reloaded meanwhile — roll back by id.
            if let index = tasks.firstIndex(where: { $0.id == id }) { tasks[index] = previous }
            throw error
        }
    }

    /// Creates a task (plus its checklist, which the create endpoint doesn't
    /// take) and reloads so it's on the board.
    public func create(_ task: NewTask, checklist: [API.ChecklistEntry] = []) async throws -> API.CreatedTask {
        let created = try await client.createTask(task)
        if !checklist.isEmpty {
            try await client.updateTask(id: created.id, TaskPatch(checklist: checklist))
        }
        await load()
        return created
    }

    /// Posts a comment, then reloads so the task's thread includes it.
    public func comment(on id: String, body: String) async throws {
        try await client.commentOnTask(id: id, body: body)
        await load()
    }
}
