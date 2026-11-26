import SwiftUI
import TrackrKit

/// The task board: columns by project/status/priority/person.
struct TaskBoard: View {
    let tasks: [API.Task]
    let grouping: Grouping
    var sort: TaskSort = .urgency
    let reload: () async -> Void

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell

    var body: some View {
        Board(
            buckets: Bucket.make(tasks, by: grouping,
                                 titles: GroupTitles(users: workspace.tasks.users, projectNames: workspace.projects.names),
                                 order: sort.order),
            reload: reload,
            addTitle: "Aufgabe hinzufügen",
            add: addTask,
            isSelected: { shell.selectedTaskID == $0.id },
            select: { task in
                animate(Motion.panel) { shell.selectedTaskID = shell.selectedTaskID == task.id ? nil : task.id }
            }
        ) { task, isSelected in
            TaskCard(task: task, isSelected: isSelected, showsStatus: grouping != .status)
        }
    }

    private func addTask(_ kind: GroupKind) {
        var request = NewTaskRequest()
        switch kind {
        case .project(let key): request.projectKey = key
        case .taskStatus(let status): request.status = status
        default: break
        }
        animate(Motion.panel) { shell.newTask = request }
    }
}

/// Columns side by side in one rounded container. Phones page through the
/// columns with the next one peeking in. Shared by tasks and tickets.
struct Board<Item: BoardItem, Card: View>: View {
    let buckets: [Bucket<Item>]
    let reload: () async -> Void
    let addTitle: String
    /// "+" in a column header and under its cards; nil hides both.
    var add: ((GroupKind) -> Void)?
    let isSelected: (Item) -> Bool
    let select: (Item) -> Void
    @ViewBuilder let card: (Item, Bool) -> Card

    @Environment(\.isWide) private var isWide

    var body: some View {
        GeometryReader { geo in
            let columnWidth = isWide ? 352 : max(280, geo.size.width - 56)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: isWide ? 0 : 12) {
                    ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                        column(bucket)
                            .frame(width: columnWidth)
                            .frame(maxHeight: .infinity)
                            .background(isWide ? .clear : Palette.surface, in: .rect(cornerRadius: Radius.board))
                            .overlay {
                                if !isWide { RoundedRectangle(cornerRadius: Radius.board).strokeBorder(Palette.hairline) }
                            }
                            .clipShape(.rect(cornerRadius: isWide ? 0 : Radius.board))
                            .overlay(alignment: .trailing) {
                                if isWide { Rectangle().fill(Palette.hairline).frame(width: 1) }
                            }
                            .staggeredAppear(index)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, isWide ? 0 : 16)
                .frame(height: geo.size.height)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled(!isWide)
            .background {
                if isWide {
                    // The board container with the header band running
                    // across all columns.
                    VStack(spacing: 0) {
                        Palette.band.frame(height: boardHeaderHeight)
                        Palette.surface
                    }
                }
            }
            .clipShape(.rect(cornerRadius: isWide ? Radius.board : 0))
            .overlay {
                if isWide { RoundedRectangle(cornerRadius: Radius.board).strokeBorder(Palette.hairline) }
            }
            .animation(Motion.respecting(Motion.snappy), value: buckets.map(\.id))
        }
        .padding(.bottom, isWide ? 0 : dockClearance)
    }

    private func column(_ bucket: Bucket<Item>) -> some View {
        VStack(spacing: 0) {
            GroupHeader(kind: bucket.kind, title: bucket.title, count: bucket.items.count,
                        add: add.map { add in { add(bucket.kind) } })
                .padding(.horizontal, 20)
                .frame(height: boardHeaderHeight)
                .background(isWide ? .clear : Palette.band)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(Array(bucket.items.enumerated()), id: \.element.id) { index, item in
                        Button { select(item) } label: {
                            card(item, isSelected(item))
                        }
                        .buttonStyle(.pressSoft)
                        .staggeredAppear(index)
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.94).combined(with: .opacity),
                            removal: .opacity.combined(with: .scale(scale: 0.96))
                        ))
                    }

                    if let add {
                        Button { add(bucket.kind) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "plus").font(.system(size: 13, weight: .medium))
                                Text(addTitle).font(.geist(15))
                            }
                            .foregroundStyle(Palette.inkSoft)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.press)
                    }
                }
                .padding(12)
                .animation(Motion.respecting(Motion.snappy), value: bucket.items.map(\.id))
            }
            .scrollIndicators(.hidden)
            .refreshable { await reload() }
        }
    }
}

/// Height of a board column's header band.
let boardHeaderHeight: CGFloat = 56

/// Dot (or avatar), title, count, "+".
struct GroupHeader: View {
    let kind: GroupKind
    let title: String
    let count: Int
    var add: (() -> Void)?

    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 10) {
            marker
            Text(title)
                .font(.geist(15.5, .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Text("\(count)")
                .font(.geist(14))
                .monospacedDigit()
                .foregroundStyle(Palette.secondary)
                .contentTransition(.numericText(value: Double(count)))
                .animation(Motion.snappy, value: count)
            Spacer(minLength: 8)
            if let add {
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(.circle)
                }
                .buttonStyle(.press)
                .accessibilityLabel("In \(title) hinzufügen")
            }
        }
    }

    @ViewBuilder
    private var marker: some View {
        switch kind {
        case .project(let key):
            Circle().fill(Color(css: workspace.projects.project(key: key)?.color)).frame(width: 9, height: 9)
        case .organization(let id):
            Circle().fill(Color(css: workspace.tickets.organizationColors[id])).frame(width: 9, height: 9)
        case .taskStatus(let status):
            Circle().fill(status.tint.dot ?? status.color).frame(width: 9, height: 9)
        case .ticketStatus(let status):
            Circle().fill(status.tint.dot ?? status.color).frame(width: 9, height: 9)
        case .category(let category):
            Image(systemName: category.icon).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
        case .priority(let priority):
            PriorityBars(priority: priority)
        case .assignee(let id):
            Avatar(user: id.flatMap { workspace.tasks.users[$0] ?? workspace.tickets.users[$0] }, size: 22)
        default:
            Circle().fill(Palette.tertiary).frame(width: 9, height: 9)
        }
    }
}

/// Signal-style bars, lit up to the priority.
struct PriorityBars: View {
    let priority: TaskPriority

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(1 ... 3, id: \.self) { bar in
                RoundedRectangle(cornerRadius: 1)
                    .fill(min(priority.bars, 3) >= bar ? barColor : Palette.tertiary.opacity(0.45))
                    .frame(width: 3, height: CGFloat(3 + bar * 3))
            }
        }
        .frame(height: 12, alignment: .bottom)
        .accessibilityLabel(priority.label)
    }

    private var barColor: Color {
        switch priority {
        case .urgent, .high: Palette.danger
        case .medium: Color(hex: 0xE5A93C)
        default: Palette.inkSoft
        }
    }
}
