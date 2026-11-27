import Foundation
import Testing
@testable import TrackrKit

struct RecurrenceTests {
    @Test func scheduleSendsForeverAsNull() throws {
        let schedule = API.RecurrenceSchedule(
            rule: .init(freq: .weekly, interval: 2, weekdays: [1, 4]),
            time: "09:00", timezone: "Europe/Berlin", startsOn: "2026-12-01", endsOn: nil
        )
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(schedule)) as? [String: Any])
        #expect(json["endsOn"] is NSNull)
        let rule = try #require(json["rule"] as? [String: Any])
        #expect(rule["freq"] as? String == "weekly")
        #expect(rule["weekdays"] as? [Int] == [1, 4])
        #expect(rule["monthDay"] == nil)
    }

    @Test func decodesSeriesAndNone() throws {
        let some = """
        { "series": { "id": "s1", "templateTitle": "Backup prüfen", "paused": false, "pausedReason": null,
          "dueOffsetDays": 2, "nextRunAt": "2026-12-04T08:00:00.000Z", "lastRunAt": null,
          "owner": { "id": "u1", "name": "Ann" },
          "schedule": { "rule": { "freq": "monthly", "interval": 1, "monthDay": 31 },
                        "time": "09:00", "timezone": "Europe/Berlin", "startsOn": "2026-12-01", "endsOn": null } } }
        """
        let series = try #require(try JSONDecoder().decode(API.RecurrenceEnvelope.self, from: Data(some.utf8)).series)
        #expect(series.schedule.rule.freq == .monthly)
        #expect(series.schedule.rule.monthDay == 31)
        #expect(series.dueOffsetDays == 2)
        #expect(series.schedule.endsOn == nil)
        #expect(try JSONDecoder().decode(API.RecurrenceEnvelope.self, from: Data(#"{"series":null}"#.utf8)).series == nil)
    }
}
