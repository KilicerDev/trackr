//
//  The island: a pill in the middle of the top bar that fits its content.
//  Compact it shows one thing; a fresh notification slides in for a few
//  seconds; a tap grows it downward into a card (timer, notifications or
//  today). The page under it never moves — the open card floats in the
//  window's overlay layer, morphing out of the pill.
//

import SwiftUI
import TrackrKit

/// What the compact pill shows.
enum IslandMode: Equatable {
    case rest
    case event(API.Notification)
    case timer(String)
    case prompt(AutoStartPrompt)

    var key: String {
        switch self {
        case .rest: "rest"
        case .event(let n): "event-\(n.id)"
        case .timer(let id): "timer-\(id)"
        case .prompt(let p): "prompt-\(p.blockID)"
        }
    }
}

extension IslandModel {
    func mode(_ workspace: Workspace) -> IslandMode {
        if let prompt { return .prompt(prompt) }
        if let event { return .event(event) }
        if let running = workspace.timer.running { return .timer(running.taskID) }
        return .rest
    }
}

private enum IslandMetrics {
    static let height: CGFloat = 46
    static let radius: CGFloat = 23
}

// MARK: - Pill (in the top bar)

struct IslandPill: View {
    let namespace: Namespace.ID

    @Environment(IslandModel.self) private var island
    @Environment(Workspace.self) private var workspace
    @Environment(\.isWide) private var isWide

    var body: some View {
        let mode = island.mode(workspace)
        IslandHeader(mode: mode, compact: !isWide, isOpen: false)
            .padding(4)
            .frame(height: IslandMetrics.height)
            .background(Palette.fill, in: .rect(cornerRadius: IslandMetrics.radius))
            // The open card starts exactly on top of the pill, so the pill
            // swaps out instantly — no cross-fade, no second pill.
            .opacity(island.isOpen ? 0 : 1)
            .animation(nil, value: island.isOpen)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(rootSpace)) } action: { island.slot = $0 }
            .animation(Motion.respecting(Motion.pop), value: mode.key)
            .sensoryFeedback(.impact(weight: .light), trigger: mode.key)
    }
}

// MARK: - Header (pill content, also the open card's top row)

struct IslandHeader: View {
    let mode: IslandMode
    var compact = false
    var isOpen = false

    @Environment(IslandModel.self) private var island
    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays

