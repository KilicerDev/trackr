extension API.Task: BoardItem {
    /// Columns/rows a task board offers.
    public static let columnGroupings: [Grouping] = [.project, .status, .priority, .assignee, .none]
    public static let rowGroupings: [Grouping] = [.status, .priority, .assignee, .none]

    public func groups(by grouping: Grouping) -> [GroupKind] {
        switch grouping {
        case .project: [.project(project)]
        case .status: [.taskStatus(taskStatus)]
        case .priority: [.priority(taskPriority)]
        case .assignee: (assignees ?? []).isEmpty ? [.assignee(nil)] : (assignees ?? []).map { .assignee($0) }
        case .none: [.all]
        case .organization, .category: []
        }
    }

    public var searchFields: [String] { [title, key] }

    /// Priority high → low, then earliest due (none last), then key.
    public static func isMoreUrgent(_ a: API.Task, than b: API.Task) -> Bool {
        if a.taskPriority.bars != b.taskPriority.bars { return a.taskPriority.bars > b.taskPriority.bars }
        switch (a.due, b.due) {
        case let (x?, y?) where x != y: return x < y // ISO days sort lexically
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.key.localizedStandardCompare(b.key) == .orderedAscending
        }
    }
}
