//
//  "Nicht eingeplant": my open tasks with no block this week (tab "Meine")
//  and the overdue ones (tab "Überfällig"). Long-press a card and drag it
//  onto the grid — it lands as long as what's left of its estimate. Tap
//  for "Einplanen" (next free time) or to open it.
//

import SwiftUI
import TrackrKit

struct UnplannedPanel: View {
    enum Layout { case column, row }

    let layout: Layout
    /// Day "Einplanen" fills.
    let targetDay: String

    @Environment(Workspace.self) private var workspace
    @State private var tab: Tab = .mine

    enum Tab: Hashable { case mine, overdue }

    var body: some View {
        let mine = candidates
        let overdue = mine.filter { $0.overdueDays != nil }
        let shown = tab == .mine ? mine : overdue
        let total = shown.reduce(0) { $0 + WeekFacts.defaultDuration(for: $1, timer: workspace.timer) }

        switch layout {
        case .column:
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Nicht eingeplant").font(.geist(17, .semibold)).foregroundStyle(Palette.ink)
                    Spacer()
                    Text("\(shown.count) · \(Format.duration(minutes: total))")
                        .font(.geist(13)).monospacedDigit().foregroundStyle(Palette.secondary)
                        .contentTransition(.numericText(value: Double(total)))
                }
                tabs(overdue: overdue.count)
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, task in
                            DraggableTask(task: task, targetDay: targetDay)
                                .staggeredAppear(index)
                                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        }
                        if shown.isEmpty { emptyText }
                    }
                    .padding(.vertical, 4)
                    .animation(Motion.respecting(Motion.snappy), value: shown.map(\.id))
                }
                .scrollIndicators(.hidden)
                hint
            }
            .padding(18)
            .background(Palette.raised, in: .rect(cornerRadius: Radius.board))
            .overlay(RoundedRectangle(cornerRadius: Radius.board).strokeBorder(Palette.hairline))

        case .row:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Nicht eingeplant").font(.geist(15, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                    Text("\(shown.count)").font(.geist(13)).monospacedDigit().foregroundStyle(Palette.secondary)
                    Spacer(minLength: 6)
                    tabs(overdue: overdue.count).frame(width: 180)
                }
                .padding(.horizontal, 16)
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(shown) { task in
                            DraggableTask(task: task, targetDay: targetDay)
                                .frame(width: 210)
                        }
                        if shown.isEmpty { emptyText.frame(width: 260) }
                    }
                    .padding(.horizontal, 16)
                    .animation(Motion.respecting(Motion.snappy), value: shown.map(\.id))
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tabs(overdue: Int) -> some View {
        HStack(spacing: 2) {
            tabButton(.mine, "Meine")
            tabButton(.overdue, overdue > 0 ? "Überfällig \(overdue)" : "Überfällig")
        }
        .padding(3)
        .background(Palette.fill, in: .capsule)
    }

    @Namespace private var namespace

    private func tabButton(_ value: Tab, _ title: String) -> some View {
        let isOn = tab == value
        return Button {
            animate(Motion.snappy) { tab = value }
        } label: {
            Text(title)
                .font(.geist(13.5, .medium))
                .foregroundStyle(isOn ? Palette.surface : Palette.secondary)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background {
                    if isOn { Capsule().fill(Palette.ink).matchedGeometryEffect(id: "tab", in: namespace) }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private var emptyText: some View {
        Text(tab == .mine ? "Alles eingeplant." : "Nichts überfällig.")
            .font(.geist(14))
            .foregroundStyle(Palette.tertiary)
            .frame(maxWidth: .infinity, minHeight: 60)
    }

    private var hint: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.draw").font(.system(size: 13)).foregroundStyle(Palette.tertiary)
            Text("Aufgabe in die Woche ziehen – die Länge entspricht der Schätzung, du kannst sie im Raster anpassen oder teilen.")
                .font(.geist(12.5))
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.cardBorder, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
    }

    /// My open tasks without a block in the shown week, due first.
    private var candidates: [API.Task] {
        guard let me = workspace.me?.user.id else { return [] }
        return workspace.tasks.tasks
            .filter { task in
                !task.taskStatus.isClosed
                    && (task.assignees ?? []).contains(me)
                    && !workspace.week.isScheduled(task.id)
            }
            .sorted { a, b in
                switch (a.due, b.due) {
                case let (x?, y?): x < y
                case (_?, nil): true
                case (nil, _?): false
                default: a.key.localizedStandardCompare(b.key) == .orderedAscending
                }
            }
    }
}

/// An unplanned card that can be dragged onto the grid.
struct DraggableTask: View {
    let task: API.Task
    let targetDay: String

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @Environment(WeekDrag.self) private var drag
    @State private var frame: CGRect = .zero
    @State private var lifted = false
    @State private var menu = false

    var body: some View {
        let duration = WeekFacts.defaultDuration(for: task, timer: workspace.timer)
        UnplannedCard(task: task)
            .opacity(isDragged ? 0.35 : 1)
            .scaleEffect(lifted ? 1.03 : 1)
            .animation(Motion.snappy, value: lifted)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(weekSpace)) } action: { frame = $0 }
            .contentShape(.rect(cornerRadius: 14))
            .onTapGesture { menu = true }
            .gesture(
                LongPressGesture(minimumDuration: 0.2)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(weekSpace)))
                    .onChanged { value in
                        guard case .second(true, let moving) = value else { return }
                        lifted = true
                        guard let moving else { return }
                        if drag.payload == nil {
                            drag.begin(.task(task, duration: duration), finger: moving.startLocation, cardFrame: frame)
                        }
                        drag.move(to: moving.location)
                    }
                    .onEnded { _ in
                        lifted = false
                        guard let (_, slot) = drag.finish(), let slot else { return }
                        plan(at: slot)
                    }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: lifted) { _, up in up }
            .popup(isPresented: $menu, width: 260) {
                VStack(alignment: .leading, spacing: 2) {
                    PopupHeader(title: "\(task.key) · \(Format.duration(minutes: duration))")
                    PopupRow(title: freeSlotTitle(duration: duration)) {
                        Image(systemName: "calendar.badge.plus").frame(width: 18)
                    } action: {
                        menu = false
                        planNextFree(duration: duration)
                    }
                    PopupRow(title: "Aufgabe öffnen") {
                        Image(systemName: "arrow.up.right.square").frame(width: 18)
                    } action: {
                        menu = false
                        animate(Motion.panel) { shell.selectedTaskID = task.id }
                    }
                }
                .padding(6)
            }
            .accessibilityHint("Lange drücken und ins Raster ziehen")
    }

    private var isDragged: Bool {
        if case .task(let dragged, _) = drag.payload { return dragged.id == task.id }
        return false
    }

    private var freeSlot: Int? {
        let isToday = targetDay == Day.string(from: .now)
        let earliest = isToday ? max(8 * 60, WeekFacts.nowMinute()) : 8 * 60
        return WeekLanes.freeSlot(on: targetDay, duration: WeekFacts.defaultDuration(for: task, timer: workspace.timer),
                                  blocks: workspace.week.blocks, earliest: earliest, latest: 19 * 60)
    }

    private func freeSlotTitle(duration: Int) -> String {
        guard let start = freeSlot else { return "Einplanen (\(WeekFacts.weekday(targetDay)) ist voll)" }
        return "Einplanen · \(WeekFacts.weekday(targetDay)) \(WeekFacts.timeRange(start, start + duration))"
    }

    private func planNextFree(duration: Int) {
        guard let start = freeSlot else {
            overlays.toast("\(WeekFacts.weekday(targetDay)) ist schon voll – zieh die Aufgabe ins Raster", tone: .info)
            return
        }
        plan(at: WeekSlot(date: targetDay, start: start, duration: duration))
    }

    private func plan(at slot: WeekSlot) {
        Task {
            do {
                try await workspace.week.create(NewScheduleBlock(
                    kind: .task, taskId: task.id, date: slot.date, startMinute: slot.start, durationMinutes: slot.duration
                ))
            } catch {
                overlays.error(error)
            }
        }
    }
}

/// Project bar, key, estimate, title, due.
struct UnplannedCard: View {
    let task: API.Task
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(Color(css: workspace.projects.project(key: task.project)?.color))
                .frame(width: 3.5)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    StatusGlyph(status: task.taskStatus)
                    Text(task.key).font(.geist(12)).foregroundStyle(Palette.secondary)
                    Spacer(minLength: 4)
                    if let estimate = task.estimate {
                        Text(Format.duration(minutes: estimate)).font(.geist(12.5, .semibold)).foregroundStyle(Palette.ink)
                    }
                }
                Text(task.title)
                    .font(.geist(14.5, .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(dueText)
                    .font(.geist(12))
                    .foregroundStyle(task.overdueDays != nil ? Palette.danger : Palette.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.raised)
        .clipShape(.rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.cardBorder))
    }

    private var dueText: String {
        guard let date = task.dueDate else { return "kein Datum" }
        let weekday = WeekFacts.weekday(task.due ?? "")
        return "fällig \(weekday) \(Format.day(date))"
    }
}
