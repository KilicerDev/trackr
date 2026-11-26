//
//  Meeting notes grouped the way people think about them: what's coming,
//  today, this week, last week — then by month.
//

import Foundation

public struct MeetingSection: Identifiable, Hashable, Sendable {
    public enum Period: Hashable, Sendable {
        case upcoming, today, thisWeek, lastWeek
        /// First day of the month.
        case month(Date)
        case undated
    }

    public let period: Period
    public let meetings: [API.NoteItem]
    public var id: Period { period }
}

public enum MeetingSections {
    public static func group(
        _ meetings: [API.NoteItem],
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [MeetingSection] {
        let today = calendar.startOfDay(for: now)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let lastWeekStart = calendar.date(byAdding: .weekOfYear, value: -1, to: weekStart) ?? weekStart

        var buckets: [MeetingSection.Period: [(Date?, API.NoteItem)]] = [:]
        for meeting in meetings {
            guard let date = Day.date(from: meeting.meetingDate, calendar: calendar) else {
                buckets[.undated, default: []].append((nil, meeting))
                continue
            }
            let day = calendar.startOfDay(for: date)
            let period: MeetingSection.Period
            if day > today { period = .upcoming }
            else if day == today { period = .today }
            else if day >= weekStart { period = .thisWeek }
            else if day >= lastWeekStart { period = .lastWeek }
            else { period = .month(calendar.dateInterval(of: .month, for: day)?.start ?? day) }
            buckets[period, default: []].append((day, meeting))
        }

        func rank(_ p: MeetingSection.Period) -> (Int, Date) {
            switch p {
            case .upcoming: (0, .distantFuture)
            case .today: (1, .distantFuture)
            case .thisWeek: (2, .distantFuture)
            case .lastWeek: (3, .distantFuture)
            case .month(let start): (4, start)
            case .undated: (5, .distantPast)
            }
        }

        return buckets
            .sorted { a, b in
                let (ra, da) = rank(a.key), (rb, db) = rank(b.key)
                return ra != rb ? ra < rb : da > db
            }
            .map { period, entries in
                // Upcoming soonest first; everything else newest first.
                let sorted = entries.sorted { a, b in
                    guard let da = a.0, let db = b.0 else { return a.1.updatedAt > b.1.updatedAt }
                    if da == db { return a.1.updatedAt > b.1.updatedAt }
                    return period == .upcoming ? da < db : da > db
                }
                return MeetingSection(period: period, meetings: sorted.map(\.1))
            }
    }
}
