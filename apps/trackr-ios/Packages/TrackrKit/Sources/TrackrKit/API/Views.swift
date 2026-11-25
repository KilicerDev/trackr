import Foundation

// MARK: - Shapes

extension API {
    /// A saved task view from the web /tasks page ("Views" menu): a named
    /// filter + layout preset. Stored per user in `view_state.tasks`.
    public struct SavedTaskView: Decodable, Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let config: TaskViewConfig
    }

    /// Mirrors the web `TasksViewConfig`. Every field is optional: configs
    /// come from storage and must degrade gracefully, never fail the list.
    public struct TaskViewConfig: Decodable, Sendable, Hashable {
        /// "list" or "board".
        public let view: String?
        public let listGroup: String?
        public let boardGroup: String?
        /// Board rows.
        public let sub: String?
        /// field → accepted values (status, priority, assignee, project, tags).
        public let filters: [String: [String]]?
        /// Forward horizon: "7d", "14d", "30d", "90d", "all".
        public let time: String?
    }
}

/// GET /api/v1/me/views → `{ viewState: { tasks: { savedViews: [...] }, … } }`.
/// Only what the app uses is decoded; a malformed entry is skipped.
struct ViewStateResponse: Decodable {
    let taskViews: [API.SavedTaskView]

    private enum Keys: String, CodingKey { case viewState }
    private enum StateKeys: String, CodingKey { case tasks }
    private enum PageKeys: String, CodingKey { case savedViews }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: Keys.self)
        let state = try? root.nestedContainer(keyedBy: StateKeys.self, forKey: .viewState)
        let page = try? state?.nestedContainer(keyedBy: PageKeys.self, forKey: .tasks)
        let entries = (try? page?.decode([Lossy<API.SavedTaskView>].self, forKey: .savedViews)) ?? []
        taskViews = entries.compactMap(\.value)
    }
}

/// Decodes to nil instead of failing the surrounding array.
private struct Lossy<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

// MARK: - Applying a view

extension API.TaskViewConfig {
    /// Web parity (task-filters.ts + the Time window): every non-empty filter
    /// field must match; the soonest of due / planned must fall within the
    /// forward horizon (past and undated tasks always pass).
    public func matches(_ task: API.Task, now: Date = .now, calendar: Calendar = .current) -> Bool {
        for (field, values) in filters ?? [:] where !values.isEmpty {
            switch field {
            case "status": if !values.contains(task.status) { return false }
            case "priority": if !values.contains(task.priority) { return false }
            case "project": if !values.contains(task.project) { return false }
            case "tags": if !(task.tags ?? []).contains(where: values.contains) { return false }
            case "assignee":
                let assignees = (task.assignees ?? []).isEmpty ? ["__unassigned__"] : task.assignees ?? []
                if !assignees.contains(where: values.contains) { return false }
            default: continue // unknown field: ignore rather than hide everything
            }
        }
        return isWithinWindow(task, now: now, calendar: calendar)
    }

    private func isWithinWindow(_ task: API.Task, now: Date, calendar: Calendar) -> Bool {
        let horizonDays: Int? = switch time ?? "30d" {
        case "7d": 7
        case "14d": 14
        case "90d": 90
        case "all": nil
        default: 30
        }
        guard let horizonDays else { return true }
        let dates = [task.due, task.plannedFor].compactMap { Day.date(from: $0, calendar: calendar) }
        guard let soonest = dates.min() else { return true }
        return Day.days(until: soonest, now: now, calendar: calendar) <= horizonDays
    }

    public var layoutIsBoard: Bool { view == "board" }
    /// Web group ids map 1:1 onto `Grouping`; unknown ids fall back.
    public var columns: Grouping { boardGroup.flatMap(Grouping.init(rawValue:)) ?? .project }
    public var rows: Grouping { sub.flatMap(Grouping.init(rawValue:)) ?? .status }
    public var listGrouping: Grouping { listGroup.flatMap(Grouping.init(rawValue:)) ?? .status }
}

// MARK: - Endpoint

extension APIClient {
    public func savedTaskViews() async throws -> [API.SavedTaskView] {
        let response: ViewStateResponse = try await get("/api/v1/me/views")
        return response.taskViews
    }
}