    var body: some View {
        let progress = IslandFacts.progress(IslandFacts.today(workspace))
        HStack(spacing: 10) {
            switch mode {
            case .rest:
                Button { island.open(.today) } label: {
                    HStack(spacing: 10) {
                        ProgressChip(done: progress.done, total: progress.total, dark: true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(compact ? "heute" : "Aufgaben heute erledigt")
                                .font(.geist(13.5, .semibold)).foregroundStyle(Palette.ink)
                            if !compact {
                                Text(IslandFacts.longDate()).font(.geist(11.5)).foregroundStyle(Palette.secondary)
                            }
                        }
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.trailing, 8)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.pressSoft)
                .transition(.move(edge: .trailing).combined(with: .opacity))

            case .event(let notification):
                Button { island.open(.events) } label: {
                    HStack(spacing: 10) {
                        Avatar(user: notification.actorId.flatMap { workspace.inbox.actors[$0] }, size: 34)
                        twoLines(notification.title, notification.body ?? "")
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.pressSoft)
                .transition(.move(edge: .leading).combined(with: .opacity))
                separatorAndProgress(progress, dark: true)

            case .timer(let taskID):
                Button { island.open(.timer) } label: {
                    HStack(spacing: 10) {
                        TimerChip(taskID: taskID)
                        // Phones: the chip alone; the title doesn't fit beside it.
                        if !compact || isOpen {
                            let task = workspace.tasks.task(id: taskID)
                            twoLines(task?.title ?? "Timer läuft", timerSubtitle(task))
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.pressSoft)
                .transition(.move(edge: .leading).combined(with: .opacity))
                separatorAndProgress(progress, dark: false)

            case .prompt(let prompt):
                let task = workspace.tasks.task(id: prompt.taskID)
                HStack(spacing: 6) {
                    Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
                    Text(WeekFacts.clock(prompt.start)).font(.geist(13.5, .semibold)).monospacedDigit()
                }
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(Palette.limeInk)
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(Palette.lime, in: .capsule)
                twoLines("Jetzt geplant: \(task?.title ?? "Aufgabe")",
                         "\(task?.key ?? "") · \(Format.duration(minutes: prompt.duration))")
                Button("Starten") { island.acceptPrompt(workspace: workspace, overlays: overlays) }
                    .buttonStyle(IslandButtonStyle(dark: true))
                if !compact {
                    Button("Später") { island.postponePrompt() }
                        .buttonStyle(IslandButtonStyle(dark: false))
                }
            }
        }
        .frame(maxWidth: compact && !isOpen ? 260 : nil)
    }

    private func twoLines(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.geist(13.5, .semibold)).foregroundStyle(Palette.ink)
            if !subtitle.isEmpty {
                Text(subtitle).font(.geist(11.5)).foregroundStyle(Palette.secondary)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: compact ? 150 : 230, alignment: .leading)
        .fixedSize(horizontal: !compact, vertical: false)
    }

    @ViewBuilder
    private func separatorAndProgress(_ progress: (done: Int, total: Int), dark: Bool) -> some View {
        if !compact || isOpen {
            Rectangle().fill(Palette.cardBorder).frame(width: 1, height: 22)
            Button { island.open(.today) } label: {
                ProgressChip(done: progress.done, total: progress.total, dark: dark)
            }
            .buttonStyle(.press)
            .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    private func timerSubtitle(_ task: API.Task?) -> String {
        guard let task else { return "" }
        let tracked = task.trackedMinutes(timer: workspace.timer)
        if let estimate = task.estimate {
            return "\(task.key) · \(Format.duration(minutes: tracked)) von \(Format.duration(minutes: estimate))"
        }
        return task.key
    }
}

/// "2 / 5" — dark at rest, white next to a running timer.
struct ProgressChip: View {
    let done: Int
    let total: Int
    var dark = true

    var body: some View {
        Text("\(done) / \(total)")
            .font(.geist(13.5, .semibold))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(done)))
            .foregroundStyle(dark ? Palette.surface : Palette.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(dark ? Palette.ink : Palette.raised, in: .capsule)
            .animation(Motion.pop, value: done)
    }
}

/// Dark chip with a breathing green dot and the running time.
struct TimerChip: View {
    let taskID: String
    @Environment(Workspace.self) private var workspace
    @State private var pulse = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = workspace.timer.elapsed(for: taskID, now: context.date)
            HStack(spacing: 7) {
                Circle()
                    .fill(Palette.lime)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(Palette.lime.opacity(0.5), lineWidth: 3).scaleEffect(pulse ? 1.9 : 1).opacity(pulse ? 0 : 1))
                Text(seconds < 3600 ? Format.clock(seconds: seconds) : IslandFacts.chipClock(seconds))
                    .font(.geist(13.5, .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Palette.surface)
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(Palette.ink, in: .capsule)
        }
        .onAppear {
            withAnimation(Motion.respecting(.easeOut(duration: 1.4).repeatForever(autoreverses: false))) { pulse = true }
        }
    }
}

struct IslandButtonStyle: ButtonStyle {
    var dark: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.geist(13.5, .semibold))
            .foregroundStyle(dark ? Palette.surface : Palette.ink)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(dark ? Palette.ink : Palette.raised, in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(Motion.snappy, value: configuration.isPressed)
    }
}

// MARK: - Open card (in the window's overlay layer)

struct IslandLayer: View {
    let namespace: Namespace.ID

