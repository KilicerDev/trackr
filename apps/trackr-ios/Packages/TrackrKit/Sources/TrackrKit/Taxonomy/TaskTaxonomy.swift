//
//  Mirror of web/src/lib/config/taxonomy.ts — raw values, labels and colors
//  must stay in sync with the web app. Colors are sRGB hex so the kit stays
//  UI-free; the app turns them into SwiftUI colors in one place.
//

public enum TaskStatus: String, CaseIterable, Identifiable, Sendable {
    case backlog, todo
    case inProgress = "in_progress"
    case paused
    case inReview = "in_review"
    case done, cancelled

    public var id: Self { self }

    public var label: String {
        switch self {
        case .backlog: "Backlog"
        case .todo: "Todo"
        case .inProgress: "In Progress"
        case .paused: "Paused"
        case .inReview: "In Review"
        case .done: "Done"
        case .cancelled: "Cancelled"
        }
    }

    public var colorHex: UInt32 {
        switch self {
        case .backlog: 0x7C7C84
        case .todo: 0x9AA4B2
        case .inProgress: 0xF0A85C
        case .paused: 0xE9C46A
        case .inReview: 0xB591E3
        case .done: 0x7FC8A9
        case .cancelled: 0xB87D80
        }
    }

    /// Done and cancelled both end a task: never overdue, never open work.
    public var isClosed: Bool { self == .done || self == .cancelled }

    /// Board/list order: what's moving first, then what's next, closed last.
    public static let workflowOrder: [TaskStatus] = [.inProgress, .inReview, .todo, .paused, .backlog, .done, .cancelled]
}

public enum TaskPriority: String, CaseIterable, Identifiable, Sendable {
    case none, low, medium, high, urgent

    public var id: Self { self }

    public var label: String {
        switch self {
        case .none: "None"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .urgent: "Urgent"
        }
    }

    /// Lit bars in the priority indicator (0–4) — also the sort rank.
    public var bars: Int {
        switch self {
        case .none: 0
        case .low: 1
        case .medium: 2
        case .high: 3
        case .urgent: 4
        }
    }

    public var colorHex: UInt32 {
        switch self {
        case .none: 0x5B5B62
        case .low: 0x7A9CF0
        case .medium: 0xF0A85C
        case .high: 0xEF7A6D
        case .urgent: 0xEF4F5E
        }
    }
}

public enum TaskType: String, CaseIterable, Identifiable, Sendable {
    case task, bug, improvement, feature, chore

    public var id: Self { self }

    public var label: String {
        switch self {
        case .task: "Task"
        case .bug: "Bug"
        case .improvement: "Improvement"
        case .feature: "Feature"
        case .chore: "Chore"
        }
    }

    public var colorHex: UInt32 {
        switch self {
        case .task: 0x7A9CF0
        case .bug, .improvement: 0xEF7A6D
        case .feature: 0x7FC8A9
        case .chore: 0xC08BD6
        }
    }

    public var systemImage: String {
        switch self {
        case .task: "square"
        case .bug: "ladybug"
        case .improvement: "triangle"
        case .feature: "sparkle"
        case .chore: "gearshape"
        }
    }
}
