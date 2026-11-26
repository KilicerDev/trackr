import SwiftUI
import TrackrKit

/// Grouped rows: one rounded block per group, a check circle to close a
/// task right from the list.
struct TaskListView: View {
    let tasks: [API.Task]
    let grouping: Grouping
    var sort: TaskSort = .urgency
    let reload: () async -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide

    var body: some View {
        let buckets = Bucket.make(tasks, by: grouping,
                                  titles: GroupTitles(users: workspace.tasks.users, projectNames: workspace.projects.names),
                                  order: sort.order)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                    VStack(alignment: .leading, spacing: 8) {
                        GroupHeader(kind: bucket.kind, title: bucket.title, count: bucket.items.count) {
                            add(to: bucket.kind)
                        }
                        .padding(.horizontal, 12)

                        VStack(spacing: 0) {
                            ForEach(Array(bucket.items.enumerated()), id: \.element.id) { row, task in
                                TaskRow(task: task, isSelected: shell.selectedTaskID == task.id,
                                        showsStatus: grouping != .status)
                                    .overlay(alignment: .top) {
                                        if row > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 52) }
                                    }
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        .background(Palette.surface, in: .rect(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.hairline))
                        .clipShape(.rect(cornerRadius: 18))
                    }
                    .staggeredAppear(index)
                }
            }
            .padding(.horizontal, isWide ? 0 : 16)
            .padding(.bottom, isWide ? 24 : dockClearance + 12)
            .animation(Motion.respecting(Motion.snappy), value: tasks.map(\.id))
        }
        .scrollIndicators(.hidden)
        .refreshable { await reload() }
    }

    private func add(to kind: GroupKind) {
        var request = NewTaskRequest()
        if case .project(let key) = kind { request.projectKey = key }
        if case .taskStatus(let status) = kind { request.status = status }
        animate(Motion.panel) { shell.newTask = request }
    }
}

struct TaskRow: View {
    let task: API.Task
    let isSelected: Bool
    var showsStatus = true

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(\.isWide) private var isWide
    /// Ticked but not sent yet: the check plays before the row leaves.
    @State private var ticking = false

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggleDone) {
                CheckCircle(isOn: task.taskStatus == .done || ticking, size: 22)
                    .frame(width: 40, height: 40)
                    .contentShape(.rect)
            }
            .buttonStyle(.press)
            .sensoryFeedback(.success, trigger: task.taskStatus == .done) { _, done in done }
            .accessibilityLabel(task.taskStatus == .done ? "Wieder öffnen" : "Erledigt")

            Button(action: open) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(task.title)
                            .font(.geist(15.5, .medium))
                            .foregroundStyle(task.taskStatus.isClosed ? Palette.secondary : Palette.ink)
                            .strikethrough(task.taskStatus == .done, color: Palette.tertiary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 10) {
                            Text(task.key).font(.geist(12.5)).foregroundStyle(Palette.secondary).fixedSize()
                            TaskMeta(task: task)
                        }
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 8)
                    if isWide {
                        if task.overdueDays != nil { Pill(text: "Überfällig", tint: .danger, size: .small) }
                        if showsStatus { Pill(text: task.taskStatus.label, tint: task.taskStatus.tint, size: .small) }
                    } else if task.overdueDays != nil {
                        Circle().fill(Palette.danger).frame(width: 7, height: 7)
                    }
                    AvatarStack(users: (task.assignees ?? []).map { workspace.tasks.users[$0] }, size: 26, ring: Palette.surface,
                                limit: isWide ? 3 : 1)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.pressSoft)

            TimerButton(taskID: task.id, size: 30)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .background(isSelected ? Palette.lime.opacity(0.28) : .clear)
        .animation(Motion.snappy, value: isSelected)
    }

    private func open() {
        animate(Motion.panel) { shell.selectedTaskID = shell.selectedTaskID == task.id ? nil : task.id }
    }

    private func toggleDone() {
        let next: TaskStatus = task.taskStatus == .done ? .todo : .done
        if next == .done { ticking = true }
        Task {
            defer { ticking = false }
            if next == .done { try? await Task.sleep(for: .milliseconds(450)) }
            do {
                try await workspace.tasks.edit(task.id, TaskPatch(status: next)) { $0.status = next.rawValue }
            } catch {
                overlays.error(error)
            }
        }
    }
}