    @Environment(IslandModel.self) private var island
    @Environment(\.isWide) private var isWide
    @State private var cardHeight: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if let panel = island.panel {
                    let p = island.reveal
                    Color.black.opacity(0.06 * p)
                        .ignoresSafeArea()
                        .contentShape(.rect)
                        .onTapGesture { island.close() }

                    let slot = island.slot
                    let width = max(min(isWide ? 460 : geo.size.width - 24, geo.size.width - 24), slot.width)
                    // Centred under the pill (grows to both sides like the
                    // pill sits in the bar), nudged in to stay on screen.
                    let x = min(max(12, slot.midX - width / 2), geo.size.width - width - 12)
                    let pillX = slot.minX - x
                    let shownWidth = slot.width + (width - slot.width) * p
                    let shownHeight = slot.height + (max(cardHeight, slot.height) - slot.height) * p
                    let shape = RoundedRectangle(cornerRadius: 23 + 3 * p)

                    // The pill's row stays exactly where it was; only the
                    // background grows out of its outline — to both sides
                    // and down — and uncovers the rest of the card.
                    let windowX = pillX * (1 - p)
                    ZStack(alignment: .topLeading) {
                        shape
                            .fill(Palette.fill)
                            .frame(width: shownWidth, height: shownHeight)
                            .offset(x: windowX)
                            .shadow(color: .black.opacity(0.14 * p), radius: 30 * p, y: 14 * p)
                        IslandCard(panel: panel, headerX: pillX, headerWidth: slot.width)
                            .frame(width: width)
                            .fixedSize(horizontal: false, vertical: true) // natural height, not the window's
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                            .mask(alignment: .topLeading) {
                                shape.frame(width: shownWidth, height: shownHeight).offset(x: windowX)
                            }
                    }
                    .frame(width: width, alignment: .topLeading)
                    .offset(x: x, y: slot.minY)
                }
            }
        }
    }
}

struct IslandCard: View {
    let panel: IslandPanel
    /// Where the pill sits inside the card, so its row doesn't move.
    var headerX: CGFloat = 0
    var headerWidth: CGFloat?

    @Environment(IslandModel.self) private var island
    @Environment(Workspace.self) private var workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            IslandHeader(mode: headerMode, isOpen: true)
                .padding(4)
                .frame(width: headerWidth, height: 46, alignment: .leading)
                .padding(.leading, headerX)
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Palette.cardBorder).frame(height: 1).padding(.horizontal, 14)
            Group {
                switch panel {
                case .timer: IslandTimerPanel()
                case .events: IslandEventsPanel()
                case .today: IslandTodayPanel()
                }
            }
            .padding(14)
        }
    }

    /// The card's top row matches what it opened from.
    private var headerMode: IslandMode {
        switch panel {
        case .timer: workspace.timer.running.map { .timer($0.taskID) } ?? .rest
        case .events:
            // Opened from an event: keep it on top; from the bell: today.
            if case .event = island.mode(workspace) { island.mode(workspace) } else { .rest }
        case .today: .rest
        }
    }
}

// MARK: - Panels

/// 05 — big time, estimate track, Pause / Fertig / Wechseln.
struct IslandTimerPanel: View {
    @Environment(IslandModel.self) private var island
    @Environment(Workspace.self) private var workspace
    @Environment(OverlayCenter.self) private var overlays
    @State private var switchMenu = false

    var body: some View {
        if let running = workspace.timer.running, let task = workspace.tasks.task(id: running.taskID) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = Int(workspace.timer.elapsed(for: task.id, now: context.date))
                let tracked = task.trackedMinutes(timer: workspace.timer, now: context.date)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(String(format: "%d:%02d", seconds / 3600, (seconds % 3600) / 60))
                            .font(.geist(38, .semibold))
                            .tracking(-1)
                        Text(String(format: ":%02d", seconds % 60))
                            .font(.geist(17, .semibold))
                            .foregroundStyle(Palette.secondary)
                        Text("  seit \(WeekFacts.clock(WeekFacts.nowMinute(running.startedAt))) · \(workspace.projects.project(key: task.project)?.name ?? task.project)")
                            .font(.geist(13))
                            .foregroundStyle(Palette.secondary)
                            .lineLimit(1)
                    }
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(Palette.ink)

                    ProgressTrack(logged: Double(tracked), estimate: Double(task.estimate ?? 0))

                    HStack {
                        Text(task.estimate.map { "\(Format.duration(minutes: tracked)) von \(Format.duration(minutes: $0)) geschätzt" } ?? "\(Format.duration(minutes: tracked)) erfasst")
                        Spacer()
                        Text("heute \(Format.duration(minutes: IslandFacts.todayMinutes(task, workspace: workspace, now: context.date)))")
                    }
                    .font(.geist(12.5))
                    .foregroundStyle(Palette.secondary)

