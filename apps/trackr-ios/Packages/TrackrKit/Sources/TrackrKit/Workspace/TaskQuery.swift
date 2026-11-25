import Foundation

/// Filter + grouping for the task list: status sections in workflow order,
/// most urgent first inside each.
public struct TaskQuery: Equatable, Sendable {
    public var search = ""
    public var showClosed = false

    public init(search: String = "", showClosed: Bool = false) {
        self.search = search
        self.showClosed = showClosed
    }

    public struct Group: Identifiable, Sendable {
        public let status: TaskStatus
        public let tasks: [API.Task]
        public var id: TaskStatus { status }
    }

    /// Section order: what's moving first, then what's next, closed last.
    static let order: [TaskStatus] = [.inProgress, .inReview, .todo, .paused, .backlog, .done, .cancelled]

    public func groups(_ tasks: [API.Task]) -> [Group] {
        let needle = search.trimmingCharacters(in: .whitespaces)
        let matching = tasks.filter { task in
            (showClosed || !task.taskStatus.isClosed)
                && (needle.isEmpty
                    || task.title.localizedCaseInsensitiveContains(needle)
                    || task.key.localizedCaseInsensitiveContains(needle))
        }
        let byStatus = Dictionary(grouping: matching, by: \.taskStatus)
        return Self.order.compactMap { status in
            guard let tasks = byStatus[status], !tasks.isEmpty else { return nil }
            return Group(status: status, tasks: tasks.sorted(by: Self.urgency))
        }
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
