//
//  Projekte — the list of projects (cards with status, members, open work)
//  and, once one is picked, its screen. The open project lives in
//  `ShellModel.openProjectID`, so tapping the rail icon again goes back.
//

import SwiftUI
import TrackrKit

struct ProjectsSection: View {
    @Environment(ShellModel.self) private var shell

    var body: some View {
        ZStack {
            if let id = shell.openProjectID {
                ProjectScreen(projectID: id)
                    .id(id)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .opacity))
            } else {
                ProjectsScreen()
                    .transition(.opacity)
            }
        }
        .animation(Motion.respecting(Motion.panel), value: shell.openProjectID)
    }
}

enum ProjectLayout: String { case list, grid }

/// Which projects the list shows, by status.
enum ProjectStatusFilter: String, CaseIterable {
    case running, all, paused, completed, archived

    var title: String {
        switch self {
        case .running: "Laufend"
        case .all: "Alle"
        case .paused: "Pausiert"
        case .completed: "Abgeschlossen"
        case .archived: "Archiviert"
        }
    }

    var icon: String {
        switch self {
        case .running: "play.circle"
        case .all: "square.stack"
        case .paused: "pause.circle"
        case .completed: "checkmark.circle"
        case .archived: "archivebox"
        }
    }

    func matches(_ status: ProjectStatus) -> Bool {
        switch self {
        case .running: [.active, .planned, .prospect].contains(status)
        case .all: true
        case .paused: status == .paused
        case .completed: status == .completed || status == .cancelled
        case .archived: status == .archived
        }
    }
}

enum ProjectSort: String, CaseIterable {
    case name, overdue, open, updated

    var title: String {
        switch self {
        case .name: "Name"
        case .overdue: "Überfällige zuerst"
        case .open: "Meiste offene Aufgaben"
        case .updated: "Zuletzt geändert"
        }
    }

    var icon: String {
        switch self {
        case .name: "textformat"
        case .overdue: "exclamationmark.circle"
        case .open: "circle.dashed"
        case .updated: "clock"
        }
    }
}

struct ProjectsScreen: View {
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide
    @AppStorage("projects.layout") private var layout: ProjectLayout = .grid
    @AppStorage("projects.status") private var status: ProjectStatusFilter = .running
    @AppStorage("projects.mine") private var onlyMine = false
    @AppStorage("projects.sort") private var sort: ProjectSort = .name
    @AppStorage("projects.onlyOverdue") private var onlyOverdue = false
    @State private var filterMenu = false

    private var store: ProjectStore { workspace.projects }

