import Foundation
import Testing
@testable import TrackrKit

struct ProjectWorkspaceTests {
    @Test func decodesWorkspace() throws {
        let json = """
        {
          "project": { "id": "p1", "key": "SCM", "name": "Smart Climate Monitoring", "description": null,
                       "color": "#7fc8a9", "icon": "S", "status": "active", "tags": [], "orgId": "o1",
                       "orgName": "OVGU", "leadId": "u1", "createdAt": "2026-09-01T00:00:00.000Z",
                       "updatedAt": "2026-11-26T00:00:00.000Z" },
          "members": [ { "id": "u1", "name": "Ertugul", "role": "project.manager" } ],
          "users": { "u1": { "name": "Ertugul", "color": "#c0a080" } },
          "tasks": [],
          "time": {
            "byUser": [ { "userId": "u1", "minutes": 1290 } ],
            "byWeek": [ { "week": "2026-11-23", "minutes": 450 } ],
            "entries": [ { "id": "t1", "taskId": "x", "userId": "u1", "minutes": 90, "note": "Schnitt", "date": "2026-11-26" } ]
          },
          "meetings": [ { "id": "n1", "title": "Simulation Review", "meetingDate": null, "updatedAt": null, "taskIds": ["x"] } ],
          "fileCount": 12,
          "permissions": { "canEdit": true, "canArchive": true, "canManageMembers": true, "isTeam": true },
          "candidates": []
        }
        """
        let workspace = try JSONDecoder().decode(API.ProjectWorkspace.self, from: Data(json.utf8))
        #expect(workspace.project.orgName == "OVGU")
        #expect(workspace.time.byUser.first?.minutes == 1290)
        #expect(workspace.time.entries.first?.note == "Schnitt")
        #expect(workspace.meetings.first?.taskIds == ["x"])
        #expect(workspace.permissions.canManageMembers)
    }
}
