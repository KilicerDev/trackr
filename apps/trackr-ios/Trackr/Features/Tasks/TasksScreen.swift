//
//  Tasks — header with the List/Board switch, saved views, filters and
//  "Neue Aufgabe"; the board (columns, default: project) or the grouped
//  list below. The open task shows in TaskPanel (placed by the shell).
//

import SwiftUI
import TrackrKit

enum TaskLayout: String { case list, board }

struct TasksScreen: View {
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide

    @AppStorage("tasks.layout") private var layout: TaskLayout = .board
    @AppStorage("tasks.grouping") private var grouping: Grouping = .project
    @AppStorage("tasks.hideDone") private var hideDone = true
    /// Saved view (web "Views" preset); empty = none.
    @AppStorage("tasks.savedView") private var activeViewID = ""
    @AppStorage("tasks.sort") private var sort: TaskSort = .urgency
    @AppStorage("tasks.filter.due") private var due: TaskDueFilter = .any
    @AppStorage("tasks.filter.statuses") private var statuses = ""
    @AppStorage("tasks.filter.priorities") private var priorities = ""
    @AppStorage("tasks.filter.projects") private var projects = ""
    @AppStorage("tasks.filter.people") private var people = ""
    @State private var sortMenu = false

    @State private var viewsMenu = false
    @State private var filterMenu = false

    private var store: TaskStore { workspace.tasks }

    var body: some View {
        let tasks = visibleTasks
        VStack(alignment: .leading, spacing: isWide ? 20 : 14) {
            header(tasks)
                .padding(.horizontal, isWide ? 8 : 16)
                .padding(.trailing, isWide ? 16 : 0)

            ZStack {
                switch layout {
                case .board:
                    TaskBoard(tasks: tasks, grouping: grouping, sort: sort, reload: reload)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                case .list:
                    TaskListView(tasks: tasks, grouping: grouping, sort: sort, reload: reload)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
                stateOverlay(isEmpty: tasks.isEmpty)
            }
            .animation(Motion.respecting(Motion.snappy), value: layout)
            .padding(.trailing, isWide ? 24 : 0)
            .padding(.bottom, isWide ? 24 : 0)
        }
        .task { if store.state == .idle { await store.load() } }
    }

    // MARK: - Header

    @ViewBuilder
    private func header(_ tasks: [API.Task]) -> some View {
        let subtitle = TaskFacts.headline(tasks).text
        if isWide {
            HStack(alignment: .center, spacing: 12) {
                ScreenHeader(title: "Tasks", subtitle: subtitle)
                Spacer(minLength: 12)
                controls
                InkButton(title: "Neue Aufgabe", leadingIcon: "plus", height: 46) { newTask() }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    ScreenHeader(title: "Tasks")
                    Text(subtitle)
                        .font(.geist(15))
                        .foregroundStyle(Palette.secondary)
                        .contentTransition(.numericText())
                }
                HStack(spacing: 8) {
                    controls
                    Spacer(minLength: 0)
                    Button(action: newTask) {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Palette.surface)
                            .frame(width: 44, height: 44)
                            .background(Palette.ink, in: .circle)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("Neue Aufgabe")
                }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            SegmentedSwitch(options: [TaskLayout.list, .board], selection: $layout) { $0 == .list ? "List" : "Board" }
                .fixedSize()

            IconButton(systemImage: activeView == nil ? "bookmark" : "bookmark.fill", size: 44,
                       isActive: viewsMenu, label: "Gespeicherte Ansichten") { viewsMenu.toggle() }
                .popup(isPresented: $viewsMenu, edge: isWide ? .trailing : .leading, width: 270) { savedViewsMenu }

            IconButton(systemImage: "arrow.up.arrow.down", size: 44, isActive: sortMenu || sort != .urgency,
                       label: "Sortieren: \(sort.title)") { sortMenu.toggle() }
                .popup(isPresented: $sortMenu, edge: isWide ? .trailing : .leading, width: 250) { TaskSortMenu() }

            Button { filterMenu.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .padding(.leading, 12)
                    Text("\(activeFilterCount)")
                        .font(.geist(13, .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(activeFilterCount)))
                        .foregroundStyle(Palette.limeInk)
                        .frame(minWidth: 32, minHeight: 32)
                        .background(Palette.lime, in: .capsule)
                }
                .padding(.trailing, 6)
                .frame(height: 44)
                .background(filterMenu ? Palette.fillPressed : Palette.fill, in: .capsule)
            }
            .buttonStyle(.press)
            .fixedSize()
            .accessibilityLabel("Filter, \(activeFilterCount) aktiv")
            .popup(isPresented: $filterMenu, edge: isWide ? .trailing : .leading, width: 290) { filterMenuContent }
        }
    }

    // MARK: - Menus

