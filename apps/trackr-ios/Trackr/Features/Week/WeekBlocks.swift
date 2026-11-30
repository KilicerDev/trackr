//
//  What sits on the grid: task blocks (project bar, status, title, the
//  facts that fit), meetings (blue), lunch and focus (hatched). Each card
//  fills the frame the grid gives it and shows less as it gets shorter.
//

import SwiftUI
import TrackrKit

/// The card for any block; picks the look by kind.
struct WeekBlockCard: View {
    let block: API.ScheduleBlock
    /// Duration shown (live while resizing).
    var duration: Int? = nil

    var body: some View {
        switch block.kind {
        case .task: TaskBlockCard(block: block, duration: duration ?? block.durationMinutes)
        case .event: EventBlockCard(block: block, duration: duration ?? block.durationMinutes)
        case .break, .focus: QuietBlockCard(block: block, duration: duration ?? block.durationMinutes)
        }
    }
}

struct TaskBlockCard: View {
    let block: API.ScheduleBlock
    let duration: Int

    @Environment(Workspace.self) private var workspace

    var body: some View {
        let task = block.taskId.flatMap { workspace.tasks.task(id: $0) }
        let running = task.map { workspace.timer.isRunning($0.id) } ?? false
        // A finished session reads like done work: muted, with a check.
        let done = (task?.taskStatus.isClosed ?? false) || block.isFinished
        let overdue = task?.overdueDays != nil && !block.isFinished
        let compact = duration < 45

        HStack(spacing: 0) {
            Rectangle()
                .fill(Color(css: task.flatMap { workspace.projects.project(key: $0.project)?.color }))
                .frame(width: 3.5)
                .opacity(done ? 0.4 : 1)
            VStack(alignment: .leading, spacing: compact ? 0 : 3) {
                HStack(spacing: 5) {
                    if block.isFinished {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.secondary)
                            .accessibilityLabel("Abgeschlossen")
                    } else {
                        StatusGlyph(status: task?.taskStatus ?? .todo)
                    }
                    Text(task?.key ?? "…")
                        .font(.geist(11.5, .medium))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                    if compact, let task {
                        Text(task.title)
                            .font(.geist(12.5, .semibold))
                            .foregroundStyle(done ? Palette.secondary : Palette.ink)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if overdue {
                        Text("Überfällig").font(.geist(11.5, .semibold)).foregroundStyle(Palette.danger).lineLimit(1)
                    } else if !compact, let task, task.taskStatus == .inProgress || task.taskStatus == .inReview {
                        Text(task.taskStatus.label).font(.geist(11.5)).foregroundStyle(Palette.secondary).lineLimit(1)
                    }
                }
                if !compact {
                    Text(task?.title ?? "Aufgabe lädt…")
                        .font(.geist(13.5, .semibold))
                        .foregroundStyle(done ? Palette.secondary : Palette.ink)
                        .strikethrough(done, color: Palette.tertiary)
                        .lineLimit(duration >= 90 ? 2 : 1)
                    if duration >= 75, let task {
                        TaskBlockMeta(task: task, block: block, duration: duration)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, compact ? 4 : 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(done ? Palette.surface : Palette.raised)
        .clipShape(.rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(running ? Palette.limeDeep : overdue ? Palette.danger.opacity(0.8) : Palette.cardBorder,
                              lineWidth: running || overdue ? 1.5 : 1)
        }
        .animation(Motion.snappy, value: running)
    }
}

/// "Rest 2h · läuft seit 09:12", "6h von 8h", "4h · fällig Di 1. Dez".
struct TaskBlockMeta: View {
    let task: API.Task
    let block: API.ScheduleBlock
    let duration: Int

    @Environment(Workspace.self) private var workspace

    var body: some View {
        let running = workspace.timer.isRunning(task.id)
        TimelineView(.periodic(from: .now, by: running ? 30 : 3600)) { context in
            Text(text(now: context.date))
                .font(.geist(11.5))
                .monospacedDigit()
                .foregroundStyle(Palette.secondary)
                .lineLimit(2)
        }
    }

    private func text(now: Date) -> String {
        let tracked = task.trackedMinutes(timer: workspace.timer, now: now)
        if let started = workspace.timer.running?.startedAt, workspace.timer.isRunning(task.id) {
            let since = WeekFacts.clock(WeekFacts.nowMinute(started))
            if let estimate = task.estimate {
                let rest = estimate - tracked
                return rest > 0 ? "Rest \(Format.duration(minutes: rest)) · läuft seit \(since)" : "läuft seit \(since)"
            }
            return "läuft seit \(since)"
        }
        let planned = workspace.week.scheduledMinutes(forTask: task.id)
        if let estimate = task.estimate, tracked > 0 {
            let line = "\(Format.duration(minutes: tracked)) von \(Format.duration(minutes: estimate))"
            return planned > duration ? "\(Format.duration(minutes: planned)) geplant · \(line) erfasst" : line
        }
        var parts = [Format.duration(minutes: duration)]
        if let due = Format.day(task.due) { parts.append("fällig \(due)") }
        return parts.joined(separator: " · ")
    }
}

/// Done ✓, in progress ◐, otherwise ○.
struct StatusGlyph: View {
    let status: TaskStatus

    var body: some View {
        Group {
            switch status {
            case .done:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: 0x5DAE7C))
            case .inProgress, .inReview:
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(Color(hex: 0xD9A22E))
            default:
                Image(systemName: "circle").foregroundStyle(Palette.tertiary)
            }
        }
        .font(.system(size: 10.5, weight: .semibold))
    }
}

struct EventBlockCard: View {
    let block: API.ScheduleBlock
    let duration: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if duration >= 45 {
                Label("Termin", systemImage: "calendar")
                    .font(.geist(11.5))
                    .foregroundStyle(Palette.inkSoft)
                    .labelStyle(.titleAndIcon)
            }
            Text(block.title ?? "Termin")
                .font(.geist(13.5, .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(duration >= 90 ? 2 : 1)
            if duration >= 60 {
                Text(([WeekFacts.timeRange(block.startMinute, block.startMinute + duration)] + [block.location].compactMap { $0 })
                    .joined(separator: " · "))
                    .font(.geist(11.5))
                    .foregroundStyle(Palette.inkSoft)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, duration < 45 ? 4 : 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.pastel(0xDCE6F3, hue: 0x5B7FDB), in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.dynamic(light: Color(hex: 0xC6D4EA), dark: Color(hex: 0x5B7FDB, opacity: 0.4))))
    }
}

/// Lunch, focus: grey with diagonal hatching, title and time.
struct QuietBlockCard: View {
    let block: API.ScheduleBlock
    let duration: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(block.title ?? (block.kind == .break ? "Pause" : "Fokus"))
                .font(.geist(13.5, .semibold))
                .foregroundStyle(Palette.inkSoft)
                .lineLimit(1)
            if duration >= 45 {
                Text(WeekFacts.timeRange(block.startMinute, block.startMinute + duration))
                    .font(.geist(11.5))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, duration < 45 ? 4 : 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                Palette.fill.opacity(0.7)
                HatchLines(spacing: 7).stroke(Palette.cardBorder, lineWidth: 1)
            }
            .clipShape(.rect(cornerRadius: 10))
        }
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.cardBorder))
    }
}

/// Diagonal stripes, bottom-left to top-right.
nonisolated struct HatchLines: Shape {
    var spacing: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = -rect.height
        while x < rect.width {
            path.move(to: CGPoint(x: x, y: rect.height))
            path.addLine(to: CGPoint(x: x + rect.height, y: 0))
            x += spacing
        }
        return path
    }
}
