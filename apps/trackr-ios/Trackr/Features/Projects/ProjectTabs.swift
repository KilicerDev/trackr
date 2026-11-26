import SwiftUI
import TrackrKit

// MARK: - Übersicht

struct ProjectOverviewTab: View {
    let data: API.ProjectWorkspace
    let tasks: [API.Task]
    let showTab: (ProjectTab) -> Void

    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide

    var body: some View {
        let progress = ProjectFacts.progress(tasks)
        VStack(spacing: 14) {
            stats(progress)
            if isWide {
                HStack(alignment: .top, spacing: 14) {
                    TimeByPersonCard(data: data) { showTab(.time) }
                    openTasks(progress)
                }
            } else {
                openTasks(progress)
                TimeByPersonCard(data: data) { showTab(.time) }
            }
        }
    }

    private func stats(_ p: ProjectFacts.Progress) -> some View {
        let total = data.time.total
        let thisWeek = data.time.byWeek.last?.minutes ?? 0
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: isWide ? 4 : 2)
        return VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 0) {
                stat("Fortschritt", "\(p.percent) %", "\(p.done) von \(p.total) Aufgaben")
                stat("Offen", "\(p.open)", "\(p.inProgress) in Arbeit")
                stat("Überfällig", "\(p.overdue)",
                     p.overdue > 0 ? "seit \(Format.count(p.overdueDays, "Tag", "Tagen"))" : "alles im Plan",
                     tone: p.overdue > 0 ? Palette.danger : Palette.ink)
                stat("Zeit", Format.duration(minutes: total), "\(Format.duration(minutes: thisWeek)) diese Woche")
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.fillPressed)
                        Capsule().fill(Color(css: data.project.color)).frame(width: geo.size.width * p.share)
                    }
                }
                .frame(height: 8)
                HStack {
                    Text("\(p.done) von \(p.total) Aufgaben erledigt")
                    Spacer()
                    if p.overdue > 0 {
                        Text("\(p.overdue) überfällig").foregroundStyle(Palette.danger)
                    }
                }
                .font(.geist(12.5))
                .foregroundStyle(Palette.secondary)
            }
            .padding(18)
        }
        .background(Palette.raised, in: .rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.hairline))
        .animation(Motion.respecting(Motion.panel), value: p.share)
    }

    private func stat(_ title: String, _ value: String, _ detail: String, tone: Color = Palette.ink) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.geist(13)).foregroundStyle(Palette.secondary)
            Text(value).font(.geist(28, .semibold)).tracking(-0.6).foregroundStyle(tone)
                .contentTransition(.numericText())
            Text(detail).font(.geist(12.5)).foregroundStyle(Palette.secondary).lineLimit(1)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .trailing) { Rectangle().fill(Palette.hairline).frame(width: 1) }
    }

    private func openTasks(_ p: ProjectFacts.Progress) -> some View {
        let open = ProjectFacts.openTasks(tasks)
        return VStack(spacing: 0) {
            if open.isEmpty {
                Text("Keine offenen Aufgaben.").font(.geist(14)).foregroundStyle(Palette.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
            ForEach(Array(open.prefix(5).enumerated()), id: \.element.id) { index, task in
                ProjectTaskRow(task: task, users: data.users)
                    .overlay(alignment: .top) {
                        if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 18) }
                    }
            }
        }
        .padding(.vertical, 4)
        .projectCard("Offene Aufgaben") {
            CardLink(title: "Alle \(tasks.count)") { showTab(.tasks) }
        }
    }
}

/// Glyph, title, status pill, due, assignee — opens the task panel.
struct ProjectTaskRow: View {
    let task: API.Task
    let users: [String: API.DisplayUser]

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide

