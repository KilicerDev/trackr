import SwiftUI
import TrackrKit

/// The "rows" layout for any BoardItem: grouped sections with the same
/// collapsible headers as the board, full width; tapping selects.
struct GroupedList<Item: BoardItem, Row: View, Swipe: View, Menu: View>: View {
    let items: [Item]
    let grouping: Grouping
    let titles: GroupTitles
    @Binding var folds: FoldState
    @Binding var selection: Item.ID?
    let reload: () async -> Void
    @ViewBuilder let row: (Item) -> Row
    /// Leading swipe actions (e.g. mark done).
    @ViewBuilder let swipe: (Item) -> Swipe
    @ViewBuilder let menu: (Item) -> Menu

    var body: some View {
        List {
            ForEach(Bucket.make(items, by: grouping, titles: titles)) { bucket in
                let id = "list/\(bucket.id)"
                let folded = folds.isFolded(id, byDefault: bucket.kind.isCollapsedByDefault)
                Section {
                    if !folded {
                        ForEach(bucket.items) { item in rowView(item) }
                    }
                } header: {
                    if grouping != .none {
                        BucketHeader(kind: bucket.kind, title: bucket.title, count: bucket.items.count,
                                     users: titles.users, isFolded: folded) {
                            withAnimation(.snappy(duration: 0.2)) { folds.toggle(id) }
                        }
                        .textCase(nil)
                    }
                }
            }
        }
        .refreshable { await reload() }
    }

    private func rowView(_ item: Item) -> some View {
        Button { selection = item.id } label: {
            row(item)
        }
        .tint(.primary)
        .listRowBackground(selection == item.id ? Color.accentColor.opacity(0.12) : nil)
        .swipeActions(edge: .leading) { swipe(item) }
        .contextMenu { menu(item) }
    }
}
