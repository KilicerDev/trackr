//
//  Web board on touch: columns side by side (horizontal scroll, snapping),
//  each with collapsible row groups whose headers stay pinned while the
//  column scrolls. A column is ~85% of the width on iPhone, so the next one
//  peeks in; on iPad several fit next to each other.
//

import SwiftUI
import TrackrKit

struct TaskBoard: View {
    @Environment(Workspace.self) private var workspace
    let tasks: [API.Task]
    let columns: TaskGrouping
    let rows: TaskGrouping
    let users: [String: API.DisplayUser]
    @Binding var folds: FoldState
    @Binding var selection: API.Task.ID?
    let actions: TaskActions

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(TaskQuery.buckets(tasks, by: columns, users: users, projectNames: workspace.projects.names)) { column in
                    TaskBoardColumn(
                        column: column,
                        rows: rows == columns ? .none : rows,
                        showStatus: columns != .status && rows != .status,
                        users: users,
                        folds: $folds,
                        selection: $selection,
                        actions: actions
                    )
                    .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.85, 340) }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal)
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground))
    }
}

private struct TaskBoardColumn: View {
    let column: TaskBucket
    let rows: TaskGrouping
    let showStatus: Bool
    let users: [String: API.DisplayUser]
    @Binding var folds: FoldState
    @Binding var selection: API.Task.ID?
    let actions: TaskActions

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8, pinnedViews: .sectionHeaders) {
                    ForEach(TaskQuery.buckets(column.tasks, by: rows, users: users)) { row in
                        let id = "\(column.id)/\(row.id)"
                        let folded = folds.isFolded(id, byDefault: row.isCollapsedByDefault)
                        Section {
                            if !folded { cards(row.tasks) }
                        } header: {
                            if rows != .none {
                                TaskBucketHeader(bucket: row, users: users, isFolded: folded) {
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
            .refreshable { await actions.reload() }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack(spacing: 8) {
            TaskBucketIcon(kind: column.kind, users: users)
            Text(column.title)
                .font(.headline)
                .lineLimit(1)
            Text("\(column.tasks.count)")
                .font(.mono())
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func cards(_ tasks: [API.Task]) -> some View {
        ForEach(tasks) { task in
            Button { selection = task.id } label: {
                TaskCard(task: task, users: users, showStatus: showStatus, isSelected: selection == task.id)
            }
            .buttonStyle(.plain)
            .contextMenu { TaskStatusMenu(task: task, actions: actions) }
        }
    }
}
