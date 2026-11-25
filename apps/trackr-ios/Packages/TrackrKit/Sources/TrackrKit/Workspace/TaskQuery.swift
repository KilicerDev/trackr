import Foundation

/// What tasks are grouped by — board columns, board rows, list sections.
/// Same options as the web board (web/src/lib/components/tasks/BoardView).
public enum TaskGrouping: String, CaseIterable, Identifiable, Sendable {
    case project, status, priority, assignee, none

    public var id: Self { self }

    public var label: String {
        switch self {
        case .project: "Project"
        case .status: "Status"
        case .priority: "Priority"
        case .assignee: "Assignee"
        case .none: "None"
        }
    }
}

/// One group of tasks: a board column, a row inside it, or a list section.
public struct TaskBucket: Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        case project(String)
        case status(TaskStatus)
        case priority(TaskPriority)
        /// nil = unassigned.
        case assignee(String?)
        case all
    }

    public let kind: Kind
    public let title: String
    public let tasks: [API.Task]

    /// Stable within its parent; combine with the parent's id when nesting.
    public var id: String {
        switch kind {
        case .project(let key): "project:\(key)"
        case .status(let status): "status:\(status.rawValue)"
        case .priority(let priority): "priority:\(priority.rawValue)"
        case .assignee(let id): "assignee:\(id ?? "-")"
        case .all: "all"
        }
    }

    /// Finished work (Done, Cancelled) starts folded, like on the web.
    public var isCollapsedByDefault: Bool {
        if case .status(let status) = kind { status.isClosed } else { false }
    }
}

/// Search filter + grouping for task boards and lists.
public struct TaskQuery: Equatable, Sendable {
    public var search = ""

    public init(search: String = "") {
        self.search = search
    }

    public func filter(_ tasks: [API.Task]) -> [API.Task] {
        let needle = search.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return tasks }
        return tasks.filter {
            $0.title.localizedCaseInsensitiveContains(needle) || $0.key.localizedCaseInsensitiveContains(needle)
        }
    }

    /// Buckets in display order, empty ones dropped, tasks sorted by urgency.
    /// A task with several assignees appears under each of them.
    public static func buckets(
        _ tasks: [API.Task],
        by grouping: TaskGrouping,
        users: [String: API.DisplayUser] = [:],
        projectNames: [String: String] = [:]
    ) -> [TaskBucket] {
        let buckets: [TaskBucket] = switch grouping {
        case .project:
            Set(tasks.map(\.project))
                .map { key in
                    TaskBucket(kind: .project(key), title: projectNames[key] ?? key, tasks: tasks.filter { $0.project == key })
                }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .status:
            statusOrder.map { status in
                TaskBucket(kind: .status(status), title: status.label, tasks: tasks.filter { $0.taskStatus == status })
            }
        case .priority:
            TaskPriority.allCases.reversed().map { priority in
                TaskBucket(kind: .priority(priority), title: priority.label, tasks: tasks.filter { $0.taskPriority == priority })
            }
        case .assignee:
            assigneeBuckets(tasks, users: users)
        case .none:
            [TaskBucket(kind: .all, title: "All Tasks", tasks: tasks)]
        }
        return buckets
            .filter { !$0.tasks.isEmpty }
            .map { TaskBucket(kind: $0.kind, title: $0.title, tasks: $0.tasks.sorted(by: urgency)) }
    }

    /// Workflow order: what's moving first, then what's next, closed last.
    static let statusOrder: [TaskStatus] = [.inProgress, .inReview, .todo, .paused, .backlog, .done, .cancelled]

    private static func assigneeBuckets(_ tasks: [API.Task], users: [String: API.DisplayUser]) -> [TaskBucket] {
        let ids = Set(tasks.flatMap { $0.assignees ?? [] })
        let named = ids
            .map { id in
                TaskBucket(
                    kind: .assignee(id),
                    title: users[id]?.name ?? "Unknown",
                    tasks: tasks.filter { $0.assignees?.contains(id) == true }
                )
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let unassigned = TaskBucket(
            kind: .assignee(nil),
            title: "Unassigned",
            tasks: tasks.filter { $0.assignees?.isEmpty ?? true }
        )
        return named + [unassigned]
    }

    /// Priority high → low, then earliest due (none last), then key.
    static func urgency(_ a: API.Task, _ b: API.Task) -> Bool {
        if a.taskPriority.bars != b.taskPriority.bars { return a.taskPriority.bars > b.taskPriority.bars }
        switch (a.due, b.due) {
        case let (x?, y?) where x != y: return x < y // ISO days sort lexically
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.key.localizedStandardCompare(b.key) == .orderedAscending
        }
    }
}
