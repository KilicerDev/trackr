import Foundation
import Testing
@testable import TrackrKit

struct DueDateTests {
    private let calendar = Calendar(identifier: .gregorian)
    private var now: Date { Day.date(from: "2026-11-25", calendar: calendar)!.addingTimeInterval(15 * 3600) }

    @Test func dayStringRoundTrips() throws {
        let date = try #require(Day.date(from: "2026-03-07", calendar: calendar))
        #expect(Day.string(from: date, calendar: calendar) == "2026-03-07")
    }

    @Test func parsesDays() {
        let date = Day.date(from: "2026-11-27", calendar: calendar)
        #expect(date.map { calendar.component(.day, from: $0) } == 27)
        #expect(Day.date(from: "garbage") == nil)
        #expect(Day.date(from: nil) == nil)
    }

    @Test(arguments: [
        ("2026-11-24", DueTone.overdue),
        ("2026-11-25", .today),
        ("2026-11-28", .soon),
        ("2026-12-10", .normal),
    ])
    func tone(day: String, expected: DueTone) throws {
        let due = try #require(Day.date(from: day, calendar: calendar))
        #expect(DueTone(due: due, isClosed: false, now: now, calendar: calendar) == expected)
    }

    @Test func closedTasksAreNeverOverdue() throws {
        let due = try #require(Day.date(from: "2026-11-01", calendar: calendar))
        #expect(DueTone(due: due, isClosed: true, now: now, calendar: calendar) == .normal)
    }
}

struct TimestampTests {
    @Test func parsesWithAndWithoutFractionalSeconds() {
        #expect(Timestamp.date(from: "2026-11-25T06:20:00.000Z") != nil)
        #expect(Timestamp.date(from: "2026-11-25T06:20:00Z") != nil)
        #expect(Timestamp.date(from: "2026-11-25T06:20:00.000Z") == Timestamp.date(from: "2026-11-25T06:20:00Z"))
        #expect(Timestamp.date(from: "nope") == nil)
        #expect(Timestamp.date(from: nil) == nil)
    }
}
