//
//  The week screen's moving parts: the drag in progress (a block being
//  moved, a task pulled in from "Nicht eingeplant", a block being resized),
//  the grid's geometry to turn a finger position into a day and a time, and
//  the facts the header and cards print.
//

import SwiftUI
import TrackrKit

/// Coordinate space of the week screen; drags and the grid both measure in it.
nonisolated let weekSpace = "trackr.week"

/// A day and a time range on the grid.
struct WeekSlot: Equatable {
    var date: String
    var start: Int
    var duration: Int

    var end: Int { start + duration }
}

/// Where the day columns are on screen and what they show.
struct WeekGridGeometry: Equatable {
    /// The columns area (no time axis) in `weekSpace`, including the part
    /// scrolled out of view.
    var frame: CGRect = .zero
    var dates: [String] = []
    var startHour = 8
    var endHour = 19
    var hourHeight: CGFloat = 52

    var columnWidth: CGFloat { dates.isEmpty ? 0 : frame.width / CGFloat(dates.count) }

    func y(for minute: Int) -> CGFloat {
        CGFloat(minute - startHour * 60) / 60 * hourHeight
    }

    func height(for minutes: Int) -> CGFloat {
        CGFloat(minutes) / 60 * hourHeight
    }

    /// The slot a card of `duration` lands in when its top-left sits at
    /// `topLeft`, snapped to 15 minutes. Nil outside the columns.
    func slot(topLeft: CGPoint, finger: CGPoint, duration: Int) -> WeekSlot? {
        guard !dates.isEmpty, frame.width > 0,
              // Over the hour axis counts as the first day; past the right
              // edge (the sidebar) cancels.
              finger.x >= frame.minX - 64, finger.x <= frame.maxX + 12,
              finger.y >= frame.minY - 40, finger.y <= frame.maxY + 40 else { return nil }
        let column = min(max(Int((finger.x - frame.minX) / columnWidth), 0), dates.count - 1)
        let raw = Double(startHour * 60) + Double((topLeft.y - frame.minY) / hourHeight) * 60
        let snapped = Int((raw / 15).rounded()) * 15
        let start = min(max(snapped, startHour * 60), endHour * 60 - duration)
        return WeekSlot(date: dates[column], start: max(start, 0), duration: duration)
    }
}

@Observable @MainActor
final class WeekDrag {
    enum Payload: Equatable {
        case block(API.ScheduleBlock)
        case task(API.Task, duration: Int)

        var duration: Int {
            switch self {
            case .block(let block): block.durationMinutes
            case .task(_, let duration): duration
            }
        }

        var blockID: String? {
            if case .block(let block) = self { return block.id }
            return nil
        }
    }

    var payload: Payload?
    /// Finger, in `weekSpace`.
    var location: CGPoint = .zero
    /// Finger offset from the dragged card's top-left.
    var grab: CGSize = .zero
    var cardSize: CGSize = .zero
    /// Where it would land right now.
    var target: WeekSlot?
    /// Live resize: block id → previewed duration.
    var resizing: (id: String, duration: Int)?
    var geometry = WeekGridGeometry()

    var isDragging: Bool { payload != nil }

    func begin(_ payload: Payload, finger: CGPoint, cardFrame: CGRect) {
        self.payload = payload
        grab = CGSize(width: finger.x - cardFrame.minX, height: finger.y - cardFrame.minY)
        cardSize = cardFrame.size
        move(to: finger)
    }

    func move(to finger: CGPoint) {
        location = finger
        guard let payload else { return }
        let topLeft = CGPoint(x: finger.x - grab.width, y: finger.y - grab.height)
        let next = geometry.slot(topLeft: topLeft, finger: finger, duration: payload.duration)
        if next != target { target = next }
    }

    /// Ends the drag; returns what was dragged and where it landed.
    func finish() -> (Payload, WeekSlot?)? {
        defer {
            payload = nil
            target = nil
        }
        return payload.map { ($0, target) }
    }
}

// MARK: - Layout

