/// Mirror of TICKET_STATUSES / TICKET_CATEGORIES in web taxonomy.ts.
public enum TicketStatus: String, CaseIterable, Identifiable, Sendable {
    case open
    case inProgress = "in_progress"
    case waitingOnCustomer = "waiting_on_customer"
    case waitingOnAgent = "waiting_on_agent"
    case paused, resolved, closed

    public var id: Self { self }

    public var label: String {
        switch self {
        case .open: "Open"
        case .inProgress: "In Progress"
        case .waitingOnCustomer: "Waiting on Customer"
        case .waitingOnAgent: "Waiting on Agent"
        case .paused: "Paused"
        case .resolved: "Resolved"
        case .closed: "Closed"
        }
    }

    public var colorHex: UInt32 {
        switch self {
        case .open: 0x7A9CF0
        case .inProgress: 0xF0A85C
        case .waitingOnCustomer: 0xB591E3
        case .waitingOnAgent: 0xEF7A6D
        case .paused: 0xE9C46A
        case .resolved: 0x7FC8A9
        case .closed: 0x7C7C84
        }
    }

    public var isClosed: Bool { self == .resolved || self == .closed }
}

public enum TicketCategory: String, CaseIterable, Identifiable, Sendable {
    case general, billing
    case technicalIssue = "technical_issue"
    case featureRequest = "feature_request"

    public var id: Self { self }

    public var label: String {
        switch self {
        case .general: "General"
        case .billing: "Billing"
        case .technicalIssue: "Technical Issue"
        case .featureRequest: "Feature Request"
        }
    }

    public var colorHex: UInt32 {
        switch self {
        case .general: 0x9AA4B2
        case .billing: 0xE9C46A
        case .technicalIssue: 0xEF7A6D
        case .featureRequest: 0x7FC8A9
        }
    }
}

extension TaskPriority {
    /// Tickets use the task priorities minus `none` (web TICKET_PRIORITIES).
    public static let ticketCases: [TaskPriority] = [.low, .medium, .high, .urgent]
}