    var body: some View {
        let projects = visible
        VStack(alignment: .leading, spacing: isWide ? 20 : 14) {
            header(projects)
                .padding(.horizontal, isWide ? 8 : 16)
                .padding(.trailing, isWide ? 16 : 0)

            if layout == .list, isWide, !projects.isEmpty {
                ProjectListHeader()
                    .padding(.trailing, 24)
                    .padding(.bottom, -(isWide ? 20 : 14)) // flush with the rows
                    .zIndex(1)
            }
            ScrollView {
                Group {
                    switch layout {
                    case .grid:
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: isWide ? 300 : 280), spacing: 14, alignment: .top)], spacing: 14) {
                            ForEach(Array(projects.enumerated()), id: \.element.id) { index, project in
                                Button { open(project) } label: { ProjectTile(project: project) }
                                    .buttonStyle(.pressSoft)
                                    .staggeredAppear(index)
                            }
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    case .list:
                        ProjectListTable(projects: projects, open: open)
                            .transition(.opacity.combined(with: .scale(scale: 0.985)))
                    }
                }
                .padding(.horizontal, isWide ? 0 : 16)
                .padding(.trailing, isWide ? 24 : 0)
                .padding(.bottom, isWide ? 24 : dockClearance + 12)
                .animation(Motion.respecting(Motion.snappy), value: projects.map(\.id))
            }
            .scrollIndicators(.hidden)
            .refreshable { await store.load() }
            .animation(Motion.respecting(Motion.snappy), value: layout)
            .overlay {
                if projects.isEmpty {
                    switch store.state {
                    case .idle, .loading: LoadingBoard()
                    case .failed(let message):
                        EmptyState(icon: "wifi.exclamationmark", title: "Keine Verbindung", message: message,
                                   action: ("Erneut versuchen", { Task { await store.load() } }))
                    case .loaded:
                        EmptyState(icon: "folder", title: "Keine Projekte",
                                   message: shell.search.isEmpty ? "Nichts passt zum Filter." : "Kein Projekt passt zu „\(shell.search)“.",
                                   action: activeFilterCount > 0 ? ("Filter zurücksetzen", { resetFilters() }) : nil)
                    }
                }
            }
        }
        .task {
            if store.state == .idle { await store.load() }
            // Open/overdue counts come from the task list.
            if workspace.tasks.state == .idle { await workspace.tasks.load() }
        }
    }

    // MARK: - Header

    @ViewBuilder
    private func header(_ projects: [API.Project]) -> some View {
        if isWide {
            HStack(alignment: .center, spacing: 12) {
                ScreenHeader(title: "Projekte", subtitle: subtitle(projects))
                Spacer(minLength: 12)
                controls
                if canCreate {
                    InkButton(title: "Neues Projekt", leadingIcon: "plus", height: 46) { newProject() }
                        .fixedSize()
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    ScreenHeader(title: "Projekte")
                    Text(subtitle(projects)).font(.geist(15)).foregroundStyle(Palette.secondary)
                }
                HStack {
                    controls
                    Spacer(minLength: 0)
                    if canCreate {
                        Button(action: newProject) {
                            Image(systemName: "plus")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Palette.surface)
                                .frame(width: 44, height: 44)
                                .background(Palette.ink, in: .circle)
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Neues Projekt")
                    }
                }
            }
        }
    }

    private var canCreate: Bool { workspace.me?.capabilities.canCreateProjects == true }

    private func newProject() {
        animate(Motion.panel) { shell.isCreatingProject = true }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            SegmentedSwitch(options: [ProjectLayout.list, .grid], selection: $layout) { $0 == .list ? "List" : "Kacheln" }
                .fixedSize()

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

    private var filterMenuContent: some View {
        ProjectFilterMenu()
    }

    // MARK: - Data

    private var visible: [API.Project] {
        let me = workspace.me?.user.id
        let counts = ProjectCounts(tasks: workspace.tasks.tasks)
        return store.projects
            .filter { status.matches($0.projectStatus) }
            .filter { !onlyMine || ($0.members ?? []).contains { $0.id == me } || $0.leadId == me }
            .filter { !onlyOverdue || counts.overdue($0.key) > 0 }
            .filter { project in
                let needle = shell.search.trimmingCharacters(in: .whitespaces)
                return needle.isEmpty || project.name.localizedCaseInsensitiveContains(needle)
                    || project.key.localizedCaseInsensitiveContains(needle)
            }
            .sorted { a, b in
                switch sort {
                case .name: break
                case .overdue:
                    let (x, y) = (counts.overdue(a.key), counts.overdue(b.key))
                    if x != y { return x > y }
                case .open:
                    let (x, y) = (counts.open(a.key), counts.open(b.key))
                    if x != y { return x > y }
                case .updated:
                    let (x, y) = (a.updatedAt ?? "", b.updatedAt ?? "")
                    if x != y { return x > y }
                }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }

    /// Mine, a narrowed status, overdue-only — what's hiding projects.
    private var activeFilterCount: Int {
        (onlyMine ? 1 : 0) + (status == .all ? 0 : 1) + (onlyOverdue ? 1 : 0)
    }

    private func resetFilters() {
        animate(Motion.snappy) {
            onlyMine = false
            status = .all
            onlyOverdue = false
            shell.search = ""
        }
    }

    private func subtitle(_ projects: [API.Project]) -> String {
        let active = store.projects.count { $0.projectStatus == .active }
        var line = "\(Format.count(active, "aktives Projekt", "aktive Projekte")) · \(store.projects.count) insgesamt"
        if projects.count != store.projects.count { line += " · \(projects.count) angezeigt" }
        return line
    }

    private func open(_ project: API.Project) {
        animate(Motion.panel) {
            shell.selectedTaskID = nil
            shell.openProjectID = project.id
        }
    }
}

/// The filter popup. Its own view with the same stored settings, so the
/// ticks follow each tap while it's open.
struct ProjectFilterMenu: View {
    @Environment(Workspace.self) private var workspace
    @AppStorage("projects.status") private var status: ProjectStatusFilter = .running
    @AppStorage("projects.mine") private var onlyMine = false
    @AppStorage("projects.sort") private var sort: ProjectSort = .name
    @AppStorage("projects.onlyOverdue") private var onlyOverdue = false

    var body: some View {
        let projects = workspace.projects.projects
        FittingScroll {
            VStack(alignment: .leading, spacing: 2) {
                PopupHeader(title: "Anzeigen")
                PopupRow(title: "Alle Projekte", isSelected: !onlyMine) {
                    Image(systemName: "person.2").frame(width: 18)
                } action: { animate(Motion.snappy) { onlyMine = false } }
                PopupRow(title: "Meine Projekte", isSelected: onlyMine) {
                    Image(systemName: "person").frame(width: 18)
                } action: { animate(Motion.snappy) { onlyMine = true } }
                Divider().overlay(Palette.hairline).padding(.vertical, 4)
                PopupHeader(title: "Status")
                ForEach(ProjectStatusFilter.allCases, id: \.self) { option in
                    PopupRow(title: "\(option.title) · \(projects.count { option.matches($0.projectStatus) })",
                             isSelected: status == option) {
                        Image(systemName: option.icon).frame(width: 18)
                    } action: { animate(Motion.snappy) { status = option } }
                }
                Divider().overlay(Palette.hairline).padding(.vertical, 4)
                PopupHeader(title: "Sortieren")
                ForEach(ProjectSort.allCases, id: \.self) { option in
                    PopupRow(title: option.title, isSelected: sort == option) {
                        Image(systemName: option.icon).frame(width: 18)
                    } action: { animate(Motion.snappy) { sort = option } }
                }
                Divider().overlay(Palette.hairline).padding(.vertical, 4)
                HStack {
                    Text("Nur mit Überfälligem").font(.geist(14.5)).foregroundStyle(Palette.ink)
                    Spacer()
                    ToggleSwitch(isOn: $onlyOverdue.animation(Motion.snappy))
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
            }
            .padding(6)
        }
    }
}

/// Open / overdue / done counts per project key, from the loaded tasks.
struct ProjectCounts {
    private var byKey: [String: ProjectFacts.Progress] = [:]

    init(tasks: [API.Task]) {
        let grouped = Dictionary(grouping: tasks, by: \.project)
        byKey = grouped.mapValues(ProjectFacts.progress)
    }

    func progress(_ key: String) -> ProjectFacts.Progress { byKey[key] ?? .init() }
    func open(_ key: String) -> Int { progress(key).open }
    func overdue(_ key: String) -> Int { progress(key).overdue }
}

/// The list's column titles. Sits above the scrolling rows (not inside
/// them), so rows vanish cleanly under its bottom edge.
struct ProjectListHeader: View {
    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20)
        return HStack(spacing: 14) {
            Text("Projekt").frame(maxWidth: .infinity, alignment: .leading)
            Text("Status").frame(width: 110, alignment: .leading)
            Text("Fortschritt").frame(width: 170, alignment: .leading)
            Text("Offen").frame(width: 60, alignment: .trailing)
            Text("Überfällig").frame(width: 80, alignment: .trailing)
            Text("Team").frame(width: 100, alignment: .trailing)
        }
        .font(.geist(12.5, .medium))
        .foregroundStyle(Palette.secondary)
        .padding(.horizontal, 18)
        .frame(height: 44)
        .background(Palette.band, in: shape)
        .overlay(shape.strokeBorder(Palette.hairline))
    }

}