                    HStack(spacing: 8) {
                        Button("Pause") { stop(markDone: false) }.buttonStyle(IslandButtonStyle(dark: true))
                        Button("Fertig") { stop(markDone: true) }.buttonStyle(IslandButtonStyle(dark: false))
                        Button("Wechseln") { switchMenu = true }
                            .buttonStyle(IslandButtonStyle(dark: false))
                            .popup(isPresented: $switchMenu, width: 280) { switchList(current: task.id) }
                        Spacer(minLength: 6)
                        if let next = IslandFacts.nextBlock(workspace) {
                            Text("Nächster Block \(WeekFacts.clock(next.startMinute))")
                                .font(.geist(12.5))
                                .foregroundStyle(Palette.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        } else {
            Text("Kein Timer läuft.").font(.geist(14)).foregroundStyle(Palette.secondary)
        }
    }

    private func switchList(current: String) -> some View {
        let options = IslandFacts.today(workspace).map(\.task).filter { $0.id != current && !$0.taskStatus.isClosed }
        return PopupList(title: "Timer wechseln zu", options: options, isSelected: { _ in false }, label: \.title) { task in
            Circle().fill(Color(css: workspace.projects.project(key: task.project)?.color)).frame(width: 8, height: 8).frame(width: 18)
        } select: { task in
            switchMenu = false
            Task {
                do { try await workspace.timer.start(task.id) }
                catch { overlays.error(error) }
            }
        }
    }

    /// Pause logs the time; Fertig also closes the task.
    private func stop(markDone: Bool) {
        guard let taskID = workspace.timer.running?.taskID else { return }
        Task {
            do {
                let minutes = try await workspace.timer.stop()
                if markDone {
                    try await workspace.tasks.edit(taskID, TaskPatch(status: .done)) { $0.status = TaskStatus.done.rawValue }
                }
                island.close()
                overlays.toast(minutes > 0 ? "\(Format.duration(minutes: minutes)) erfasst\(markDone ? " · erledigt" : "")"
                                           : (markDone ? "Erledigt" : "Unter einer Minute – nichts erfasst"),
                               tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}

/// 06 — recent notifications, unread first-class; a row jumps to its item.
struct IslandEventsPanel: View {
    @Environment(IslandModel.self) private var island
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell

    var body: some View {
        let inbox = workspace.inbox
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(inbox.unreadCount > 0 ? "\(inbox.unreadCount) neu" : "Alles gelesen")
                    .font(.geist(13)).foregroundStyle(Palette.secondary)
                    .contentTransition(.numericText(value: Double(inbox.unreadCount)))
                Spacer()
                if inbox.unreadCount > 0 {
                    Button("Alle gelesen") { Task { await inbox.markAllRead() } }
                        .font(.geist(13, .medium))
                        .foregroundStyle(Palette.ink)
                        .buttonStyle(.press)
                }
            }
            if inbox.items.isEmpty {
                Text(inbox.state == .loading ? "Lädt…" : "Keine Benachrichtigungen.")
                    .font(.geist(14)).foregroundStyle(Palette.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            CappedHeight(max: 360) {
                FittingScroll {
                    VStack(spacing: 6) {
                        ForEach(Array(inbox.items.prefix(12).enumerated()), id: \.element.id) { index, item in
                            Button { open(item) } label: { row(item) }
                                .buttonStyle(.pressSoft)
                                .staggeredAppear(index)
                        }
                    }
                }
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: inbox.unreadCount)
        .task { if inbox.state == .idle { await inbox.load() } }
    }

    private func row(_ item: API.Notification) -> some View {
        HStack(spacing: 10) {
            Avatar(user: item.actorId.flatMap { workspace.inbox.actors[$0] }, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.geist(13.5, .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                if let body = item.body, !body.isEmpty {
                    Text(body).font(.geist(12)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Text(TicketFacts.relative(Timestamp.date(from: item.createdAt)) ?? "")
                .font(.geist(12)).foregroundStyle(Palette.secondary)
            Circle().fill(item.isUnread ? Palette.limeDeep : .clear).frame(width: 7, height: 7)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 54)
        .background(Palette.raised, in: .rect(cornerRadius: 14))
        .contentShape(.rect)
    }

    private func open(_ item: API.Notification) {
        Task { await workspace.inbox.markRead(item.id) }
        island.close()
        island.dismissEvent()
        switch (item.entityType, item.entityId) {
        case ("task", let id?):
            Task {
                if workspace.tasks.task(id: id) == nil { try? await workspace.tasks.refreshDetail(id: id) }
                shell.showTask(id)
            }
        case ("ticket", let id?):
            animate(Motion.panel) {
                shell.section = .tickets
                shell.selectedTicketID = id
            }
        case ("thread", _):
            shell.open(.chat)
        default:
            shell.open(.home)
        }
    }
}

/// 07 — today's tasks: done struck through, the running one lifted.
struct IslandTodayPanel: View {
    @Environment(IslandModel.self) private var island
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell

    var body: some View {
        let items = IslandFacts.today(workspace)
        let remaining = IslandFacts.remainingMinutes(workspace)
        let capacity = max(workspace.week.capacity.minutesPerDay, 1)
        let booked = workspace.week.bookedMinutes(on: Day.string(from: .now))
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("noch \(Format.duration(minutes: remaining)) geplant · \(Format.duration(minutes: capacity)) Kapazität")
                    .font(.geist(13)).foregroundStyle(Palette.secondary)
                Spacer()
                LoadRing(share: Double(booked) / Double(capacity))
            }
            if items.isEmpty {
                Text("Für heute ist nichts geplant – zieh Aufgaben in „Meine Woche“.")
                    .font(.geist(14)).foregroundStyle(Palette.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            }
            CappedHeight(max: 380) {
                FittingScroll {
                    VStack(spacing: 2) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            Button { open(item.task) } label: { row(item) }
                                .buttonStyle(.pressSoft)
                                .staggeredAppear(index)
                        }
                    }
                }
            }
        }
    }

    private func row(_ item: TodayItem) -> some View {
        let running = workspace.timer.isRunning(item.task.id)
        return HStack(spacing: 10) {
            Circle().fill(Color(css: workspace.projects.project(key: item.task.project)?.color)).frame(width: 7, height: 7)
            Text(item.task.title)
                .font(.geist(13.5, running ? .semibold : .medium))
                .foregroundStyle(item.isDone ? Palette.tertiary : Palette.ink)
                .strikethrough(item.isDone, color: Palette.tertiary)
                .lineLimit(1)
            Spacer(minLength: 6)
            Group {
                if item.isDone {
                    Text("erledigt")
                } else if running {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let seconds = workspace.timer.elapsed(for: item.task.id, now: context.date)
                        Text("läuft · \(seconds < 3600 ? Format.clock(seconds: seconds) : IslandFacts.chipClock(seconds))")
                            .monospacedDigit()
                    }
                } else if let start = item.start {
                    Text(WeekFacts.clock(start)).monospacedDigit()
                } else if item.task.overdueDays != nil {
                    Text("überfällig").foregroundStyle(Palette.danger)
                } else if item.task.due == Day.string(from: .now) {
                    Text("heute fällig")
                } else {
                    Text("eingeplant")
                }
            }
            .font(.geist(12.5))
            .foregroundStyle(Palette.secondary)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 38)
        .background(running ? Palette.raised : .clear, in: .rect(cornerRadius: 12))
        .contentShape(.rect)
    }

    private func open(_ task: API.Task) {
        island.close()
        shell.showTask(task.id)
    }
}

/// Today's load against capacity, as a ring with the percentage.
struct LoadRing: View {
    let share: Double

    var body: some View {
        ZStack {
            Circle().stroke(Palette.cardBorder, lineWidth: 3.5)
            Circle()
                .trim(from: 0, to: min(share, 1))
                .stroke(share > 1 ? Palette.overrun : Palette.limeDeep, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((share * 100).rounded()))")
                .font(.geist(11, .semibold))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
        }
        .frame(width: 32, height: 32)
        .animation(Motion.respecting(Motion.panel), value: share)
    }
}
