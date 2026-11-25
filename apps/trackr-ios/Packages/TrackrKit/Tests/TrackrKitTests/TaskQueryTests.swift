import Foundation
import Testing
@testable import TrackrKit

struct TaskQueryTests {
    private func task(
        _ key: String, _ status: String = "todo", _ priority: String = "none",
        project: String = "P", due: String? = nil, title: String? = nil, assignees: [String]? = nil
    ) throws -> API.Task {
        var fields: [String: Any] = [
            "id": key, "uuid": key, "title": title ?? key, "status": status, "priority": priority, "project": project,
        ]
        fields["due"] = due
        fields["assignees"] = assignees
        return try JSONDecoder().decode(API.Task.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    @Test func statusBucketsInWorkflowOrder() throws {
        let tasks = try [task("A-1", "todo"), task("A-2", "done"), task("A-3", "in_progress"), task("A-4", "backlog")]
        let buckets = TaskQuery.buckets(tasks, by: .status)
        #expect(buckets.map(\.kind) == [.status(.inProgress), .status(.todo), .status(.backlog), .status(.done)])
        #expect(buckets.map(\.isCollapsedByDefault) == [false, false, false, true])
    }

    @Test func projectBucketsUseNamesSortedByName() throws {
        let tasks = try [task("B-1", project: "SIWEB"), task("A-1", project: "MOBILE"), task("B-2", project: "SIWEB")]
        let buckets = TaskQuery.buckets(tasks, by: .project, projectNames: ["SIWEB": "Checkout", "MOBILE": "Mobile App"])
        #expect(buckets.map(\.title) == ["Checkout", "Mobile App"])
        #expect(buckets.first?.tasks.count == 2)
        #expect(TaskQuery.buckets(tasks, by: .project).map(\.title) == ["MOBILE", "SIWEB"])
    }

    @Test func assigneeBucketsByNameThenUnassigned() throws {
        let users = ["u1": API.DisplayUser(name: "Zoe", color: ""), "u2": API.DisplayUser(name: "Ann", color: "")]
        let tasks = try [task("A-1", assignees: ["u1", "u2"]), task("A-2", assignees: []), task("A-3")]
        let buckets = TaskQuery.buckets(tasks, by: .assignee, users: users)
        #expect(buckets.map(\.title) == ["Ann", "Zoe", "Unassigned"])
        #expect(buckets.last?.tasks.map(\.key) == ["A-2", "A-3"])
    }

    @Test func priorityBucketsUrgentFirstAndEmptyDropped() throws {
        let tasks = try [task("A-1", "todo", "low"), task("A-2", "todo", "urgent")]
        #expect(TaskQuery.buckets(tasks, by: .priority).map(\.kind) == [.priority(.urgent), .priority(.low)])
    }

    @Test func sortsByPriorityThenDueThenKey() throws {
        let tasks = try [
            task("A-10", "todo", "low"),
            task("A-2", "todo", "low"),
            task("A-3", "todo", "low", due: "2026-12-01"),
            task("A-4", "todo", "urgent"),
            task("A-5", "todo", "low", due: "2026-11-30"),
        ]
        let keys = TaskQuery.buckets(tasks, by: .none).first?.tasks.map(\.key)
        #expect(keys == ["A-4", "A-5", "A-3", "A-2", "A-10"])
    }

    @Test func searchMatchesTitleAndKey() throws {
        let tasks = try [task("SIWEB-1", title: "Fix sync"), task("MOB-2", title: "Login")]
        #expect(TaskQuery(search: "sync").filter(tasks).map(\.key) == ["SIWEB-1"])
        #expect(TaskQuery(search: "mob").filter(tasks).map(\.key) == ["MOB-2"])
        #expect(TaskQuery().filter(tasks).count == 2)
    }
}
