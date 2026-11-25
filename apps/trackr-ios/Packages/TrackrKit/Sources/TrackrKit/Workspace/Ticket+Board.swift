import Foundation

extension API.Ticket: BoardItem {
    public static let columnGroupings: [Grouping] = [.organization, .status, .priority, .category, .assignee, .none]
    public static let rowGroupings: [Grouping] = [.status, .priority, .category, .assignee, .none]

    public func groups(by grouping: Grouping) -> [GroupKind] {
        switch grouping {
        case .organization: [.organization(orgId)]
        case .status: [.ticketStatus(ticketStatus)]
        case .priority: [.priority(ticketPriority)]
        case .category: [.category(ticketCategory)]
        case .assignee: (assignees ?? []).isEmpty ? [.assignee(nil)] : (assignees ?? []).map { .assignee($0) }
        case .none: [.all]
        case .project: []
        }
    }

    public var searchFields: [String] { [subject, key, orgName ?? ""] }

    /// Priority high → low, then most recent activity first.
    public static func isMoreUrgent(_ a: API.Ticket, than b: API.Ticket) -> Bool {
        if a.ticketPriority.bars != b.ticketPriority.bars { return a.ticketPriority.bars > b.ticketPriority.bars }
        let x = a.lastMessageAt ?? a.updatedAt ?? ""
        let y = b.lastMessageAt ?? b.updatedAt ?? ""
        if x != y { return x > y } // ISO 8601 sorts lexically
        return a.key.localizedStandardCompare(b.key) == .orderedAscending
    }
}
