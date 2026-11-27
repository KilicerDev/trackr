import Foundation
import Testing
@testable import TrackrKit

struct WeekTests {
    @Test func weekStartsOnMonday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let thursday = try #require(Day.date(from: "2026-11-26", calendar: calendar))
        let week = WeekStore.week(containing: thursday, calendar: calendar)
        #expect(week.first == "2026-11-23")
        #expect(week.last == "2026-11-29")
        let sunday = try #require(Day.date(from: "2026-11-29", calendar: calendar))
        #expect(WeekStore.week(containing: sunday, calendar: calendar).first == "2026-11-23")
    }

    @Test func decodesWeekPlan() throws {
        let json = """
        {
          "start": "2026-11-23",
          "dates": ["2026-11-23","2026-11-24","2026-11-25","2026-11-26","2026-11-27","2026-11-28","2026-11-29"],
          "blocks": [
            { "id": "b1", "kind": "task", "taskId": "u-1", "title": null, "location": null,
              "date": "2026-11-26", "startMinute": 540, "durationMinutes": 120 },
            { "id": "b2", "kind": "event", "taskId": null, "title": "Kunde SI", "location": "Teams",
              "date": "2026-11-26", "startMinute": 810, "durationMinutes": 60 }
          ],
          "tasks": [],
          "capacity": { "minutesPerDay": 480, "workDays": [1,2,3,4,5] }
        }
        """
        let plan = try JSONDecoder().decode(API.WeekPlan.self, from: Data(json.utf8))
        #expect(plan.blocks.count == 2)
        #expect(plan.blocks[0].kind == .task)
        #expect(plan.blocks[0].endMinute == 660)
        #expect(plan.blocks[1].location == "Teams")
        #expect(plan.capacity.minutesPerDay == 480)
    }

    @Test func patchSendsOnlySetFields() throws {
        let data = try JSONEncoder().encode(ScheduleBlockPatch(startMinute: 600))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object.keys.sorted() == ["startMinute"])
    }
}

struct InboxTests {
    @Test func decodesInboxPage() throws {
        let json = """
        { "items": [
            { "id": "n1", "kind": "chatMentioned", "title": "Nadine hat dich erwähnt",
              "body": "kannst du das Angebot…", "url": "/chat/t1", "actorId": "u2",
              "entityType": "thread", "entityId": "t1", "readAt": null,
              "createdAt": "2026-11-26T10:00:00.000Z" }
          ],
          "actors": { "u2": { "name": "Nadine Hoff", "color": "#9ab" } },
          "nextCursor": null }
        """
        let page = try JSONDecoder().decode(API.InboxPage.self, from: Data(json.utf8))
        #expect(page.items.first?.isUnread == true)
        #expect(page.actors["u2"]?.name == "Nadine Hoff")
    }

    @Test func finishedBlocksDecodeAndEncodeTheChoice() throws {
        let json = """
        { "id": "b1", "kind": "task", "taskId": "t1", "title": null, "location": null,
          "date": "2026-11-26", "startMinute": 540, "durationMinutes": 120,
          "finishedAt": "2026-11-26T11:02:00.000Z" }
        """
        let block = try JSONDecoder().decode(API.ScheduleBlock.self, from: Data(json.utf8))
        #expect(block.isFinished)
        let open = try JSONDecoder().decode(API.ScheduleBlock.self, from: Data(json.replacingOccurrences(of: "\"2026-11-26T11:02:00.000Z\"", with: "null").utf8))
        #expect(!open.isFinished)
        #expect(String(decoding: try JSONEncoder().encode(FinishRest.pool), as: UTF8.self) == "\"pool\"")
    }
}
