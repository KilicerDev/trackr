//
//  Tasks — the reference feature. Same layouts as the web /tasks page:
//    • Board: columns (default: project) × collapsible rows (default: status)
//    • List:  grouped rows (default: status)
//  Selecting a task opens the detail in an inspector: a trailing panel on
//  iPad / unfolded Duo, a sheet on iPhone.
//
//  File roles (copy for new sections):
//    <Name>Screen   layout + grouping settings, selection, inspector, errors
//    <Name>Board / <Name>List / <Name>Card / <Name>Row   presentation only
//    <Name>Detail   one item, edits go through the store
//

import SwiftUI
import TrackrKit

enum TaskLayout: String, CaseIterable {
    case board, list
}

struct TasksScreen: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.horizontalSizeClass) private var sizeClass

    @AppStorage("tasks.layout") private var layout: TaskLayout = .board
    @AppStorage("tasks.board.columns") private var columns: TaskGrouping = .project
    @AppStorage("tasks.board.rows") private var rows: TaskGrouping = .status
    @AppStorage("tasks.list.group") private var listGroup: TaskGrouping = .status

    @State private var query = TaskQuery()
    @State private var folds = FoldState()
    /// Per window, so rotating (which rebuilds the shell) and relaunching
    /// keep the open task.
    @SceneStorage("tasks.selection") private var selection: API.Task.ID?
    @State private var editError: String?

    private var store: TaskStore { workspace.tasks }

    var body: some View {
        NavigationStack {
            let tasks = query.filter(store.tasks)
            Group {
                switch layout {
                case .board:
                    TaskBoard(tasks: tasks, columns: columns, rows: rows, users: store.users,
                              folds: $folds, selection: $selection, actions: actions)
                case .list:
                    TaskList(tasks: tasks, grouping: listGroup, users: store.users,
                             folds: $folds, selection: $selection, actions: actions)
                }
            }
            .overlay { TaskLoadOverlay(state: store.state, isEmpty: tasks.isEmpty, search: query.search) }
            .navigationTitle("Tasks")
            // The board needs every point of height; the list keeps the large title.
            .navigationBarTitleDisplayMode(layout == .board ? .inline : .automatic)
            .searchable(text: $query.search, prompt: "Search tasks")
            // A search button that expands on tap: a full-width field next to
            // the iPad's floating tab bar collides with it.
            .searchToolbarBehavior(.minimize)
            .toolbar { viewMenu }
            .task { if store.state == .idle { await store.load() } }
        }
        .inspector(isPresented: isInspecting) {
            NavigationStack {
                if let selection, store.task(id: selection) != nil {
                    TaskDetail(taskID: selection)
                        .id(selection)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Close", systemImage: "xmark") { self.selection = nil }
                            }
                        }
                }
            }
            .inspectorColumnWidth(min: 360, ideal: 420, max: 560)
        }
        .errorAlert("Couldn't Update Task", message: $editError)
    }

    // MARK: - Toolbar

    private var viewMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("Layout", selection: $layout) {
                    Label("Board", systemImage: "rectangle.split.3x1").tag(TaskLayout.board)
                    Label("List", systemImage: "list.bullet").tag(TaskLayout.list)
                }
                .pickerStyle(.inline)

                switch layout {
                case .board:
                    groupingPicker("Columns", selection: $columns, options: TaskGrouping.allCases)
                    groupingPicker("Rows", selection: $rows, options: [.status, .priority, .assignee, .none])
                case .list:
                    groupingPicker("Group By", selection: $listGroup, options: TaskGrouping.allCases)
                }

                Picker("Show", selection: scopeBinding) {
                    Text("My Tasks").tag(TaskScope.mine)
                    Text("All Tasks").tag(TaskScope.all)
                }
                .pickerStyle(.menu)
            } label: {
                Label("View Options", systemImage: layout == .board ? "rectangle.split.3x1" : "list.bullet")
            }
        }
    }

    private func groupingPicker(
        _ title: LocalizedStringKey, selection: Binding<TaskGrouping>, options: [TaskGrouping]
    ) -> some View {
        Picker(title, selection: selection) {
            ForEach(options) { Text($0.label).tag($0) }
        }
        .pickerStyle(.menu)
    }

    // MARK: - State

    /// On iPhone the inspector is a sheet the user can swipe away. On iPad
    /// it only closes via the ✕ button (which clears `selection` itself); a
    /// `false` from the system there comes from the shell rebuilding on
    /// rotation and must not drop the open task.
    private var isInspecting: Binding<Bool> {
        Binding(get: { selection != nil }, set: { presented in
            if !presented, sizeClass == .compact { selection = nil }
        })
    }

    private var scopeBinding: Binding<TaskScope> {
        Binding(get: { store.scope }, set: { scope in Task { await store.load(scope: scope) } })
    }

    private var actions: TaskActions {
        TaskActions(
            setStatus: { status, id in
                Task {
                    do { try await store.setStatus(status, for: id) }
                    catch { editError = error.localizedDescription }
                }
            },
            reload: { await store.load() }
        )
    }
}

/// Spinner, error with retry, or empty state — whichever applies.
private struct TaskLoadOverlay: View {
    @Environment(Workspace.self) private var workspace
    let state: LoadState
    let isEmpty: Bool
    let search: String

    var body: some View {
        if isEmpty {
            switch state {
            case .idle, .loading:
                ProgressView()
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't Load Tasks", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await workspace.tasks.load() } }
                }
            case .loaded:
                if search.isEmpty {
                    ContentUnavailableView("No Tasks", systemImage: "checkmark.circle")
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
    }
}
