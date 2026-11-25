//
//  Tasks — same layouts as the web /tasks page:
//    • Board: columns (default: project) × collapsible rows (default: status)
//    • List:  grouped rows (default: status)
//  Selecting a task opens TaskDetail in the inspector.
//
//  A board screen is thin: settings, store calls and error handling here;
//  layout comes from Design/Board, the domain adds its card/row/detail.
//

import SwiftUI
import TrackrKit

struct TasksScreen: View {
    @Environment(Workspace.self) private var workspace
    @Environment(\.horizontalSizeClass) private var sizeClass

    private let settings = BoardSettings(key: "tasks", columns: .project)
    @State private var search = ""
    @State private var folds = FoldState()
    /// Per window, so rotating (which rebuilds the shell) and relaunching
    /// keep the open task.
    @SceneStorage("tasks.selection") private var selection: API.Task.ID?
    @State private var editError: String?
    @State private var isCreating = false
    /// Saved view (web "Views" preset) currently applied; empty = none.
    @AppStorage("tasks.savedView") private var activeViewID = ""

    private var store: TaskStore { workspace.tasks }

    var body: some View {
        InspectorStack(selection: $selection, isCompact: sizeClass == .compact) {
            let tasks = store.tasks.filter { task in
                task.matches(search: search) && (activeView?.config.matches(task) ?? true)
            }
            let titles = GroupTitles(users: store.users, projectNames: workspace.projects.names)
            Group {
                switch settings.layout {
                case .board:
                    BoardView(items: tasks, columns: settings.columns, rows: settings.rows, titles: titles,
                              folds: $folds, selection: $selection, reload: { await reload() }) { task, showStatus, isSelected in
                        TaskCard(task: task, users: store.users, showStatus: showStatus, isSelected: isSelected)
                    } menu: { statusMenu(for: $0) }
                case .list:
                    GroupedList(items: tasks, grouping: settings.listGroup, titles: titles,
                                folds: $folds, selection: $selection, reload: { await reload() }) { task in
                        TaskRow(task: task, users: store.users)
                    } swipe: { doneAction(for: $0) } menu: { statusMenu(for: $0) }
                }
            }
            .overlay {
                LoadStateOverlay(state: store.state, isEmpty: tasks.isEmpty, search: search,
                                 noun: "Tasks", emptyImage: "checkmark.circle", retry: { await reload() })
            }
            .navigationTitle("Tasks")
            // The section is obvious from the tab/sidebar; the bar keeps only
            // its controls, so they can share the row with the tab bar.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            // The navigation container's background shows behind the bar, so
            // the header has the board's grey instead of a white band. (With
            // the iPad's top tab bar, the strip behind that bar belongs to the
            // system tab container and stays white — no API colors it.)
            .containerBackground(Color(.systemGroupedBackground), for: .navigation)
            .searchable(text: $search, prompt: "Search tasks")
            // A search button that expands on tap: a full-width field next to
            // the iPad's floating tab bar collides with it.
            .searchToolbarBehavior(.minimize)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Task", systemImage: "plus") { isCreating = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    BoardOptionsMenu(settings: settings, columnOptions: API.Task.columnGroupings,
                                     rowOptions: API.Task.rowGroupings) {
                        Picker("Show", selection: showBinding) {
                            Text("My Tasks").tag("mine")
                            Text("All Tasks").tag("all")
                            if !workspace.savedViews.taskViews.isEmpty {
                                Section("Saved Views") {
                                    ForEach(workspace.savedViews.taskViews) { view in
                                        Text(view.name).tag("view:\(view.id)")
                                    }
                                }
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
            }
            .task { if store.state == .idle { await store.load() } }
            .sheet(isPresented: $isCreating) {
                TaskFormSheet(initial: TaskDraft(), candidates: projectMembers) { draft in
                    guard let projectKey = draft.projectKey else { return }
                    let task = try await store.create(NewTask(
                        title: draft.title, projectKey: projectKey,
                        description: draft.description.isEmpty ? nil : draft.description,
                        priority: draft.priority, type: draft.type,
                        assigneeIds: draft.assignees.isEmpty ? nil : draft.assignees
                    ))
                    selection = task.id // open the new task right away
                }
            }
        } detail: { id in
            if store.task(id: id) != nil { TaskDetail(taskID: id) }
        }
        .errorAlert("Couldn't Update Task", message: $editError)
    }

    // MARK: - Actions

    /// Pull to refresh / "Try Again": the list plus any directory that
    /// failed earlier (project names, assignable people).
    private func reload() async {
        async let directories: Void = workspace.loadDirectoriesIfNeeded()
        await store.load()
        await directories
    }

    private func statusMenu(for task: API.Task) -> some View {
        ChoiceMenu(title: "Status", options: TaskStatus.allCases, current: task.taskStatus, label: \.label) {
            setStatus($0, task)
        }
    }

    private func doneAction(for task: API.Task) -> some View {
        let isDone = task.taskStatus == .done
        return Button(isDone ? "Reopen" : "Done", systemImage: isDone ? "arrow.uturn.backward" : "checkmark") {
            setStatus(isDone ? .todo : .done, task)
        }
        .tint(isDone ? .gray : TaskStatus.done.color)
    }

    private func setStatus(_ status: TaskStatus, _ task: API.Task) {
        Task {
            do { try await store.setStatus(status, for: task.id) }
            catch { editError = error.localizedDescription }
        }
    }

    /// Assignable people for a new task: the project's members.
    private func projectMembers(_ projectKey: String?) -> [API.PickerUser] {
        let members = projectKey.flatMap(workspace.projects.project(key:))?.members ?? []
        return members.map { API.PickerUser(id: $0.id, name: $0.name, color: store.users[$0.id]?.color ?? "") }
    }

    // MARK: - Show (scope or saved view)

    private var activeView: API.SavedTaskView? {
        activeViewID.isEmpty ? nil : workspace.savedViews.taskView(id: activeViewID)
    }

    /// One choice: "mine", "all", or "view:<id>". A saved view filters
    /// locally (no request) over all tasks, like the web page, and brings
    /// its layout along.
    private var showBinding: Binding<String> {
        Binding(
            get: { activeView.map { "view:\($0.id)" } ?? store.scope.rawValue },
            set: { value in
                if value.hasPrefix("view:") {
                    let id = String(value.dropFirst(5))
                    activeViewID = id
                    if let view = workspace.savedViews.taskView(id: id) { apply(view.config) }
                    if store.scope != .all { Task { await store.load(scope: .all) } }
                } else if let scope = TaskScope(rawValue: value) {
                    activeViewID = ""
                    if scope != store.scope { Task { await store.load(scope: scope) } }
                }
            }
        )
    }

    private func apply(_ config: API.TaskViewConfig) {
        settings.layout = config.layoutIsBoard ? .board : .list
        if API.Task.columnGroupings.contains(config.columns) { settings.columns = config.columns }
        if API.Task.rowGroupings.contains(config.rows) { settings.rows = config.rows }
        if API.Task.columnGroupings.contains(config.listGrouping) { settings.listGroup = config.listGrouping }
    }
}
