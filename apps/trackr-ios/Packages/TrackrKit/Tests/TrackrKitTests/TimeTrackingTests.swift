import Foundation
import Testing
@testable import TrackrKit

struct TimeTrackingTests {
    @Test func decodesStartDateAndTimeLogs() throws {
        let json = """
        {
          "id": "SCM-16", "uuid": "u-16", "title": "Video", "status": "in_progress",
          "priority": "medium", "project": "SCM", "startDate": "2026-09-30",
          "loggedMinutes": 450,
          "timeLogs": [
            { "user": "u1", "date": "2026-09-30", "minutes": 90, "note": "" },
            { "user": "u1", "date": "2026-09-23", "minutes": 120, "note": "cut", "createdAt": "2026-09-23T10:00:00.000Z" }
          ]
        }
        """
        let task = try JSONDecoder().decode(API.Task.self, from: Data(json.utf8))
        #expect(task.startDate == "2026-09-30")
        #expect(task.timeLogs?.count == 2)
        #expect(task.timeLogs?.last?.minutes == 120)
        #expect(task.loggedMinutes == 450)
    }

    @Test func multipartBodyHasPartsAndClosingBoundary() {
        var form = MultipartForm()
        form.add(name: "payload", value: #"{"title":"x"}"#)
        form.add(name: "attachments", file: UploadFile(name: "a\"b.txt", mimeType: "text/plain", data: Data("hi".utf8)))
        let body = String(decoding: form.body, as: UTF8.self)
        #expect(body.hasPrefix("--\(form.boundary)\r\nContent-Disposition: form-data; name=\"payload\""))
        #expect(body.contains(#"filename="a'b.txt""#))
        #expect(body.contains("Content-Type: text/plain\r\n\r\nhi\r\n"))
        #expect(body.hasSuffix("--\(form.boundary)--\r\n"))
        #expect(body.components(separatedBy: "--\(form.boundary)--").count == 2)
    }
}
