import SwiftUI
import TrackrKit

/// The "rows" layout: grouped sections with the same collapsible headers
/// as the board, full width; tapping opens the inspector.
struct TaskList: View {
    @Environment(Workspace.self) private var workspace
    let tasks: [API.Task]
    let grouping: TaskGrouping
    let users: [String: API.DisplayUser]
    @Binding var folds: FoldState
    @Binding var selection: API.Task.ID?
    let actions: TaskActions

    var body: some View {
        List {
            ForEach(TaskQuery.buckets(tasks, by: grouping, users: users, projectNames: workspace.projects.names)) { bucket in
                let id = "list/\(bucket.id)"
                let folded = folds.isFolded(id, byDefault: bucket.isCollapsedByDefault)
                Section {
                    if !folded {
                        ForEach(bucket.tasks) { task in row(task) }
                    }
                } header: {
                    if grouping != .none {
                        TaskBucketHeader(bucket: bucket, users: users, isFolded: folded) {
                            withAnimation(.snappy(duration: 0.2)) { folds.toggle(id) }
                        }
                        .textCase(nil)
                    }
                }
            }
        }
        .refreshable { await actions.reload() }
    }

    private func row(_ task: API.Task) -> some View {
        Button { selection = task.id } label: {
            TaskRow(task: task, users: users)
        }
        .tint(.primary)
        .listRowBackground(selection == task.id ? Color.accentColor.opacity(0.12) : nil)
        .swipeActions(edge: .leading) {
            let isDone = task.taskStatus == .done
            Button(isDone ? "Reopen" : "Done", systemImage: isDone ? "arrow.uturn.backward" : "checkmark") {
                actions.setStatus(isDone ? .todo : .done, task.id)
            }
            .tint(isDone ? .gray : TaskStatus.done.color)
        }
        .contextMenu { TaskStatusMenu(task: task, actions: actions) }
    }
}
