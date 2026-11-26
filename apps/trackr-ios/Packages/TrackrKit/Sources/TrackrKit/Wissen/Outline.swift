//
//  Trees from flat rows (id + parentId + sortOrder) — the shape both the
//  quick-note sidebar and the wiki come in.
//

import Foundation

public struct OutlineNode<Item: Identifiable & Hashable & Sendable>: Identifiable, Hashable, Sendable
where Item.ID == String {
    public let item: Item
    public let children: [OutlineNode<Item>]

    public var id: String { item.id }
    /// nil for leaves, so SwiftUI's `List(children:)` shows no disclosure arrow.
    public var childrenOrNil: [OutlineNode<Item>]? { children.isEmpty ? nil : children }

    /// This node and everything below it, depth first.
    public var flattened: [Item] { [item] + children.flatMap(\.flattened) }
}

public enum Outline {
    /// Rows whose parent is missing (deleted, not visible) surface at the top
    /// level rather than vanishing. Cycles are broken the same way.
    public static func build<Item>(
        _ items: [Item],
        parent: (Item) -> String?,
        order: (Item, Item) -> Bool
    ) -> [OutlineNode<Item>] where Item: Identifiable & Hashable & Sendable, Item.ID == String {
        let ids = Set(items.map(\.id))
        var byParent: [String?: [Item]] = [:]
        for item in items {
            let p = parent(item).flatMap { ids.contains($0) && $0 != item.id ? $0 : nil }
            byParent[p, default: []].append(item)
        }
        var visited = Set<String>()
        func nodes(under parentID: String?) -> [OutlineNode<Item>] {
            (byParent[parentID] ?? []).sorted(by: order).compactMap { item in
                guard visited.insert(item.id).inserted else { return nil }
                return OutlineNode(item: item, children: nodes(under: item.id))
            }
        }
        var roots = nodes(under: nil)
        // Anything unreached sits in a cycle — attach it at the top level.
        for item in items where !visited.contains(item.id) {
            visited.insert(item.id)
            roots.append(OutlineNode(item: item, children: []))
        }
        return roots
    }
}

extension API.NoteItem {
    static func sidebarOrder(_ a: Self, _ b: Self) -> Bool {
        a.sortOrder != b.sortOrder ? a.sortOrder < b.sortOrder : a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
}

extension API.WikiNode {
    static func sidebarOrder(_ a: Self, _ b: Self) -> Bool {
        a.sortOrder != b.sortOrder ? a.sortOrder < b.sortOrder : a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
}
