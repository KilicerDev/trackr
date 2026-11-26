//
//  Grouping for boards and grouped lists, shared by every domain (tasks,
//  tickets, …). A domain type conforms to `BoardItem` — which groups it
//  belongs to, how to search it, how to order it — and gets buckets in
//  display order from `Bucket.make`. Mirrors the web BoardView options.
//

import Foundation

/// What items are grouped by: board columns, board rows, list sections.
/// Each domain offers the subset that makes sense for it.
public enum Grouping: String, CaseIterable, Identifiable, Sendable {
    case project, organization, status, priority, category, assignee, none

    public var id: Self { self }

    public var label: String {
        switch self {
        case .project: "Project"
        case .organization: "Organization"
        case .status: "Status"
        case .priority: "Priority"
        case .category: "Category"
        case .assignee: "Assignee"
        case .none: "None"
        }
    }
}

/// The concrete group an item falls into.
public enum GroupKind: Hashable, Sendable {
    case project(String)
    /// Organization id.
    case organization(String)
    case taskStatus(TaskStatus)
    case ticketStatus(TicketStatus)
    case priority(TaskPriority)
    case category(TicketCategory)
    /// nil = unassigned.
    case assignee(String?)
    case all

    public var id: String {
        switch self {
        case .project(let key): "project:\(key)"
        case .organization(let id): "org:\(id)"
        case .taskStatus(let status): "status:\(status.rawValue)"
        case .ticketStatus(let status): "status:\(status.rawValue)"
        case .priority(let priority): "priority:\(priority.rawValue)"
        case .category(let category): "category:\(category.rawValue)"
        case .assignee(let id): "assignee:\(id ?? "-")"
        case .all: "all"
        }
    }

    /// Finished work starts folded, like on the web.
    public var isCollapsedByDefault: Bool {
        switch self {
        case .taskStatus(let status): status.isClosed
        case .ticketStatus(let status): status.isClosed
        default: false
        }
    }

    /// Fixed workflow position; nil = ordered by title.
    fileprivate var rank: Int? {
        switch self {
        case .taskStatus(let status): TaskStatus.workflowOrder.firstIndex(of: status)
        case .ticketStatus(let status): TicketStatus.allCases.firstIndex(of: status)
        case .priority(let priority): 4 - priority.bars
        case .category(let category): TicketCategory.allCases.firstIndex(of: category)
        case .assignee(nil): Int.max // "Unassigned" last
        default: nil
        }
    }
}

/// A domain type that can be shown on a board or in a grouped list.
public protocol BoardItem: Identifiable, Sendable where ID == String {
    /// The groups this item belongs to (several for multiple assignees).
    func groups(by grouping: Grouping) -> [GroupKind]
    /// Strings the search field matches against.
    var searchFields: [String] { get }
    /// Order inside a group: most urgent first.
    static func isMoreUrgent(_ a: Self, than b: Self) -> Bool
}

extension BoardItem {
    public func matches(search: String) -> Bool {
        let needle = search.trimmingCharacters(in: .whitespaces)
        return needle.isEmpty || searchFields.contains { $0.localizedCaseInsensitiveContains(needle) }
    }
}

/// Display names for group kinds that are ids or keys.
public struct GroupTitles: Sendable {
    public var users: [String: API.DisplayUser]
    public var projectNames: [String: String]
    public var organizationNames: [String: String]

    public init(
        users: [String: API.DisplayUser] = [:],
        projectNames: [String: String] = [:],
        organizationNames: [String: String] = [:]
    ) {
        self.users = users
        self.projectNames = projectNames
        self.organizationNames = organizationNames
    }

    public func title(for kind: GroupKind) -> String {
        switch kind {
        case .project(let key): projectNames[key] ?? key
        case .organization(let id): organizationNames[id] ?? id
        case .taskStatus(let status): status.label
        case .ticketStatus(let status): status.label
        case .priority(let priority): priority.label
        case .category(let category): category.label
        case .assignee(let id?): users[id]?.name ?? "Unknown"
        case .assignee(nil): "Unassigned"
        case .all: "All"
        }
    }
}

/// One group of items: a board column, a row inside it, or a list section.
public struct Bucket<Item: BoardItem>: Identifiable, Sendable {
    public let kind: GroupKind
    public let title: String
    public let items: [Item]

    /// Stable within its parent; combine with the parent's id when nesting.
    public var id: String { kind.id }

    /// Non-empty buckets in display order (workflow order for statuses,
    /// urgent first for priority, by name otherwise, unassigned last),
    /// items sorted by urgency.
    /// `order` sorts the items inside each bucket (default: most urgent first).
    public static func make(
        _ items: [Item], by grouping: Grouping, titles: GroupTitles = GroupTitles(),
        order: ((Item, Item) -> Bool)? = nil
    ) -> [Bucket] {
        let order = order ?? Item.isMoreUrgent
        var byKind: [GroupKind: [Item]] = [:]
        for item in items {
            let kinds = grouping == .none ? [.all] : item.groups(by: grouping)
            for kind in kinds { byKind[kind, default: []].append(item) }
        }
        return byKind
            .map { kind, items in
                Bucket(kind: kind, title: titles.title(for: kind), items: items.sorted(by: order))
            }
            .sorted { a, b in
                switch (a.kind.rank, b.kind.rank) {
                case let (x?, y?) where x != y: x < y
                case (_?, nil): false
                case (nil, _?): true
                default: a.title.localizedStandardCompare(b.title) == .orderedAscending
                }
            }
    }
}