    private var savedViewsMenu: some View {
        VStack(alignment: .leading, spacing: 2) {
            PopupHeader(title: "Gespeicherte Ansichten")
            PopupRow(title: "Keine", isSelected: activeView == nil) {
                Image(systemName: "square.dashed").frame(width: 18)
            } action: {
                animate { activeViewID = "" }
                viewsMenu = false
            }
            ForEach(workspace.savedViews.taskViews) { view in
                PopupRow(title: view.name, isSelected: activeViewID == view.id) {
                    Image(systemName: "bookmark").frame(width: 18)
                } action: {
                    apply(view)
                    viewsMenu = false
                }
            }
            if workspace.savedViews.taskViews.isEmpty {
                Text("Ansichten legst du im Web unter Tasks an.")
                    .font(.meta)
                    .foregroundStyle(Palette.tertiary)
                    .padding(10)
            }
        }
        .padding(6)
    }

    private var filterMenuContent: some View {
        TaskFilterMenu(layout: layout, activeViewID: $activeViewID)
    }

    // MARK: - States

    @ViewBuilder
    private func stateOverlay(isEmpty: Bool) -> some View {
        if isEmpty {
            switch store.state {
            case .idle, .loading:
                LoadingBoard()
            case .failed(let message):
                EmptyState(icon: "wifi.exclamationmark", title: "Keine Verbindung", message: message,
                           action: ("Erneut versuchen", { Task { await reload() } }))
            case .loaded:
                if !shell.search.isEmpty {
                    EmptyState(icon: "magnifyingglass", title: "Nichts gefunden",
                               message: "Keine Aufgabe passt zu „\(shell.search)“.")
                } else {
                    EmptyState(icon: "checkmark", title: "Alles erledigt",
                               message: "Keine offenen Aufgaben hier.",
                               action: ("Neue Aufgabe", { newTask() }))
                }
            }
        }
    }

    // MARK: - Data

    private var visibleTasks: [API.Task] {
        let filters = filterState
        let (today, weekEnd) = TaskFilterState.todayAndWeekEnd
        return store.tasks.filter { task in
            task.matches(search: shell.search)
                && (activeView?.config.matches(task) ?? true)
                && !(hideDone && task.taskStatus.isClosed)
                && filters.matches(task, today: today, weekEnd: weekEnd)
        }
    }

    private var activeView: API.SavedTaskView? {
        activeViewID.isEmpty ? nil : workspace.savedViews.taskView(id: activeViewID)
    }

    private var filterState: TaskFilterState {
        TaskFilterState(due: due, statuses: StoredSet.decode(statuses), priorities: StoredSet.decode(priorities),
                        projects: StoredSet.decode(projects), people: StoredSet.decode(people))
    }

    /// Mine scope, hidden done tasks, a saved view and each filter narrow the list.
    private var activeFilterCount: Int {
        (store.scope == .mine ? 1 : 0) + (hideDone ? 1 : 0) + (activeView == nil ? 0 : 1) + filterState.count
    }

    private func apply(_ view: API.SavedTaskView) {
        animate(Motion.snappy) {
            activeViewID = view.id
            layout = view.config.layoutIsBoard ? .board : .list
            let group = view.config.layoutIsBoard ? view.config.columns : view.config.listGrouping
            if [.project, .status, .priority, .assignee].contains(group) { grouping = group }
        }
        // Saved views filter locally over all tasks, like the web page.
        if store.scope != .all { Task { await store.load(scope: .all) } }
    }

    private func newTask() {
        animate(Motion.panel) { shell.newTask = NewTaskRequest() }
    }

    /// Pull to refresh / "Erneut versuchen": the list plus any directory
    /// that failed earlier (project names).
    private func reload() async {
        async let directories: Void = workspace.loadDirectoriesIfNeeded()
        await store.load()
        await directories
    }
}

extension Grouping {
    var germanLabel: String {
        switch self {
        case .project: "Projekt"
        case .organization: "Organisation"
        case .category: "Kategorie"
        case .status: "Status"
        case .priority: "Priorität"
        case .assignee: "Person"
        default: label
        }
    }

    var icon: String {
        switch self {
        case .project: "folder"
        case .organization: "building.2"
        case .category: "tag"
        case .status: "circle.dashed"
        case .priority: "chart.bar"
        case .assignee: "person"
        default: "square.grid.2x2"
        }
    }
}

// MARK: - Empty & loading

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var action: (String, () -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Palette.limeInk)
                .frame(width: 60, height: 60)
                .background(Palette.lime, in: .circle)
            Text(title).font(.geist(17, .semibold)).foregroundStyle(Palette.ink)
            Text(message).font(.body15).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
            if let action {
                SoftButton(title: action.0, height: 40, action: action.1).padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: 360)
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}

/// Shimmering card placeholders while the first list loads.
struct LoadingBoard: View {
    @State private var phase = false

    var body: some View {
        VStack(spacing: 10) {
            ForEach(0 ..< 3) { i in
                RoundedRectangle(cornerRadius: Radius.card)
                    .fill(Palette.card)
                    .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Palette.cardBorder))
                    .frame(height: i == 1 ? 120 : 96)
                    .opacity(phase ? 0.45 : 1)
                    .animation(Motion.respecting(.easeInOut(duration: 0.9).repeatForever().delay(Double(i) * 0.15)), value: phase)
            }
        }
        .frame(maxWidth: 320)
        .onAppear { phase = true }
        .accessibilityLabel("Lädt")
    }
}
