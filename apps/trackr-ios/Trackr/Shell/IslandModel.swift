//
//  The island's brain: what the pill shows right now, which card is open,
//  the "a planned block starts" prompt and its 2-minute auto-start, and
//  the facts about today it prints.
//
//  What the pill shows, most important first:
//    prompt (a block starts) › event (a fresh notification, 5 s) ›
//    running timer › rest (today's progress)
//

import SwiftUI
import TrackrKit

/// The card the island opens into.
enum IslandPanel: Equatable {
    case timer, events, today
}

/// "Jetzt geplant: …" — a task block just began and no timer runs for it.
struct AutoStartPrompt: Equatable {
    let blockID: String
    let taskID: String
    let start: Int
    let duration: Int
    /// Starts by itself at this moment unless answered.
    let deadline: Date
}

@Observable @MainActor
final class IslandModel {
    var panel: IslandPanel?
    private(set) var event: API.Notification?
    private(set) var prompt: AutoStartPrompt?
    /// The pill's frame in `rootSpace`; the open card grows from it.
    var slot: CGRect = .zero

    @ObservationIgnored private var dismissed: Set<String> = []
    @ObservationIgnored private var eventTask: Task<Void, Never>?

    /// 0 = the card is exactly the pill, 1 = fully open. The card stays
    /// mounted while this runs back to 0, then `panel` clears.
    private(set) var reveal: CGFloat = 0

    var isOpen: Bool { panel != nil }

    func open(_ panel: IslandPanel) {
        if self.panel == panel { return close() }
        if self.panel != nil {
            // Already open: swap the content in place.
            animate(Motion.snappy) { self.panel = panel }
            return
        }
        self.panel = panel
        reveal = 0
        Task { @MainActor in
            // One frame at pill size first, then grow.
            animate(Motion.respecting(Motion.panel)) { self.reveal = 1 }
        }
    }

    func close() {
        guard panel != nil else { return }
        withAnimation(Motion.respecting(.spring(response: 0.34, dampingFraction: 0.9)), completionCriteria: .logicallyComplete) {
            reveal = 0
        } completion: {
            if self.reveal == 0 { self.panel = nil }
        }
    }

    /// Slides a notification in for five seconds.
    func show(_ notification: API.Notification) {
        animate(Motion.pop) { event = notification }
        eventTask?.cancel()
        eventTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            animate(Motion.pop) { if self.event?.id == notification.id { self.event = nil } }
        }
    }

    func dismissEvent() {
        animate(Motion.pop) { event = nil }
    }

    // MARK: - Auto-start

    /// Called every few seconds: raises the prompt when a task block of
    /// today begins, and starts the timer when the prompt runs out.
    func tick(workspace: Workspace, overlays: OverlayCenter) {
        let today = Day.string(from: .now)
        let now = WeekFacts.nowMinute()

        if let prompt {
            let stillRelevant = !workspace.timer.isRunning(prompt.taskID) && now < prompt.start + prompt.duration
            if !stillRelevant {
                finish(prompt)
            } else if Date.now >= prompt.deadline {
                finish(prompt)
                // Never takes over a timer that's already running elsewhere.
                if workspace.timer.running == nil { start(prompt.taskID, workspace: workspace, overlays: overlays) }
            }
            return
        }

        let starting = workspace.week.blocks(on: today).first { block in
            block.kind == .task && block.taskId != nil
                && block.startMinute <= now && now < block.startMinute + 10
                && !dismissed.contains(block.id)
                && !workspace.week.isPending(block.id)
                && !workspace.timer.isRunning(block.taskId!)
                && !(workspace.tasks.task(id: block.taskId!)?.taskStatus.isClosed ?? false)
        }
        if let block = starting, let taskID = block.taskId {
            animate(Motion.pop) {
                prompt = AutoStartPrompt(blockID: block.id, taskID: taskID, start: block.startMinute,
                                         duration: block.durationMinutes, deadline: .now.addingTimeInterval(120))
            }
        }
    }

    func acceptPrompt(workspace: Workspace, overlays: OverlayCenter) {
        guard let prompt else { return }
        finish(prompt)
        start(prompt.taskID, workspace: workspace, overlays: overlays)
    }

    func postponePrompt() {
        guard let prompt else { return }
        finish(prompt)
    }

    private func finish(_ prompt: AutoStartPrompt) {
        dismissed.insert(prompt.blockID)
        animate(Motion.pop) { self.prompt = nil }
    }

    private func start(_ taskID: String, workspace: Workspace, overlays: OverlayCenter) {
        Task {
            do { try await workspace.timer.start(taskID) }
            catch { overlays.error(error) }
        }
    }
}

