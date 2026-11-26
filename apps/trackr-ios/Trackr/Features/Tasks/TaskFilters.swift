//
//  Filters and sorting for the Tasks screen, kept in UserDefaults so they
//  survive a relaunch. Multi-selects are stored as comma-joined strings.
//  The popups are their own views reading the same keys, so their ticks
//  follow each tap while they're open.
//

import SwiftUI
import TrackrKit

enum TaskDueFilter: String, CaseIterable {
    case any, overdue, today, week, none

    var title: String {
        switch self {
        case .any: "Egal"
        case .overdue: "Überfällig"
        case .today: "Heute fällig"
        case .week: "Diese Woche"
        case .none: "Ohne Datum"
        }
    }

    func matches(_ task: API.Task, today: String, weekEnd: String) -> Bool {
        switch self {
        case .any: true
        case .overdue: task.overdueDays != nil
        case .today: task.due == today
        case .week: task.due.map { $0 >= today && $0 <= weekEnd } ?? false
        case .none: task.due == nil
        }
    }
}

enum TaskSort: String, CaseIterable {
    case urgency, due, priority, updated, created, title

    var title: String {
        switch self {
        case .urgency: "Dringlichkeit"
        case .due: "Fälligkeit"
        case .priority: "Priorität"
        case .updated: "Zuletzt geändert"
        case .created: "Neueste zuerst"
        case .title: "Titel A–Z"
        }
    }

    var icon: String {
        switch self {
        case .urgency: "flame"
        case .due: "calendar"
        case .priority: "chart.bar"
        case .updated: "clock.arrow.circlepath"
        case .created: "sparkles"
        case .title: "textformat"
        }
    }

    /// Items inside a column/group; ties fall back to urgency.
    var order: (API.Task, API.Task) -> Bool {
        switch self {
        case .urgency:
            return API.Task.isMoreUrgent
        case .due:
            return { a, b in
                switch (a.due, b.due) {
                case let (x?, y?) where x != y: return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return API.Task.isMoreUrgent(a, than: b)
                }
            }
        case .priority:
            return { a, b in
                a.taskPriority.bars != b.taskPriority.bars ? a.taskPriority.bars > b.taskPriority.bars
                    : API.Task.isMoreUrgent(a, than: b)
            }
        case .updated:
            return { a, b in
                let (x, y) = (a.updated ?? "", b.updated ?? "")
                return x != y ? x > y : API.Task.isMoreUrgent(a, than: b)
            }
        case .created:
            return { a, b in
                let (x, y) = (a.createdAt ?? "", b.createdAt ?? "")
                return x != y ? x > y : API.Task.isMoreUrgent(a, than: b)
            }
        case .title:
            return { a, b in a.title.localizedStandardCompare(b.title) == .orderedAscending }
        }
    }
}

/// "a,b,c" ↔ Set in UserDefaults.
enum StoredSet {
    static func decode(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map(String.init).filter { !$0.isEmpty })
    }

    static func encode(_ set: Set<String>) -> String {
        set.sorted().joined(separator: ",")
    }

    static func toggle(_ value: String, in raw: inout String) {
        var set = decode(raw)
        if set.contains(value) { set.remove(value) } else { set.insert(value) }
        raw = encode(set)
    }
}

/// The filters as stored, and the test a task has to pass.
struct TaskFilterState {
    var due: TaskDueFilter
    var statuses: Set<String>
    var priorities: Set<String>
    var projects: Set<String>
    var people: Set<String>

    /// How many of these narrow the list (for the badge).
    var count: Int {
        (due == .any ? 0 : 1) + (statuses.isEmpty ? 0 : 1) + (priorities.isEmpty ? 0 : 1)
            + (projects.isEmpty ? 0 : 1) + (people.isEmpty ? 0 : 1)
    }

