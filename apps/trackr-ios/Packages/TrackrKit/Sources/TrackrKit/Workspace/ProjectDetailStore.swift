//
//  Opened projects: the workspace read (project, members, tasks, time,
//  meeting notes), files and history, per project id. Tasks go into
//  TaskStore so cards, panel and timer all read the same copy. Edits are
//  optimistic and roll back if the server refuses.
//

import Foundation
import Observation

@Observable @MainActor
public final class ProjectDetailStore {
    public private(set) var workspaces: [String: API.ProjectWorkspace] = [:]
    public private(set) var files: [String: API.ProjectFiles] = [:]
    public private(set) var activity: [String: [API.ProjectActivityItem]] = [:]
    public private(set) var notes: [String: API.NoteDetail.Note] = [:]
    public private(set) var states: [String: LoadState] = [:]

    private let client: APIClient
    private let tasks: TaskStore
    private let projects: ProjectStore

    init(client: APIClient, tasks: TaskStore, projects: ProjectStore) {
        self.client = client
        self.tasks = tasks
        self.projects = projects
    }

    public func state(_ id: String) -> LoadState { states[id] ?? .idle }

    /// The project's tasks as TaskStore has them now (edits show at once).
    public func tasks(of id: String) -> [API.Task] {
        guard let key = workspaces[id]?.project.key else { return [] }
        return tasks.tasks.filter { $0.project == key }
    }

    // MARK: - Loading

    public func load(_ id: String) async {
        if workspaces[id] == nil { states[id] = .loading }
        do {
            let workspace = try await client.projectWorkspace(id: id)
            workspaces[id] = workspace
            tasks.absorb(workspace.tasks)
            states[id] = .loaded
        } catch where error.isCancellation {
            if workspaces[id] == nil { states[id] = .idle }
        } catch {
            states[id] = .failed(error.localizedDescription)
        }
    }

    public func loadFiles(_ id: String) async throws {
        files[id] = try await client.projectFiles(id: id)
    }

    public func loadActivity(_ id: String) async throws {
        activity[id] = try await client.projectActivity(id: id).items
    }

    public func loadNote(_ noteID: String) async throws {
        notes[noteID] = try await client.note(id: noteID).note
    }

    // MARK: - Edits

    public func update(_ id: String, _ patch: ProjectPatch) async throws {
        guard let previous = workspaces[id] else { return }
        var next = previous
        if let name = patch.name { next.project.name = name }
        if let description = patch.description { next.project.description = description.isEmpty ? nil : description }
        if let status = patch.status { next.project.status = status }
        if let color = patch.color { next.project.color = color }
        workspaces[id] = next
        do {
            try await client.updateProject(id: id, patch)
            await projects.load()
        } catch {
            workspaces[id] = previous
            throw error
        }
    }

    public func archive(_ id: String) async throws {
        try await client.archiveProject(id: id)
        await load(id)
        await projects.load()
    }

    public func addMember(_ id: String, userID: String, role: String = "project.member") async throws {
        try await client.addProjectMember(projectID: id, userID: userID, role: role)
        await load(id)
    }

    public func setRole(_ id: String, userID: String, role: String) async throws {
        guard let previous = workspaces[id],
              let index = previous.members.firstIndex(where: { $0.id == userID }) else { return }
        workspaces[id]?.members[index].role = role
        do {
            try await client.setProjectMemberRole(projectID: id, userID: userID, role: role)
        } catch {
            workspaces[id] = previous
            throw error
        }
    }

    public func removeMember(_ id: String, userID: String) async throws {
        guard let previous = workspaces[id] else { return }
        workspaces[id]?.members.removeAll { $0.id == userID }
        do {
            try await client.removeProjectMember(projectID: id, userID: userID)
        } catch {
            workspaces[id] = previous
            throw error
        }
    }
}
