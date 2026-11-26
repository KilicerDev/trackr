//
//  One project: breadcrumb, name, description, members, Teilen / + Aufgabe,
//  the tab bar (Übersicht · Aufgaben · Zeit · Notizen · Dateien ·
//  Einstellungen) and, on wide windows, the side column (running timer,
//  history, linked). Phones stack the side column under the overview.
//

import SwiftUI
import TrackrKit

enum ProjectTab: String, CaseIterable, Identifiable {
    case overview, tasks, time, notes, files, settings
    var id: Self { self }
}

struct ProjectScreen: View {
    let projectID: String

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide
    @State private var tab: ProjectTab = .overview
    @Namespace private var tabSpace

    private var store: ProjectDetailStore { workspace.projectDetails }
    private var workspaceData: API.ProjectWorkspace? { store.workspaces[projectID] }

    var body: some View {
        Group {
            if let data = workspaceData {
                content(data)
            } else {
                switch store.state(projectID) {
                case .failed(let message):
                    EmptyState(icon: "wifi.exclamationmark", title: "Projekt nicht geladen", message: message,
                               action: ("Erneut versuchen", { Task { await store.load(projectID) } }))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                default:
                    LoadingBoard().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .task { await store.load(projectID) }
    }

    private func content(_ data: API.ProjectWorkspace) -> some View {
        let tasks = store.tasks(of: projectID)
        return HStack(alignment: .top, spacing: 18) {
            if tab == .tasks {
                // The board scrolls its columns itself and fills the height
                // down to the window edge, like on Tasks and Tickets.
                VStack(alignment: .leading, spacing: 18) {
                    header(data)
                    tabBar(data, taskCount: tasks.count)
                    tabContent(data, tasks: tasks)
                        .frame(maxHeight: .infinity)
                }
                .padding(.horizontal, isWide ? 8 : 16)
                .padding(.bottom, isWide ? 24 : 0)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(data)
                        tabBar(data, taskCount: tasks.count)
                        tabContent(data, tasks: tasks)
                        if !isWide, tab == .overview {
                            ProjectSideColumn(projectID: projectID, data: data, tasks: tasks) { tab = $0 }
                        }
                    }
                    .padding(.horizontal, isWide ? 8 : 16)
                    .padding(.bottom, isWide ? 24 : dockClearance + 12)
                }
                .scrollIndicators(.hidden)
                .refreshable { await store.load(projectID) }
            }

            if isWide {
                ScrollView {
                    ProjectSideColumn(projectID: projectID, data: data, tasks: tasks) { tab = $0 }
                        .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .frame(width: 290)
                .padding(.trailing, 24)
            }
        }
    }

    // MARK: - Header

    private func header(_ data: API.ProjectWorkspace) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                animate(Motion.panel) {
                    shell.selectedTaskID = nil
                    shell.openProjectID = nil
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                    Text("Projekte")
                    Text("/").foregroundStyle(Palette.tertiary)
                    Circle().fill(Color(css: data.project.color)).frame(width: 8, height: 8)
                    Text(data.project.name).foregroundStyle(Palette.ink).lineLimit(1)
                }
                .font(.geist(13.5, .medium))
                .foregroundStyle(Palette.secondary)
            }
            .buttonStyle(.press)

            let titleRow = HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(data.project.name)
                        .font(.screenTitle)
                        .tracking(-0.8)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                    Text(subtitle(data))
                        .font(.geist(14.5))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(3)
                        .frame(maxWidth: 620, alignment: .leading)
                }
                Spacer(minLength: 12)
                if isWide { actions(data) }
            }
            titleRow
            if !isWide { actions(data) }
        }
    }

    private func subtitle(_ data: API.ProjectWorkspace) -> String {
        var parts = [data.project.key]
        if let org = data.project.orgName { parts.append(org) }
        parts.append(ProjectFacts.statusLabel(data.project.projectStatus))
        var line = parts.joined(separator: " · ")
        if let description = data.project.description, !description.isEmpty { line += ". " + description }
        return line
    }

    private func actions(_ data: API.ProjectWorkspace) -> some View {
        HStack(spacing: 10) {
            AvatarStack(users: data.members.map { data.users[$0.id] ?? API.DisplayUser(name: $0.name, color: "") },
                        size: 34, ring: Palette.canvas, limit: 4)
            Button {
                UIPasteboard.general.url = workspace.host.appending(path: "projects").appending(path: data.project.id)
                overlays.toast("Link kopiert", tone: .success)
            } label: {
                Label("Teilen", systemImage: "square.and.arrow.up")
                    .font(.geist(14.5, .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .background(Palette.fill, in: .capsule)
            }
            .buttonStyle(.press)
            .fixedSize()
            InkButton(title: "Aufgabe", leadingIcon: "plus", height: 44) {
                animate(Motion.panel) { shell.newTask = NewTaskRequest(projectKey: data.project.key) }
            }
            .fixedSize()
        }
    }

    // MARK: - Tabs

    private func tabs(_ data: API.ProjectWorkspace) -> [ProjectTab] {
        ProjectTab.allCases.filter { tab in
            switch tab {
            case .notes: data.permissions.isTeam
            case .settings: data.permissions.canEdit || data.permissions.canManageMembers
            default: true
            }
        }
    }

    private func tabBar(_ data: API.ProjectWorkspace, taskCount: Int) -> some View {
        let total = data.time.total
        return ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(tabs(data)) { item in
                    let isOn = tab == item
                    Button {
                        animate(Motion.snappy) { tab = item }
                    } label: {
                        HStack(spacing: 6) {
                            Text(title(item)).font(.geist(14.5, isOn ? .semibold : .medium))
                            switch item {
                            case .tasks: Text("\(taskCount)").font(.geist(12.5)).foregroundStyle(Palette.secondary)
                            case .time: Text(Format.duration(minutes: total)).font(.geist(12.5)).foregroundStyle(Palette.secondary)
                            case .notes: Text("\(data.meetings.count)").font(.geist(12.5)).foregroundStyle(Palette.secondary)
                            case .files: Text("\(data.fileCount)").font(.geist(12.5)).foregroundStyle(Palette.secondary)
                            default: EmptyView()
                            }
                        }
                        .foregroundStyle(isOn ? Palette.ink : Palette.inkSoft)
                        .padding(.horizontal, 14)
                        .frame(height: 48)
                        .overlay(alignment: .bottom) {
                            if isOn {
                                Capsule().fill(Palette.ink).frame(height: 2.5)
                                    .matchedGeometryEffect(id: "tab", in: tabSpace)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
        }
        .scrollIndicators(.hidden)
        .background(Palette.band, in: .rect(cornerRadius: 20))
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func title(_ tab: ProjectTab) -> String {
        switch tab {
        case .overview: "Übersicht"
        case .tasks: "Aufgaben"
        case .time: "Zeit"
        case .notes: "Notizen"
        case .files: "Dateien"
        case .settings: "Einstellungen"
        }
    }

    @ViewBuilder
    private func tabContent(_ data: API.ProjectWorkspace, tasks: [API.Task]) -> some View {
        Group {
            switch tab {
            case .overview: ProjectOverviewTab(data: data, tasks: tasks) { tab = $0 }
            case .tasks: ProjectTasksTab(data: data, tasks: tasks)
            case .time: ProjectTimeTab(projectID: projectID, data: data, tasks: tasks)
            case .notes: ProjectNotesTab(data: data, tasks: tasks)
            case .files: ProjectFilesTab(projectID: projectID, data: data, tasks: tasks)
            case .settings: ProjectSettingsTab(projectID: projectID, data: data)
            }
        }
        .id(tab)
        .transition(.opacity.combined(with: .offset(y: 6)))
    }
}

// MARK: - Side column

/// "Läuft in diesem Projekt", Aktivität, Verknüpft.
struct ProjectSideColumn: View {
    let projectID: String
    let data: API.ProjectWorkspace
    let tasks: [API.Task]
    let showTab: (ProjectTab) -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @State private var showsAllActivity = false

    var body: some View {
        VStack(spacing: 14) {
            if let running = workspace.timer.running, let task = tasks.first(where: { $0.id == running.taskID }) {
                runningCard(task)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
            activity
            linked
        }
        .animation(Motion.respecting(Motion.snappy), value: workspace.timer.running?.taskID)
        .task { try? await workspace.projectDetails.loadActivity(projectID) }
    }

    private func runningCard(_ task: API.Task) -> some View {
        Button {
            animate(Motion.panel) { shell.selectedTaskID = task.id }
        } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = Int(workspace.timer.elapsed(for: task.id, now: context.date))
                let tracked = task.trackedMinutes(timer: workspace.timer, now: context.date)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Circle().fill(Palette.lime).frame(width: 8, height: 8)
                        Text("Läuft in diesem Projekt").font(.geist(13, .medium)).foregroundStyle(Palette.surface.opacity(0.85))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(String(format: "%d:%02d", seconds / 3600, (seconds % 3600) / 60))
                            .font(.geist(34, .semibold)).tracking(-1)
                        Text(String(format: ":%02d", seconds % 60)).font(.geist(15, .semibold)).foregroundStyle(Palette.surface.opacity(0.6))
                    }
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Palette.surface)
                    Text(task.title).font(.geist(15, .semibold)).foregroundStyle(Palette.surface).lineLimit(1)
                    Text(task.estimate.map { "\(task.key) · \(Format.duration(minutes: tracked)) von \(Format.duration(minutes: $0))" } ?? task.key)
                        .font(.geist(12.5)).foregroundStyle(Palette.surface.opacity(0.6))
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.ink, in: .rect(cornerRadius: 20))
            }
        }
        .buttonStyle(.pressSoft)
    }

    private var activity: some View {
        let items = workspace.projectDetails.activity[projectID] ?? []
        let shown = showsAllActivity ? Array(items.prefix(30)) : Array(items.prefix(4))
        return VStack(spacing: 0) {
            if items.isEmpty {
                Text("Noch keine Aktivität.").font(.geist(13.5)).foregroundStyle(Palette.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 10) {
                    Avatar(user: item.actor?.id.flatMap { data.users[$0] } ?? item.actor?.name.map { API.DisplayUser(name: $0, color: "") }, size: 26)
                    // Date under the text so the line gets the full width.
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.text).font(.geist(13.5)).foregroundStyle(Palette.ink).lineLimit(2)
                        Text(TicketFacts.relative(Timestamp.date(from: item.createdAt)) ?? "")
                            .font(.geist(11.5)).foregroundStyle(Palette.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 16)
                .frame(minHeight: 46)
                .overlay(alignment: .top) {
                    if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 16) }
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, 4)
        .projectCard("Aktivität") {
            if items.count > 4 {
                CardLink(title: showsAllActivity ? "Weniger" : "Alles") {
                    animate(Motion.snappy) { showsAllActivity.toggle() }
                }
            }
        }
    }

    private var linked: some View {
        VStack(spacing: 0) {
            if let org = data.project.orgName {
                linkRow(icon: "building.2", title: org, subtitle: "Organisation")
            }
            if data.permissions.isTeam, !data.meetings.isEmpty {
                Button { showTab(.notes) } label: {
                    linkRow(icon: "doc.text", title: "Meeting-Notizen",
                            subtitle: Format.count(data.meetings.count, "Notiz", "Notizen"))
                }
                .buttonStyle(.pressSoft)
            }
            Button { showTab(.files) } label: {
                linkRow(icon: "paperclip", title: "Dateien", subtitle: Format.count(data.fileCount, "Datei", "Dateien"))
            }
            .buttonStyle(.pressSoft)
        }
        .padding(.vertical, 4)
        .projectCard("Verknüpft")
    }

    private func linkRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.geist(14, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                Text(subtitle).font(.geist(12)).foregroundStyle(Palette.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
        .contentShape(.rect)
    }
}