/// List view: one rounded block, a row per project with its numbers.
struct ProjectListTable: View {
    let projects: [API.Project]
    let open: (API.Project) -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(\.isWide) private var isWide

    var body: some View {
        let counts = ProjectCounts(tasks: workspace.tasks.tasks)
        VStack(spacing: 0) {
            ForEach(Array(projects.enumerated()), id: \.element.id) { index, project in
                Button { open(project) } label: { row(project, counts.progress(project.key)) }
                    .buttonStyle(.pressSoft)
                    .overlay(alignment: .top) {
                        if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) }
                    }
                    .staggeredAppear(index)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(Palette.raised, in: bodyShape)
        .clipShape(bodyShape)
        .overlay(bodyShape.strokeBorder(Palette.hairline))
    }

    /// Rows: rounded only at the bottom when the header sits on top.
    private var bodyShape: UnevenRoundedRectangle {
        let top: CGFloat = isWide ? 0 : 20
        return UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: 20,
                                      bottomTrailingRadius: 20, topTrailingRadius: top)
    }

    private func row(_ project: API.Project, _ p: ProjectFacts.Progress) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 12) {
                Text(project.icon ?? String(project.name.prefix(1)))
                    .font(.geist(14, .semibold))
                    .foregroundStyle(Palette.ink.opacity(0.75))
                    .frame(width: 34, height: 34)
                    .background(Color(css: project.color).opacity(0.55), in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name).font(.geist(15, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    Text(isWide ? project.key : "\(project.key) · \(ProjectFacts.statusLabel(project.projectStatus)) · \(p.open) offen")
                        .font(.geist(12.5)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isWide {
                Pill(text: ProjectFacts.statusLabel(project.projectStatus),
                     tint: project.projectStatus == .active ? Tint(background: Palette.lime.opacity(0.6), dot: Palette.limeDeep, text: Palette.limeInk) : .neutral,
                     size: .small)
                    .frame(width: 110, alignment: .leading)
                HStack(spacing: 10) {
                    ProgressTrack(logged: Double(p.done), estimate: Double(max(p.total, 1)))
                        .opacity(p.total > 0 ? 1 : 0.5)
                    Text(p.total > 0 ? "\(p.percent) %" : "—")
                        .font(.geist(12.5, .medium)).monospacedDigit().foregroundStyle(Palette.inkSoft)
                        .lineLimit(1).fixedSize()
                        .frame(width: 46, alignment: .trailing)
                }
                .frame(width: 170)
                Text("\(p.open)").font(.geist(14)).monospacedDigit().foregroundStyle(Palette.ink)
                    .frame(width: 60, alignment: .trailing)
                Text(p.overdue > 0 ? "\(p.overdue)" : "—").font(.geist(14, p.overdue > 0 ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(p.overdue > 0 ? Palette.danger : Palette.tertiary)
                    .frame(width: 80, alignment: .trailing)
                AvatarStack(users: (project.members ?? []).map { m in
                    workspace.tasks.users[m.id] ?? API.DisplayUser(name: m.name, color: "")
                }, size: 26, ring: Palette.raised)
                    .frame(width: 100, alignment: .trailing)
            } else {
                if p.overdue > 0 {
                    Text("\(p.overdue)").font(.geist(12.5, .semibold)).foregroundStyle(Palette.dangerInk)
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(Palette.dangerSoft, in: .capsule)
                }
                Text(p.total > 0 ? "\(p.percent) %" : "—")
                    .font(.geist(13, .medium)).monospacedDigit().foregroundStyle(Palette.inkSoft)
                    .lineLimit(1).fixedSize()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.tertiary)
            }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 62)
        .contentShape(.rect)
    }
}

/// A project card: color tile, name, key, status, description, members,
/// open and overdue counts from the loaded tasks.
struct ProjectTile: View {
    /// One height for every tile; the content is laid out to fit it.
    static let height: CGFloat = 196

    let project: API.Project
    @Environment(Workspace.self) private var workspace

    var body: some View {
        let tasks = workspace.tasks.tasks.filter { $0.project == project.key }
        let progress = ProjectFacts.progress(tasks)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(project.icon ?? String(project.name.prefix(1)))
                    .font(.geist(17, .semibold))
                    .foregroundStyle(Palette.ink.opacity(0.75))
                    .frame(width: 42, height: 42)
                    .background(Color(css: project.color).opacity(0.55), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name).font(.geist(16, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    Text(project.key).font(.geist(12.5)).foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 6)
                Pill(text: ProjectFacts.statusLabel(project.projectStatus),
                     tint: project.projectStatus == .active ? Tint(background: Palette.lime.opacity(0.6), dot: Palette.limeDeep, text: Palette.limeInk) : .neutral,
                     size: .small)
            }
            Text(project.description?.isEmpty == false ? project.description! : "Keine Beschreibung.")
                .font(.geist(13.5))
                .foregroundStyle(project.description?.isEmpty == false ? Palette.inkSoft : Palette.tertiary)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            // Always the same rows, so every card in the grid is equally tall.
            ProgressTrack(logged: Double(progress.done), estimate: Double(max(progress.total, 1)))
                .opacity(progress.total > 0 ? 1 : 0.5)
            HStack(spacing: 12) {
                if progress.total == 0 {
                    Label("Keine Aufgaben", systemImage: "circle.dashed").fixedSize()
                } else {
                    Label("\(progress.open) offen", systemImage: "circle.dashed").fixedSize()
                    if progress.overdue > 0 {
                        Label("\(progress.overdue) überfällig", systemImage: "exclamationmark.circle")
                            .foregroundStyle(Palette.danger)
                            .fixedSize()
                    }
                }
                Spacer(minLength: 4)
                AvatarStack(users: (project.members ?? []).map { m in
                    workspace.tasks.users[m.id] ?? API.DisplayUser(name: m.name, color: "")
                }, size: 26, ring: Palette.raised)
            }
            .font(.geist(12.5))
            .foregroundStyle(Palette.secondary)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
        .background(Palette.raised, in: .rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.hairline))
        .contentShape(.rect(cornerRadius: 20))
    }
}