// MARK: - Today

/// One task on today's list.
struct TodayItem: Identifiable {
    let task: API.Task
    /// First block today, minutes from midnight.
    let start: Int?

    var id: String { task.id }
    var isDone: Bool { task.taskStatus.isClosed }
}

enum IslandFacts {
    /// My tasks for today: placed on today's grid, due today or planned
    /// for today — done ones first, then by time.
    static func today(_ workspace: Workspace) -> [TodayItem] {
        let today = Day.string(from: .now)
        var starts: [String: Int] = [:]
        for block in workspace.week.blocks(on: today) where block.kind == .task {
            if let id = block.taskId { starts[id] = min(starts[id] ?? .max, block.startMinute) }
        }
        let me = workspace.me?.user.id
        var items: [TodayItem] = []
        var seen: Set<String> = []
        for task in workspace.tasks.tasks {
            let onGrid = starts[task.id] != nil
            let mine = me.map { (task.assignees ?? []).contains($0) } ?? false
            let dated = mine && (task.due == today || task.plannedFor == today)
            let doneToday = task.taskStatus == .done && (task.updatedDate.map { Calendar.current.isDateInToday($0) } ?? false)
            guard onGrid || dated, !seen.contains(task.id) else { continue }
            // Closed long ago and only "due today" by accident: leave out.
            if task.taskStatus.isClosed, !doneToday, !onGrid { continue }
            seen.insert(task.id)
            items.append(TodayItem(task: task, start: starts[task.id]))
        }
        return items.sorted { a, b in
            if a.isDone != b.isDone { return a.isDone }
            return (a.start ?? .max, a.task.key) < (b.start ?? .max, b.task.key)
        }
    }

    static func progress(_ items: [TodayItem]) -> (done: Int, total: Int) {
        (items.count { $0.isDone }, items.count)
    }

    /// Planned time still ahead today (tasks and meetings).
    static func remainingMinutes(_ workspace: Workspace) -> Int {
        let now = WeekFacts.nowMinute()
        return workspace.week.blocks(on: Day.string(from: .now))
            .filter { $0.kind == .task || $0.kind == .event }
            .reduce(0) { sum, block in
                sum + max(0, block.endMinute - max(block.startMinute, now))
            }
    }

    /// The next task block that starts later today.
    static func nextBlock(_ workspace: Workspace) -> API.ScheduleBlock? {
        let now = WeekFacts.nowMinute()
        return workspace.week.blocks(on: Day.string(from: .now)).first { $0.kind == .task && $0.startMinute > now }
    }

    /// Minutes I logged on a task today, plus the running timer.
    static func todayMinutes(_ task: API.Task, workspace: Workspace, now: Date) -> Int {
        let today = Day.string(from: now)
        let me = workspace.me?.user.id
        let logged = (task.timeLogs ?? []).filter { $0.date == today && $0.user == me }.reduce(0) { $0 + $1.minutes }
        return logged + Int(workspace.timer.elapsed(for: task.id, now: now) / 60)
    }

    /// "Donnerstag, 26. November".
    static func longDate(_ date: Date = .now) -> String {
        let weekdays = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]
        let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August",
                      "September", "Oktober", "November", "Dezember"]
        let c = Calendar.current.dateComponents([.weekday, .day, .month], from: date)
        return "\(weekdays[(c.weekday ?? 1) - 1]), \(c.day ?? 0). \(months[(c.month ?? 1) - 1])"
    }

    /// "1:48" (h:mm) for the chip.
    static func chipClock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 3600, (total % 3600) / 60)
    }
}
