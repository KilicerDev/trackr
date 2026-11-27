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

struct PatchEncodingTests {
    private func json(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func clearingADueDateSendsNull() throws {
        let body = try json(TaskPatch(due: .clear))
        #expect(body.keys.sorted() == ["due"])
        #expect(body["due"] is NSNull)
    }

    @Test func settingFieldsSendsOnlyThose() throws {
        let body = try json(TaskPatch(title: "New", due: .set("2026-12-01"),
                                      checklist: [API.ChecklistEntry(text: "Step")]))
        #expect(body.keys.sorted() == ["checklist", "due", "title"])
        #expect(body["due"] as? String == "2026-12-01")
        let item = try #require((body["checklist"] as? [[String: Any]])?.first)
        #expect(item.keys.sorted() == ["done", "text"]) // no id for new items
    }

    @Test func ticketPatchCarriesSubjectAndAssignees() throws {
        let body = try json(TicketPatch(subject: "Fixed", assigneeIds: ["u1"]))
        #expect(body.keys.sorted() == ["assigneeIds", "subject"])
    }
}

struct DisplayDirectoryTests {
    @Test func fallsBackToAssignableUsers() throws {
        let json = """
        {"task":{"id":"K-1","uuid":"t1","title":"T","status":"todo","priority":"none","project":"P"},
         "authors":{"u1":{"name":"Ann","color":"#111111"}},
         "assignableUsers":[{"id":"u2","name":"Ben","color":"#222222"}],
         "canEdit":true,"canComment":true}
        """
        let detail = try JSONDecoder().decode(API.TaskDetail.self, from: Data(json.utf8))
        #expect(detail.displayUser("u1")?.name == "Ann")
        #expect(detail.displayUser("u2")?.name == "Ben")
        #expect(detail.displayUser("u3") == nil)
    }

    @Test func decodesDependenciesAndEncodesTheFullSet() throws {
        let json = """
        {
          "id": "WEB-3", "uuid": "t3", "title": "Ship", "status": "todo", "priority": "none", "project": "WEB",
          "blocked": true,
          "dependsOn": [{ "uuid": "t1", "id": "WEB-1", "title": "Design", "status": "in_progress" }],
          "dependents": [{ "uuid": "t9", "id": "WEB-9", "title": "Launch", "status": "todo" }]
        }
        """
        let task = try JSONDecoder().decode(API.Task.self, from: Data(json.utf8))
        #expect(task.blocked == true)
        #expect(task.dependsOn?.first?.id == "t1")
        #expect(task.dependsOn?.first?.key == "WEB-1")
        #expect(task.dependsOn?.first?.taskStatus == .inProgress)
        #expect(task.dependents?.map(\.key) == ["WEB-9"])

        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TaskPatch(dependsOnIds: []))) as? [String: Any]
        #expect((body?["dependsOnIds"] as? [String]) == [])
        #expect(body?.count == 1)
    }
}
