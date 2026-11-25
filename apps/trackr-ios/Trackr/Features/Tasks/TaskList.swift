import SwiftUI
import TrackrKit

struct TaskList: View {
    @Environment(Workspace.self) private var workspace
    @Binding var selection: API.Task.ID?

    @State private var query = TaskQuery()
    @State private var editError: String?

    private var store: TaskStore { workspace.tasks }

    var body: some View {
        let groups = query.groups(store.tasks)

        List(selection: $selection) {
            ForEach(groups) { group in
                Section {
                    ForEach(group.tasks) { task in
                        TaskRow(task: task, users: store.users)
                            .swipeActions(edge: .leading) { doneAction(for: task) }
                    }
                } header: {
                    HStack(spacing: 6) {
                        StatusDot(color: group.status.color)
                        Text(group.status.label)
                        Spacer()
                        Text("\(group.tasks.count)").font(.mono())
                    }
                }
            }
        }
        .navigationTitle("Tasks")
        .searchable(text: $query.search, prompt: "Search tasks")
        .refreshable { await store.load() }
        .toolbar { filterMenu }
        .overlay { emptyState(isEmpty: groups.isEmpty) }
        .task { if store.state == .idle { await store.load() } }
        .errorAlert("Couldn't Update Task", message: $editError)
    }

    // MARK: - Pieces

    private var filterMenu: some ToolbarContent {
        ToolbarItem {
            Menu {
                Picker("Tasks", selection: scopeBinding) {
                    Text("Mine").tag(TaskScope.mine)
                    Text("All").tag(TaskScope.all)
                }
                Toggle("Show Closed", isOn: $query.showClosed)
            } label: {
                Label("Filter", systemImage: "line.3.horizontal.decrease")
            }
        }
    }

    private var scopeBinding: Binding<TaskScope> {
        Binding(get: { store.scope }, set: { scope in Task { await store.load(scope: scope) } })
    }

    private func doneAction(for task: API.Task) -> some View {
        let isDone = task.taskStatus == .done
        return Button(isDone ? "Reopen" : "Done", systemImage: isDone ? "arrow.uturn.backward" : "checkmark") {
            Task {
                do { try await store.setStatus(isDone ? .todo : .done, for: task.id) }
                catch { editError = error.localizedDescription }
            }
        }
        .tint(isDone ? .gray : TaskStatus.done.color)
    }

    @ViewBuilder
    private func emptyState(isEmpty: Bool) -> some View {
        if isEmpty {
            switch store.state {
            case .idle, .loading:
                ProgressView()
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't Load Tasks", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await store.load() } }
                }
            case .loaded:
                if query.search.isEmpty {
                    ContentUnavailableView("No Open Tasks", systemImage: "checkmark.circle")
                } else {
                    ContentUnavailableView.search(text: query.search)
                }
            }
        }
    }
}