    var body: some View {
        Button {
            animate(Motion.panel) { shell.selectedTaskID = shell.selectedTaskID == task.id ? nil : task.id }
        } label: {
            HStack(spacing: 12) {
                StatusGlyph(status: task.taskStatus)
                Text(task.title).font(.geist(14.5, .medium)).foregroundStyle(Palette.ink).lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                // Phones: the due line says it all; pills only when there's room.
                if isWide {
                    if task.overdueDays != nil {
                        Pill(text: "Überfällig", tint: .danger, size: .small)
                    } else {
                        Pill(text: task.taskStatus.label, tint: task.taskStatus.tint, size: .small)
                    }
                }
                Text(dueText)
                    .font(.geist(12.5))
                    .foregroundStyle(task.overdueDays != nil ? Palette.danger : Palette.secondary)
                    .lineLimit(1)
                    .fixedSize()
                AvatarStack(users: (task.assignees ?? []).map { users[$0] ?? workspace.tasks.users[$0] }, size: 26,
                            ring: Palette.raised, limit: 1)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .background(shell.selectedTaskID == task.id ? Palette.lime.opacity(0.25) : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
    }

    private var dueText: String {
        if let days = task.overdueDays { return "seit \(Format.count(days, "Tag", "Tagen"))" }
        guard let due = task.due else { return "kein Datum" }
        return "\(WeekFacts.weekday(due)) \(Format.day(due) ?? "")"
    }
}

/// Bars per person against the busiest one.
struct TimeByPersonCard: View {
    let data: API.ProjectWorkspace
    var showsLink = true
    let openTime: () -> Void

    var body: some View {
        let rows = data.time.byUser
        let top = max(rows.map(\.minutes).max() ?? 1, 1)
        let total = data.time.total
        VStack(spacing: 0) {
            if rows.isEmpty {
                Text("Noch keine Zeit erfasst.").font(.geist(14)).foregroundStyle(Palette.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
            ForEach(Array(rows.enumerated()), id: \.element.userId) { index, row in
                let user = data.users[row.userId]
                HStack(spacing: 12) {
                    Avatar(user: user, size: 28)
                    Text(user?.name.split(separator: " ").first.map(String.init) ?? "Unbekannt")
                        .font(.geist(14.5, .medium)).foregroundStyle(Palette.ink)
                        .frame(width: 90, alignment: .leading).lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.fillPressed)
                            Capsule().fill(Color(css: data.project.color))
                                .frame(width: geo.size.width * CGFloat(row.minutes) / CGFloat(top))
                        }
                    }
                    .frame(height: 7)
                    Text(Format.duration(minutes: row.minutes))
                        .font(.geist(13.5)).monospacedDigit().foregroundStyle(Palette.inkSoft)
                        .frame(width: 70, alignment: .trailing)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 48)
                .overlay(alignment: .top) {
                    if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 18) }
                }
                .staggeredAppear(index)
            }
            if showsLink {
                HStack {
                    Text("Diese Woche \(Format.duration(minutes: data.time.byWeek.last?.minutes ?? 0))")
                        .font(.geist(13)).foregroundStyle(Palette.secondary)
                    Spacer()
                    CardLink(title: "Zeit-Tab", action: openTime)
                }
                .padding(.horizontal, 18)
                .frame(minHeight: 46)
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 18) }
            }
        }
        .padding(.vertical, 4)
        .projectCard(showsLink ? "Zeit nach Person" : "Nach Person") {
            Text("\(Format.duration(minutes: total)) gesamt").font(.geist(13)).foregroundStyle(Palette.secondary)
        }
    }
}

// MARK: - Aufgaben

struct ProjectTasksTab: View {
    let data: API.ProjectWorkspace
    let tasks: [API.Task]

    @Environment(Workspace.self) private var workspace

    /// The project's flow left to right, as in the design: Todo, In
    /// Progress, In Review, Done — the rest (backlog, paused) after.
    private var columns: [Bucket<API.Task>] {
        let order: [TaskStatus] = [.todo, .inProgress, .inReview, .done, .backlog, .paused]
        return Bucket.make(tasks.filter { $0.taskStatus != .cancelled }, by: .status).sorted { a, b in
            func rank(_ kind: GroupKind) -> Int {
                if case .taskStatus(let s) = kind { return order.firstIndex(of: s) ?? order.count }
                return order.count
            }
            return rank(a.kind) < rank(b.kind)
        }
    }

    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide

    var body: some View {
        Board(
            buckets: columns,
            reload: { await workspace.projectDetails.load(data.project.id) },
            addTitle: "Aufgabe hinzufügen",
            add: { kind in
                var request = NewTaskRequest(projectKey: data.project.key)
                if case .taskStatus(let status) = kind { request.status = status }
                animate(Motion.panel) { shell.newTask = request }
            },
            isSelected: { shell.selectedTaskID == $0.id },
            select: { task in
                animate(Motion.panel) { shell.selectedTaskID = shell.selectedTaskID == task.id ? nil : task.id }
            }
        ) { task, isSelected in
            TaskCard(task: task, isSelected: isSelected, showsStatus: false)
        }
        .padding(.horizontal, isWide ? 0 : -16)
    }
}

// MARK: - Zeit

struct ProjectTimeTab: View {
    let projectID: String
    let data: API.ProjectWorkspace
    let tasks: [API.Task]

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(\.isWide) private var isWide
    @State private var filter: EntryFilter = .all

    enum EntryFilter: Hashable { case all, mine, week }

    var body: some View {
        VStack(spacing: 14) {
            if isWide {
                HStack(alignment: .top, spacing: 14) {
                    weekChart.frame(maxWidth: .infinity)
                    TimeByPersonCard(data: data, showsLink: false) {}
                        .frame(maxWidth: 380)
                }
            } else {
                weekChart
                TimeByPersonCard(data: data, showsLink: false) {}
            }
            entries
        }
    }

