import Foundation
import TrackrKit

/// Derived facts the task screens show: overdue days, headline counts,
/// today's progress, the activity timeline.
enum TaskFacts {
    struct Headline {
        var open = 0
        var projects = 0
        var overdue = 0

        /// "4 offene Aufgaben in 3 Projekten · 2 überfällig"
        var text: String {
            var line = "\(Format.count(open, "offene Aufgabe", "offene Aufgaben")) in \(Format.count(projects, "Projekt", "Projekten"))"
            if overdue > 0 { line += " · \(overdue) überfällig" }
            return line
        }
    }

    static func headline(_ tasks: [API.Task]) -> Headline {
        let open = tasks.filter { !$0.taskStatus.isClosed }
        return Headline(
            open: open.count,
            projects: Set(open.map(\.project)).count,
            overdue: open.count { $0.overdueDays != nil }
        )
    }

    /// Done today vs. today's load (due or planned today, plus done today).
    static func todayProgress(_ tasks: [API.Task]) -> (done: Int, total: Int) {
        let today = Day.string(from: .now)
        let calendar = Calendar.current
        var done = 0, total = 0
        for task in tasks {
            if task.taskStatus == .done {
                if let updated = task.updatedDate, calendar.isDateInToday(updated) {
                    done += 1
                    total += 1
                }
            } else if !task.taskStatus.isClosed, task.due == today || task.plannedFor == today {
                total += 1
            }
        }
        return (done, total)
    }

    // MARK: - Activity

    enum Activity: Identifiable {
        /// One person's time on one day: "3h erfasst, 2 Einträge".
        case time(user: String, day: String, minutes: Int, entries: Int)
        case comment(API.TaskComment, index: Int)
        case created(day: String?)

        var id: String {
            switch self {
            case let .time(user, day, _, _): "time:\(user):\(day)"
            case let .comment(comment, index): "comment:\(comment.id ?? String(index))"
            case .created: "created"
            }
        }

        /// Sort key: ISO strings sort in time order.
        var sortKey: String {
            switch self {
            case let .time(_, day, _, _): day + "T23:59"
            case let .comment(comment, _): comment.createdAt ?? comment.date
            case let .created(day): day ?? ""
            }
        }
    }

    /// Newest first; "Aufgabe erstellt" always last.
    static func activity(_ task: API.Task) -> [Activity] {
        var groups: [String: (user: String, day: String, minutes: Int, entries: Int)] = [:]
        for log in task.timeLogs ?? [] {
            let key = "\(log.user)|\(log.date)"
            var group = groups[key] ?? (log.user, log.date, 0, 0)
            group.minutes += log.minutes
            group.entries += 1
            groups[key] = group
        }
        var items: [Activity] = groups.values.map { .time(user: $0.user, day: $0.day, minutes: $0.minutes, entries: $0.entries) }
        items += (task.comments ?? []).enumerated().map { .comment($1, index: $0) }
        items.sort { $0.sortKey > $1.sortKey }
        items.append(.created(day: task.createdAt))
        return items
    }
}

extension API.Task {
    var dueDate: Date? { Day.date(from: due) }

    /// Whole days past due; nil when not overdue (or closed).
    var overdueDays: Int? {
        guard !taskStatus.isClosed, let dueDate else { return nil }
        let days = -Day.days(until: dueDate)
        return days > 0 ? days : nil
    }

    var updatedDate: Date? { Timestamp.date(from: updated) ?? Day.date(from: updated) }

    /// Logged minutes plus a running timer's (whole minutes).
    func trackedMinutes(timer: TaskTimer, now: Date = .now) -> Int {
        (loggedMinutes ?? 0) + Int(timer.elapsed(for: id, now: now) / 60)
    }
}
