import Foundation
import Testing
@testable import TrackrKit

struct TaskQueryTests {
    private func task(_ key: String, _ status: String, _ priority: String = "none", due: String? = nil, title: String? = nil) throws -> API.Task {
        var fields: [String: Any] = ["id": key, "uuid": key, "title": title ?? key, "status": status, "priority": priority, "project": "P"]
        fields["due"] = due
        return try JSONDecoder().decode(API.Task.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    @Test func groupsInWorkflowOrderAndHidesClosed() throws {
        let tasks = try [task("A-1", "todo"), task("A-2", "done"), task("A-3", "in_progress"), task("A-4", "backlog")]
        let groups = TaskQuery().groups(tasks)
        #expect(groups.map(\.status) == [.inProgress, .todo, .backlog])
        #expect(TaskQuery(showClosed: true).groups(tasks).map(\.status) == [.inProgress, .todo, .backlog, .done])
    }

    @Test func sortsByPriorityThenDueThenKey() throws {
        let tasks = try [
            task("A-10", "todo", "low"),
            task("A-2", "todo", "low"),
            task("A-3", "todo", "low", due: "2026-12-01"),
            task("A-4", "todo", "urgent"),
            task("A-5", "todo", "low", due: "2026-11-30"),
        ]
        let keys = TaskQuery().groups(tasks).first?.tasks.map(\.key)
        #expect(keys == ["A-4", "A-5", "A-3", "A-2", "A-10"])
    }

    @Test func searchMatchesTitleAndKey() throws {
        let tasks = try [task("SIWEB-1", "todo", title: "Fix sync"), task("MOB-2", "todo", title: "Login")]
        #expect(TaskQuery(search: "sync").groups(tasks).flatMap(\.tasks).map(\.key) == ["SIWEB-1"])
        #expect(TaskQuery(search: "mob").groups(tasks).flatMap(\.tasks).map(\.key) == ["MOB-2"])
    }
}
