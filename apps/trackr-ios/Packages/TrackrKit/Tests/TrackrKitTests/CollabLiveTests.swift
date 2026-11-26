import Foundation
import Testing
@testable import TrackrKit

/// End-to-end against a running trackr (skipped unless configured):
///
///   TRACKR_LIVE_URL=http://localhost:5173 TRACKR_LIVE_TOKEN=<bearer> \
///   TRACKR_LIVE_DOCUMENT=<document id> TRACKR_LIVE_MARKER=<unique> swift test --filter CollabLive
///
/// Appends a paragraph `ios:<marker>`, waits for a web client to answer with
/// `web:<marker>` (web/scripts/collab-live-peer.ts), then removes both again.
struct CollabLiveTests {
    private static let env = ProcessInfo.processInfo.environment

    @Test(.enabled(if: env["TRACKR_LIVE_DOCUMENT"] != nil), .timeLimit(.minutes(1)))
    func roundTripWithAWebClient() async throws {
        let api = APIClient(baseURL: URL(string: Self.env["TRACKR_LIVE_URL"]!)!, token: Self.env["TRACKR_LIVE_TOKEN"])
        let marker = Self.env["TRACKR_LIVE_MARKER"] ?? UUID().uuidString
        let socket = try #require(await api.collabSocketURL())

        let session = CollabSession(
            engine: try CollabEngine(),
            documentName: Self.env["TRACKR_LIVE_DOCUMENT"]!,
            token: { try await api.collabToken().token },
            connect: { WebSocketCollabTransport(url: socket) }
        )
        var events = try await session.start().makeAsyncIterator()

        guard case .synced(let initial, let readOnly, _) = await events.next() else {
            Issue.record("did not sync"); return
        }
        print("live: synced, \(initial.content?.count ?? 0) blocks, readOnly=\(readOnly)")
        #expect(!readOnly)

        var mine = initial
        mine.content = (mine.content ?? []) + [DocumentNode(type: "paragraph", content: [.text("ios:\(marker)")])]
        try await session.write(mine)
        print("live: wrote ios:\(marker)")

        // Wait for the web peer's answer.
        var answered: DocumentNode?
        while let event = await events.next() {
            if case .changed(let doc, _) = event, doc.plainText.contains("web:\(marker)") { answered = doc; break }
        }
        let withAnswer = try #require(answered)
        #expect(withAnswer.plainText.contains("ios:\(marker)"))
        print("live: saw web:\(marker)")

        // Clean up: drop both marker paragraphs.
        var restored = withAnswer
        restored.content = restored.content?.filter { !$0.plainText.hasSuffix(marker) }
        try await session.write(restored)
        for _ in 0..<50 where await session.unacknowledged > 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(await session.unacknowledged == 0)
        #expect(try await session.current().plainText == initial.plainText)
        print("live: restored")
        await session.stop()
    }
}
