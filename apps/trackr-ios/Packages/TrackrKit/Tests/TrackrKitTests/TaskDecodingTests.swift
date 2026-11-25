import Foundation
import Testing
@testable import TrackrKit

struct TaskDecodingTests {
    /// Trimmed GET /api/v1/tasks response: the server's `id` is the human
    /// key and `uuid` the identity — the DTO swaps them on purpose.
    private let json = """
    {
      "tasks": [{
        "id": "SIWEB-55",
        "uuid": "22a9b176-527e-5b6a-a538-3a08bf7dce55",
        "title": "Inventory sync",
        "status": "in_progress",
        "priority": "high",
        "type": "bug",
        "project": "SIWEB",
        "due": "2026-11-27",
        "assignees": ["u1"],
        "checklist": [{ "id": "c1", "text": "Check logs", "done": true }],
        "someFutureField": 1
      }, {
        "id": "SIWEB-56",
        "uuid": "33",
        "title": "Unknown values",
        "status": "archived_someday",
        "priority": "???",
        "project": "SIWEB"
      }],
      "users": { "u1": { "name": "Max Muster", "color": "hsl(19 55% 60%)" } }
    }
    """

    @Test func decodesListAndMapsKeys() throws {
        let list = try JSONDecoder().decode(API.TaskList.self, from: Data(json.utf8))
        let task = try #require(list.tasks.first)
        #expect(task.id == "22a9b176-527e-5b6a-a538-3a08bf7dce55")
        #expect(task.key == "SIWEB-55")
        #expect(task.taskStatus == .inProgress)
        #expect(task.taskPriority == .high)
        #expect(task.taskType == .bug)
        #expect(task.checklist?.first?.done == true)
        #expect(list.users["u1"]?.name == "Max Muster")
    }

    @Test func unknownEnumValuesFallBack() throws {
        let list = try JSONDecoder().decode(API.TaskList.self, from: Data(json.utf8))
        let task = try #require(list.tasks.last)
        #expect(task.taskStatus == .todo)
        #expect(task.taskPriority == TaskPriority.none)
        #expect(task.taskType == .task)
    }

    @Test func patchSendsOnlySetFields() throws {
        let data = try JSONEncoder().encode(TaskPatch(status: .done))
        #expect(String(decoding: data, as: UTF8.self) == #"{"status":"done"}"#)
    }
}
