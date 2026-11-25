//
//  Web board on touch, for any BoardItem (tasks, tickets, …): columns side
//  by side (horizontal scroll, snapping), each with collapsible row groups
//  whose headers stay pinned while the column scrolls. A column is ~85% of
//  the width on iPhone, so the next one peeks in; on iPad several fit.
//  The domain only supplies the card and its long-press menu.
//

import SwiftUI
import TrackrKit

struct BoardView<Item: BoardItem, Card: View, Menu: View>: View {
    let items: [Item]
    let columns: Grouping
    let rows: Grouping
    let titles: GroupTitles
    @Binding var folds: FoldState
    @Binding var selection: Item.ID?
    let reload: () async -> Void
    /// (item, showStatus, isSelected) — status is hidden when a column or
    /// row already says it.
    @ViewBuilder let card: (Item, Bool, Bool) -> Card
    @ViewBuilder let menu: (Item) -> Menu

    var body: some View {
        let rows = rows == columns ? .none : rows
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(Bucket.make(items, by: columns, titles: titles)) { column in
                    columnView(column, rows: rows)
                        .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.85, 340) }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        // Under the transparent navigation/tab bars too, so the header area
        // matches the board instead of showing white.
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private func columnView(_ column: Bucket<Item>, rows: Grouping) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                BucketIcon(kind: column.kind, users: titles.users)
                Text(column.title)
                    .font(.headline)
                    .lineLimit(1)
                Text("\(column.items.count)")
                    .font(.mono())
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) { Divider() }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8, pinnedViews: .sectionHeaders) {
                    ForEach(Bucket.make(column.items, by: rows, titles: titles)) { row in
                        let id = "\(column.id)/\(row.id)"
                        let folded = folds.isFolded(id, byDefault: row.kind.isCollapsedByDefault)
                        Section {
                            if !folded { cards(row.items, showStatus: columns != .status && rows != .status) }
                        } header: {
                            if rows != .none {
                                BucketHeader(kind: row.kind, title: row.title, count: row.items.count,
                                             users: titles.users, isFolded: folded) {
                                    withAnimation(.snappy(duration: 0.2)) { folds.toggle(id) }
                                }
                                .padding(.top, 10)
                                .padding(.bottom, 4)
                                .background(Color(.systemGroupedBackground))
                            }
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .refreshable { await reload() }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func cards(_ items: [Item], showStatus: Bool) -> some View {
        ForEach(items) { item in
            Button { selection = item.id } label: {
                card(item, showStatus, selection == item.id)
            }
            .buttonStyle(.plain)
            .contextMenu { menu(item) }
        }
    }
}