/// Side-by-side lanes for overlapping blocks of one day.
enum WeekLanes {
    struct Placement {
        var lane: Int
        var lanes: Int
    }

    static func place(_ blocks: [API.ScheduleBlock]) -> [String: Placement] {
        let sorted = blocks.sorted { ($0.startMinute, -$0.durationMinutes) < ($1.startMinute, -$1.durationMinutes) }
        var result: [String: Placement] = [:]
        var cluster: [(block: API.ScheduleBlock, lane: Int)] = []
        var clusterEnd = -1

        func flush() {
            let lanes = (cluster.map(\.lane).max() ?? 0) + 1
            for item in cluster { result[item.block.id] = Placement(lane: item.lane, lanes: lanes) }
            cluster = []
        }

        for block in sorted {
            if block.startMinute >= clusterEnd { flush() }
            // Lowest lane whose last block has ended.
            var lane = 0
            while cluster.contains(where: { $0.lane == lane && $0.block.endMinute > block.startMinute }) { lane += 1 }
            cluster.append((block, lane))
            clusterEnd = max(clusterEnd, block.endMinute)
        }
        flush()
        return result
    }

    /// First gap of `duration` on a day from `earliest` on, within the grid
    /// hours; nil when the day is full.
    static func freeSlot(on date: String, duration: Int, blocks: [API.ScheduleBlock],
                        earliest: Int, latest: Int) -> Int? {
        var start = Int((Double(earliest) / 15).rounded(.up)) * 15
        for block in blocks.sorted(by: { $0.startMinute < $1.startMinute }) where block.date == date {
            if block.endMinute <= start { continue }
            if block.startMinute >= start + duration { break }
            start = Int((Double(block.endMinute) / 15).rounded(.up)) * 15
        }
        return start + duration <= latest ? start : nil
    }
}

// MARK: - Facts

enum WeekFacts {
    /// "KW 48 · 23. – 27. November".
    static func title(dates: [String]) -> String {
        guard let first = dates.first.flatMap({ Day.date(from: $0) }),
              let last = dates.last.flatMap({ Day.date(from: $0) }) else { return "" }
        let week = Calendar(identifier: .iso8601).component(.weekOfYear, from: first)
        return "KW \(week) · \(range(first, last))"
    }

    static func range(_ first: Date, _ last: Date, calendar: Calendar = .current) -> String {
        let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August",
                      "September", "Oktober", "November", "Dezember"]
        let a = calendar.dateComponents([.day, .month], from: first)
        let b = calendar.dateComponents([.day, .month], from: last)
        if a.month == b.month {
            return "\(a.day ?? 0). – \(b.day ?? 0). \(months[((b.month ?? 1) - 1) % 12])"
        }
        return "\(Format.day(first)) – \(Format.day(last))"
    }

    /// "09:12".
    static func clock(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    static func timeRange(_ start: Int, _ end: Int) -> String {
        "\(clock(start)) – \(clock(end))"
    }

    /// "Mo", "Di", … for a "yyyy-MM-dd".
    static func weekday(_ date: String) -> String {
        guard let day = Day.date(from: date) else { return "" }
        let names = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
        return names[Calendar.current.component(.weekday, from: day) - 1]
    }

    static func dayNumber(_ date: String) -> String {
        guard let day = Day.date(from: date) else { return "" }
        return "\(Calendar.current.component(.day, from: day))"
    }

    /// Minutes since midnight now.
    static func nowMinute(_ now: Date = .now) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// How long a task gets when it's pulled into the week: what's left of
    /// its estimate (or the estimate, or an hour), on the 15-minute grid,
    /// at most a working day.
    static func defaultDuration(for task: API.Task, timer: TaskTimer) -> Int {
        let tracked = task.trackedMinutes(timer: timer)
        let left = task.estimate.map { $0 - tracked } ?? 60
        let minutes = left > 0 ? left : (task.estimate ?? 60)
        return min(max(Int((Double(minutes) / 15).rounded(.up)) * 15, 30), 8 * 60)
    }
}