    private var weekChart: some View {
        let weeks = data.time.byWeek
        let top = max(weeks.map(\.minutes).max() ?? 1, 1)
        let total = data.time.total
        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(Array(weeks.enumerated()), id: \.element.week) { index, week in
                let isNow = index == weeks.count - 1
                VStack(spacing: 6) {
                    Text(week.minutes > 0 ? ProjectFacts.hours(week.minutes) : "")
                        .font(.geist(11.5, .medium)).foregroundStyle(Palette.inkSoft)
                    RoundedRectangle(cornerRadius: 7)
                        .fill(isNow ? Palette.lime : Color(css: data.project.color).opacity(0.8))
                        .frame(height: max(4, 120 * CGFloat(week.minutes) / CGFloat(top)))
                        .opacity(week.minutes > 0 ? 1 : 0.25)
                    Text(ProjectFacts.weekLabel(week.week))
                        .font(.geist(11.5, isNow ? .semibold : .regular))
                        .foregroundStyle(isNow ? Palette.ink : Palette.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .staggeredAppear(index)
            }
        }
        .frame(height: 180, alignment: .bottom)
        .padding(18)
        .projectCard("Zeit pro Woche") {
            Text(assumedNote(total)).font(.geist(13)).foregroundStyle(Palette.secondary)
        }
    }

    /// "31h gesamt · davon 4h angenommen".
    private func assumedNote(_ total: Int) -> String {
        let assumed = data.time.assumedMinutes ?? 0
        return assumed > 0 ? "\(Format.duration(minutes: total)) gesamt · \(Format.duration(minutes: assumed)) angenommen"
                           : "\(Format.duration(minutes: total)) gesamt"
    }

    private var entries: some View {
        let me = workspace.me?.user.id
        let monday = data.time.byWeek.last?.week ?? ""
        let all = data.time.entries
        let shown = all.filter { entry in
            switch filter {
            case .all: true
            case .mine: entry.userId == me
            case .week: entry.date >= monday
            }
        }
        let thisWeek = all.filter { $0.date >= monday }.reduce(0) { $0 + $1.minutes }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                chip(.all, "Alle")
                chip(.mine, "Meine")
                chip(.week, "Diese Woche")
                Spacer(minLength: 8)
                InkButton(title: "Zeit buchen", leadingIcon: "plus", height: 38) {
                    animate(Motion.panel) { shell.logTime = LogTimeRequest(projectID: projectID) }
                }
            }
            .padding(14)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            if shown.isEmpty {
                Text("Keine Einträge.").font(.geist(14)).foregroundStyle(Palette.tertiary).padding(18)
            }
            ForEach(Array(shown.prefix(60).enumerated()), id: \.element.id) { index, entry in
                entryRow(entry)
                    .overlay(alignment: .top) {
                        if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, 18) }
                    }
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: filter)
        .projectCard("Einträge") {
            Text("diese Woche \(Format.duration(minutes: thisWeek))").font(.geist(13)).foregroundStyle(Palette.secondary)
        }
    }

    private func chip(_ value: EntryFilter, _ title: String) -> some View {
        let isOn = filter == value
        return Button {
            animate(Motion.snappy) { filter = value }
        } label: {
            Text(title)
                .font(.geist(13.5, .medium))
                .foregroundStyle(isOn ? Palette.surface : Palette.inkSoft)
                .padding(.horizontal, 13)
                .frame(height: 34)
                .background(isOn ? Palette.ink : Palette.fill, in: .capsule)
        }
        .buttonStyle(.press)
    }

    private func entryRow(_ entry: API.ProjectWorkspace.TimeEntry) -> some View {
        let task = tasks.first { $0.id == entry.taskId }
        return Button {
            if let task { animate(Motion.panel) { shell.selectedTaskID = task.id } }
        } label: {
            HStack(spacing: 14) {
                Text("\(WeekFacts.weekday(entry.date)) \(Format.day(entry.date) ?? "")")
                    .font(.geist(13)).foregroundStyle(Palette.secondary)
                    .frame(width: isWide ? 96 : 76, alignment: .leading)
                Avatar(user: entry.userId.flatMap { data.users[$0] }, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(task?.title ?? "Aufgabe").font(.geist(14.5, .medium)).foregroundStyle(Palette.ink).lineLimit(1)
                    if entry.isAssumed {
                        Text("Erledigt · Schätzung angenommen").font(.geist(12.5)).foregroundStyle(Palette.secondary).lineLimit(1)
                    } else if let note = entry.note, !note.isEmpty {
                        // The server writes its auto note in its own locale.
                        Text(note == "Estimate logged on completion" ? "Schätzung beim Erledigen erfasst" : note)
                            .font(.geist(12.5)).foregroundStyle(Palette.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(Format.duration(minutes: entry.minutes))
                    .font(.geist(14.5, .semibold)).monospacedDigit()
                    .foregroundStyle(entry.isAssumed ? Palette.secondary : Palette.ink)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 54)
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
    }
}