    func matches(_ task: API.Task, today: String, weekEnd: String) -> Bool {
        due.matches(task, today: today, weekEnd: weekEnd)
            && (statuses.isEmpty || statuses.contains(task.taskStatus.rawValue))
            && (priorities.isEmpty || priorities.contains(task.taskPriority.rawValue))
            && (projects.isEmpty || projects.contains(task.project))
            && (people.isEmpty || !people.isDisjoint(with: task.assignees ?? []))
    }

    /// Today and the Sunday of this week, "yyyy-MM-dd".
    static var todayAndWeekEnd: (String, String) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let weekday = calendar.component(.weekday, from: today) // 1 = Sunday
        let sunday = calendar.date(byAdding: .day, value: (8 - weekday) % 7, to: today) ?? today
        return (Day.string(from: today), Day.string(from: sunday))
    }
}

// MARK: - Popups

/// "Filter": scope, due, status, priority, project, person, grouping, done.
struct TaskFilterMenu: View {
    let layout: TaskLayout
    @Binding var activeViewID: String

    @Environment(Workspace.self) private var workspace
    @AppStorage("tasks.grouping") private var grouping: Grouping = .project
    @AppStorage("tasks.hideDone") private var hideDone = true
    @AppStorage("tasks.filter.due") private var due: TaskDueFilter = .any
    @AppStorage("tasks.filter.statuses") private var statuses = ""
    @AppStorage("tasks.filter.priorities") private var priorities = ""
    @AppStorage("tasks.filter.projects") private var projects = ""
    @AppStorage("tasks.filter.people") private var people = ""
    @State private var showsAllProjects = false

    private var store: TaskStore { workspace.tasks }

    var body: some View {
        FittingScroll {
            VStack(alignment: .leading, spacing: 2) {
                section("Anzeigen")
                ForEach(TaskScope.allCases, id: \.self) { scope in
                    PopupRow(title: scope == .mine ? "Meine Aufgaben" : "Alle Aufgaben", isSelected: store.scope == scope) {
                        Image(systemName: scope == .mine ? "person" : "person.2").frame(width: 18)
                    } action: {
                        guard scope != store.scope else { return }
                        activeViewID = ""
                        Task { await store.load(scope: scope) }
                    }
                }

                divider
                section("Fällig")
                chips(TaskDueFilter.allCases.map { ($0.rawValue, $0.title) }, isOn: { due.rawValue == $0 }) { raw in
                    due = TaskDueFilter(rawValue: raw) ?? .any
                }

                divider
                section("Status")
                chips(TaskStatus.workflowOrder.filter { $0 != .cancelled }.map { ($0.rawValue, $0.label) },
                      isOn: { StoredSet.decode(statuses).contains($0) }) { StoredSet.toggle($0, in: &statuses) }

                divider
                section("Priorität")
                chips(TaskPriority.allCases.reversed().map { ($0.rawValue, $0 == .none ? "Keine" : $0.label) },
                      isOn: { StoredSet.decode(priorities).contains($0) }) { StoredSet.toggle($0, in: &priorities) }

                divider
                section("Projekt")
                projectRows

                if !peopleOptions.isEmpty {
                    divider
                    section("Person")
                    ForEach(peopleOptions, id: \.id) { person in
                        PopupRow(title: person.user.name, isSelected: StoredSet.decode(people).contains(person.id)) {
                            Avatar(user: person.user, size: 20).frame(width: 18)
                        } action: {
                            animate(Motion.snappy) { StoredSet.toggle(person.id, in: &people) }
                        }
                    }
                }

                divider
                section(layout == .board ? "Spalten" : "Gruppieren")
                ForEach([Grouping.project, .status, .priority, .assignee], id: \.self) { option in
                    PopupRow(title: option.germanLabel, isSelected: grouping == option) {
                        Image(systemName: option.icon).frame(width: 18)
                    } action: {
                        animate(Motion.snappy) { grouping = option }
                    }
                }

                divider
                HStack {
                    Text("Erledigte ausblenden").font(.geist(14.5)).foregroundStyle(Palette.ink)
                    Spacer()
                    ToggleSwitch(isOn: $hideDone.animation(Motion.snappy))
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 44)

                if hasFilters {
                    divider
                    PopupRow(title: "Filter zurücksetzen", tone: Palette.inkSoft) {
                        Image(systemName: "arrow.counterclockwise").frame(width: 18)
                    } action: {
                        animate(Motion.snappy) { reset() }
                    }
                }
            }
            .padding(6)
            .animation(Motion.respecting(Motion.snappy), value: statuses + priorities + projects + people + due.rawValue)
        }
    }

