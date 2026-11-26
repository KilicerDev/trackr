import Foundation
import Testing
@testable import TrackrKit

private func p(_ text: String) -> DocumentNode {
    DocumentNode(type: "paragraph", content: [.text(text)])
}
private func doc(_ blocks: DocumentNode...) -> DocumentNode {
    DocumentNode(type: "doc", content: blocks)
}

struct CollabEngineTests {
    @Test func schemaIsTheWebEditors() async throws {
        let engine = try CollabEngine()
        let info = try await engine.schemaInfo()
        #expect(Set(info.nodes).isSuperset(of: [
            "doc", "paragraph", "heading", "bulletList", "orderedList", "listItem", "taskList", "taskItem",
            "blockquote", "codeBlock", "horizontalRule", "hardBreak", "table", "tableRow", "tableHeader",
            "tableCell", "image", "fileAttachment", "text",
        ]))
        #expect(Set(info.marks) == ["bold", "italic", "strike", "underline", "code", "link"])
    }

    @Test func writeThenReadRoundTrips() async throws {
        let engine = try CollabEngine()
        let h = try await engine.open()
        let heading = DocumentNode(type: "heading", attrs: ["level": .number(2)], content: [.text("Titel")])
        let bold = DocumentNode.text("fett", marks: [.init(type: "bold")])
        let written = doc(heading, DocumentNode(type: "paragraph", content: [bold, .text(" normal")]))

        let update = try await engine.write(h, document: written)
        #expect(update != nil)
        let read = try await engine.read(h)
        #expect(read.content?.count == 2)
        #expect(read.content?[0].attrs?["level"]?.int == 2)
        #expect(read.content?[1].content?[0].marks == [.init(type: "bold")])
        #expect(read.plainText == "Titel" + "fett normal")
        // Writing what's already there is a no-op.
        #expect(try await engine.write(h, document: read) == nil)
    }

    @Test func updatesSyncBetweenDocuments() async throws {
        let engine = try CollabEngine()
        let a = try await engine.open()
        let b = try await engine.open()
        try await engine.applyRemote(b, update: try #require(await engine.write(a, document: doc(p("eins")))))
        _ = try await engine.write(a, document: doc(p("eins"), p("zwei")))
        try await engine.applyRemote(b, update: try await engine.diff(a, against: try await engine.stateVector(b)))
        #expect(try await engine.read(b) == (try await engine.read(a)))
    }

    @Test func invalidContentIsRejectedAndChangesNothing() async throws {
        let engine = try CollabEngine()
        let h = try await engine.open()
        _ = try await engine.write(h, document: doc(p("bleibt")))
        let before = try await engine.read(h)
        let invalid = doc(DocumentNode(type: "paragraph", content: [DocumentNode(type: "horizontalRule")]))
        await #expect(throws: CollabEngine.Failure.self) { try await engine.write(h, document: invalid) }
        #expect(try await engine.read(h) == before)
    }

    @Test func clientIDsAreRandom() async throws {
        // Two engines must not share a Yjs client id, or concurrent edits collide.
        let one = try CollabEngine(), two = try CollabEngine()
        let h1 = try await one.open(), h2 = try await two.open()
        let u1 = try #require(await one.write(h1, document: doc(p("a"))))
        let u2 = try #require(await two.write(h2, document: doc(p("a"))))
        #expect(u1 != u2)
    }
}
