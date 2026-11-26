import Foundation
import Testing
@testable import TrackrKit

struct AttachmentTests {
    @Test func decodesTicketAndMessageAttachments() throws {
        let json = """
        {
          "ticket": { "id": "t1", "displayId": "SG-7", "orgId": "o1", "subject": "Hi",
                      "status": "open", "priority": "medium" },
          "messages": [
            { "id": "m1", "authorId": "u1", "body": "see file", "kind": "comment",
              "isInternalNote": false, "createdAt": "2026-11-26T10:00:00.000Z",
              "attachments": [
                { "id": "a2", "entityType": "message", "entityId": "m1", "filename": "log.txt",
                  "mimeType": "text/plain", "sizeBytes": 12, "width": null, "height": null,
                  "hasThumbnail": false, "uploadedBy": "u1", "createdAt": "2026-11-26T10:00:00.000Z" }
              ] }
          ],
          "attachments": [
            { "id": "a1", "entityType": "ticket", "entityId": "t1", "filename": "shot.png",
              "mimeType": "image/png", "sizeBytes": 2048, "width": 800, "height": 600,
              "hasThumbnail": true, "uploadedBy": null, "createdAt": "2026-11-26T09:00:00.000Z" }
          ],
          "authors": {}, "assignableUsers": [], "canEdit": true, "canComment": true,
          "canInternalNote": true, "linkedTasks": []
        }
        """
        let detail = try JSONDecoder().decode(API.TicketDetail.self, from: Data(json.utf8))
        #expect(detail.attachments?.first?.isImage == true)
        #expect(detail.attachments?.first?.hasThumbnail == true)
        #expect(detail.messages.first?.attachments?.first?.filename == "log.txt")
        #expect(detail.messages.first?.attachments?.first?.isImage == false)
    }

    @Test func oldPayloadsWithoutAttachmentsStillDecode() throws {
        let json = """
        { "id": "m1", "authorId": null, "body": "x", "kind": "system",
          "isInternalNote": false, "createdAt": "2026-11-26T10:00:00.000Z" }
        """
        let message = try JSONDecoder().decode(API.TicketMessage.self, from: Data(json.utf8))
        #expect(message.attachments == nil)
    }
}
