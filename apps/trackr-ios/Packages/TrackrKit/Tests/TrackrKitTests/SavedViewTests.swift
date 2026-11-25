import Foundation
import Testing
@testable import TrackrKit

struct SavedViewTests {
    private let calendar = Calendar(identifier: .gregorian)
    private var now: Date { Day.date(from: "2026-11-25", calendar: calendar)! }

    private func task(_ fields: [String: Any]) throws -> API.Task {
        var all: [String: Any] = ["id": "K-1", "uuid": "t1", "title": "T", "status": "todo", "priority": "none", "project": "P"]
        all.merge(fields) { _, new in new }
        return try JSONDecoder().decode(API.Task.self, from: JSONSerialization.data(withJSONObject: all))
    }

    private func config(_ json: String) throws -> API.TaskViewConfig {
        try JSONDecoder().decode(API.TaskViewConfig.self, from: Data(json.utf8))
    }

    @Test func decodesTaskViewsAndSkipsBrokenOnes() throws {
        let json = """
        {"viewState":{"tasks":{"view":"board","savedViews":[
          {"id":"v1","name":"My bugs","config":{"view":"board","boardGroup":"status","sub":"priority",
            "filters":{"assignee":["u1"]},"time":"all"}},
          {"name":"broken"}
        ]},"tickets":{"savedViews":"nonsense"}}}
        """
        let views = try JSONDecoder().decode(ViewStateResponse.self, from: Data(json.utf8)).taskViews
        #expect(views.map(\.name) == ["My bugs"])
        let c = try #require(views.first?.config)
        #expect(c.layoutIsBoard && c.columns == .status && c.rows == .priority)
        #expect(try JSONDecoder().decode(ViewStateResponse.self, from: Data(#"{"viewState":{}}"#.utf8)).taskViews.isEmpty)
    }

    @Test func filtersMatchLikeTheWeb() throws {
        let c = try config(#"{"filters":{"status":["todo","in_progress"],"assignee":["__unassigned__"],"tags":["bug"]},"time":"all"}"#)
        #expect(c.matches(try task(["tags": ["bug", "x"]]), now: now, calendar: calendar))
        #expect(!c.matches(try task(["tags": ["bug"], "status": "done"]), now: now, calendar: calendar))
        #expect(!c.matches(try task(["tags": ["bug"], "assignees": ["u1"]]), now: now, calendar: calendar))
        #expect(!c.matches(try task(["tags": ["x"]]), now: now, calendar: calendar))
    }

    @Test func timeWindowTrimsOnlyFarFuture() throws {
        let c = try config(#"{"time":"7d"}"#)
        #expect(c.matches(try task([:]), now: now, calendar: calendar)) // undated
        #expect(c.matches(try task(["due": "2026-11-01"]), now: now, calendar: calendar)) // past
        #expect(c.matches(try task(["due": "2026-12-02"]), now: now, calendar: calendar)) // in 7 days
        #expect(!c.matches(try task(["due": "2026-12-20"]), now: now, calendar: calendar))
        // the soonest of due / planned counts
        #expect(c.matches(try task(["due": "2026-12-20", "plannedFor": "2026-11-26"]), now: now, calendar: calendar))
    }
}