    // MARK: - Parts

    private func section(_ title: String) -> some View { PopupHeader(title: title) }

    private var divider: some View {
        Divider().overlay(Palette.hairline).padding(.vertical, 4)
    }

    /// Wrapping toggle chips: ink when on.
    private func chips(_ options: [(String, String)], isOn: @escaping (String) -> Bool,
                       toggle: @escaping (String) -> Void) -> some View {
        FlowLayout(spacing: 6) {
            ForEach(options, id: \.0) { option in
                let on = isOn(option.0)
                Button {
                    animate(Motion.snappy) { toggle(option.0) }
                } label: {
                    Text(option.1)
                        .font(.geist(13, .medium))
                        .foregroundStyle(on ? Palette.surface : Palette.inkSoft)
                        .padding(.horizontal, 11)
                        .frame(height: 30)
                        .background(on ? Palette.ink : Palette.fill, in: .capsule)
                }
                .buttonStyle(.press)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var projectRows: some View {
        let all = projectOptions
        let shown = showsAllProjects ? all : Array(all.prefix(6))
        ForEach(shown, id: \.key) { project in
            PopupRow(title: project.name, isSelected: StoredSet.decode(projects).contains(project.key)) {
                Circle().fill(Color(css: project.color)).frame(width: 8, height: 8).frame(width: 18)
            } action: {
                animate(Motion.snappy) { StoredSet.toggle(project.key, in: &projects) }
            }
        }
        if all.count > 6 {
            PopupRow(title: showsAllProjects ? "Weniger" : "Alle \(all.count) Projekte", tone: Palette.secondary) {
                Image(systemName: showsAllProjects ? "chevron.up" : "chevron.down").frame(width: 18)
            } action: {
                animate(Motion.snappy) { showsAllProjects.toggle() }
            }
        }
    }

    /// Projects that have tasks in the loaded list, busiest first.
    private var projectOptions: [API.Project] {
        let counts = Dictionary(grouping: store.tasks, by: \.project).mapValues(\.count)
        let selected = StoredSet.decode(projects)
        return workspace.projects.projects
            .filter { counts[$0.key] != nil || selected.contains($0.key) }
            .sorted { (counts[$0.key] ?? 0, $1.name) > (counts[$1.key] ?? 0, $0.name) }
    }

    private var peopleOptions: [(id: String, user: API.DisplayUser)] {
        let ids = Set(store.tasks.flatMap { $0.assignees ?? [] })
        return ids.compactMap { id in store.users[id].map { (id, $0) } }
            .sorted { $0.user.name.localizedStandardCompare($1.user.name) == .orderedAscending }
    }

    private var hasFilters: Bool {
        due != .any || !statuses.isEmpty || !priorities.isEmpty || !projects.isEmpty || !people.isEmpty
    }

    private func reset() {
        due = .any
        statuses = ""
        priorities = ""
        projects = ""
        people = ""
    }
}

/// "Sortieren".
struct TaskSortMenu: View {
    @AppStorage("tasks.sort") private var sort: TaskSort = .urgency

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PopupHeader(title: "Sortieren")
            ForEach(TaskSort.allCases, id: \.self) { option in
                PopupRow(title: option.title, isSelected: sort == option) {
                    Image(systemName: option.icon).frame(width: 18)
                } action: {
                    animate(Motion.snappy) { sort = option }
                }
            }
        }
        .padding(6)
    }
}
