import Foundation
import Testing
@testable import TrackrKit

/// Captured from a dev server (GET /api/v1/notes/list, /notes/:id, /wiki, /wiki/:id, /notes/templates).
private enum Fixture {
    static let lists = #"{"quick":[],"meetings":[{"id":"c16dd9aa-8304-5403-a1bc-7859134ed2ae","kind":"meeting","title":"1:1 Max / Yusuf","icon":"users","pinned":false,"parentId":null,"sortOrder":0,"updatedAt":"2026-11-24T08:00:00.000Z","meetingDate":"2026-11-27","projectId":null,"taskId":null},{"id":"b7b75f00-9744-55b8-aea7-135605c78602","kind":"meeting","title":"Standup","icon":"list","pinned":false,"parentId":null,"sortOrder":0,"updatedAt":"2026-11-25T08:25:00.000Z","meetingDate":"2026-11-25","projectId":"d25b9c73-d709-592d-a879-fc0256726102","taskId":null}],"shared":[]}"#
    static let note = #"{"note":{"id":"c16dd9aa-8304-5403-a1bc-7859134ed2ae","kind":"meeting","title":"1:1 Max / Yusuf","icon":"users","pinned":false,"bodyHtml":"<h2>Talking points</h2><ul><li><p>Mobile roadmap Q4</p></li>","documentId":"888188f0-7433-5718-a5a2-abf75d4edc9d","role":"write","meetingDate":"2026-11-27T14:00:00.000Z","projectId":null,"taskId":null,"updatedAt":"2026-11-24T08:00:00.000Z"}}"#
    static let wiki = #"{"pages":[{"id":"w-home","parentId":null,"title":"Welcome to Trackr","icon":"book","isFolder":false,"sortOrder":0},{"id":"w-eng","parentId":null,"title":"Engineering","icon":"folder","isFolder":true,"sortOrder":1},{"id":"w-onboard","parentId":"w-eng","title":"Onboarding","icon":"book","isFolder":false,"sortOrder":2}]}"#
    static let page = #"{"page":{"id":"w-ship","title":"How we ship","icon":"book","isFolder":false,"bodyHtml":"<h1>How we ship</h1><p>Small batches, fast feedback, kind co","documentId":"a29cb7d3-3c27-4dce-9558-55f97c724cad","updatedAt":"2026-11-26T16:47:47.362Z"}}"#
    static let templates = #"{"templates":[{"id":"tmpl-standup","name":"Standup","icon":"list","isSystem":true,"ownerId":null},{"id":"tmpl-one-on-one","name":"1:1","icon":"users","isSystem":true,"ownerId":null}]}"#

    static func decode<T: Decodable>(_ json: String, as: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
}

private func noteItem(
    _ id: String, parent: String? = nil, order: Int = 0, title: String? = nil, pinned: Bool = false,
    kind: API.NoteKind = .quick, day: String? = nil, project: String? = nil, updated: String = "2026-11-01T00:00:00Z"
) -> API.NoteItem {
    API.NoteItem(
        id: id, kind: kind, title: title ?? id, icon: "file", pinned: pinned, parentId: parent, sortOrder: order,
        updatedAt: updated, meetingDate: day, projectId: project, taskId: nil
    )
}

private func wikiNode(_ id: String, parent: String? = nil, folder: Bool = false, order: Int = 0) -> API.WikiNode {
    API.WikiNode(id: id, parentId: parent, title: id, icon: folder ? "folder" : "book", isFolder: folder, sortOrder: order)
}

struct WissenDecodingTests {
    @Test func decodesServerResponses() throws {
        let lists: API.NoteLists = try Fixture.decode(Fixture.lists)
        #expect(lists.meetings.first?.kind == .meeting)
        #expect(lists.meetings.first?.meetingDate?.count == 10)

        let note: API.NoteDocumentEnvelope = try Fixture.decode(Fixture.note)
        #expect(note.note.role == .write)
        #expect(note.note.documentId != nil)

        let wiki: API.WikiTree = try Fixture.decode(Fixture.wiki)
        #expect(wiki.pages.contains { $0.isFolder })

        let page: API.WikiPageDetail = try Fixture.decode(Fixture.page)
        #expect(page.page.documentId != nil)

        let templates: API.NoteTemplateList = try Fixture.decode(Fixture.templates)
        #expect(templates.templates.allSatisfy { $0.isSystem })
    }

    @Test func notePatchSendsOnlySetFields() throws {
        func json(_ patch: API.NotePatch) throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return String(decoding: try encoder.encode(patch), as: UTF8.self)
        }
        #expect(try json(API.NotePatch(title: "Neu")) == #"{"title":"Neu"}"#)
        #expect(try json(API.NotePatch(pinned: true)) == #"{"pinned":true}"#)
        #expect(try json(API.NotePatch(taskId: .some(nil))) == #"{"taskId":null}"#)
    }
}

struct OutlineTests {
    @Test func buildsTreeInSidebarOrder() {
        let tree = Outline.build(
            [noteItem("b", order: 1), noteItem("a", order: 0), noteItem("a2", parent: "a", order: 1), noteItem("a1", parent: "a", order: 0)],
            parent: \.parentId, order: API.NoteItem.sidebarOrder
        )
        #expect(tree.map(\.id) == ["a", "b"])
        #expect(tree[0].children.map(\.id) == ["a1", "a2"])
        #expect(tree[1].childrenOrNil == nil)
        #expect(tree[0].flattened.map(\.id) == ["a", "a1", "a2"])
    }

    @Test func orphansAndCyclesStayVisible() {
        let tree = Outline.build(
            [noteItem("orphan", parent: "gone"), noteItem("x", parent: "y"), noteItem("y", parent: "x"), noteItem("self", parent: "self")],
            parent: \.parentId, order: API.NoteItem.sidebarOrder
        )
        let all = tree.flatMap(\.flattened).map(\.id)
        #expect(Set(all) == ["orphan", "x", "y", "self"])
        #expect(all.count == 4)
    }
}

struct MeetingSectionTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        c.firstWeekday = 2
        return c
    }

    @Test func groupsByPeriod() {
        // Thursday 26 Nov 2026, 10:00 Berlin.
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 10))!
        let sections = MeetingSections.group([
            noteItem("next-week", kind: .meeting, day: "2026-12-02"),
            noteItem("tomorrow", kind: .meeting, day: "2026-11-27"),
            noteItem("today", kind: .meeting, day: "2026-11-26"),
            noteItem("monday", kind: .meeting, day: "2026-11-23"),
            noteItem("last-friday", kind: .meeting, day: "2026-11-20"),
            noteItem("october", kind: .meeting, day: "2026-10-05"),
            noteItem("early-nov", kind: .meeting, day: "2026-11-03"),
            noteItem("undated", kind: .meeting),
        ], now: now, calendar: calendar)

        let nov = calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let oct = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!
        #expect(sections.map(\.period) == [.upcoming, .today, .thisWeek, .lastWeek, .month(nov), .month(oct), .undated])
        #expect(sections[0].meetings.map(\.id) == ["tomorrow", "next-week"])
        #expect(sections[2].meetings.map(\.id) == ["monday"])
        #expect(sections[3].meetings.map(\.id) == ["last-friday"])
    }
}

@MainActor
struct WissenStoreTests {
    private func store() -> WissenStore {
        let s = WissenStore(client: APIClient(baseURL: URL(string: "http://127.0.0.1:9")!, token: nil))
        s.apply(
            lists: API.NoteLists(
                quick: [noteItem("root", pinned: true), noteItem("child", parent: "root"), noteItem("grandchild", parent: "child"), noteItem("other", order: 1)],
                meetings: [noteItem("m1", kind: .meeting, day: "2026-11-25", project: "p1"), noteItem("m2", kind: .meeting, day: "2026-11-26")],
                shared: []
            ),
            wiki: [wikiNode("eng", folder: true), wikiNode("page", parent: "eng"), wikiNode("sub", parent: "eng", folder: true, order: 1), wikiNode("home", order: 1)]
        )
        return s
    }

    @Test func derivedViews() {
        let s = store()
        #expect(s.noteTree.map(\.id) == ["root", "other"])
        #expect(s.pinnedNotes.map(\.id) == ["root"])
        #expect(s.subtree(ofNote: "root").map(\.id) == ["root", "child", "grandchild"])
        #expect(s.subtree(ofNote: "child").map(\.id) == ["child", "grandchild"])
        #expect(s.meetings(forProject: "p1").map(\.id) == ["m1"])
        #expect(s.meetings(onDay: "2026-11-26").map(\.id) == ["m2"])
        #expect(s.wikiFolders.map { "\($0.folder.id)@\($0.depth)" } == ["eng@0", "sub@1"])
    }
}

struct DocumentBlockTests {
    private func text(_ t: String, _ marks: String...) -> DocumentNode {
        .text(t, marks: marks.isEmpty ? nil : marks.map { DocumentNode.Mark(type: $0) })
    }
    private func p(_ nodes: DocumentNode...) -> DocumentNode { DocumentNode(type: "paragraph", content: nodes) }
    private func item(_ type: String, checked: Bool? = nil, _ content: DocumentNode...) -> DocumentNode {
        DocumentNode(type: type, attrs: checked.map { ["checked": .bool($0)] }, content: content)
    }

    @Test func flattensStructureAndInlineStyles() {
        let link = DocumentNode.text("Link", marks: [.init(type: "link", attrs: ["href": .string("https://trackr.dev")])])
        let doc = DocumentNode(type: "doc", content: [
            DocumentNode(type: "heading", attrs: ["level": .number(2)], content: [text("Titel")]),
            p(text("fett", "bold"), text(" und "), text("kursiv", "italic"), DocumentNode(type: "hardBreak"), link),
            DocumentNode(type: "bulletList", content: [
                item("listItem", p(text("eins")), p(text("weiter")), DocumentNode(type: "orderedList", attrs: ["start": .number(3)], content: [
                    item("listItem", p(text("drei"))),
                ])),
            ]),
            DocumentNode(type: "taskList", content: [item("taskItem", checked: true, p(text("erledigt")))]),
            DocumentNode(type: "blockquote", content: [p(text("Zitat"))]),
            DocumentNode(type: "codeBlock", attrs: ["language": .string("swift")], content: [text("let a = 1")]),
            DocumentNode(type: "horizontalRule"),
            DocumentNode(type: "image", attrs: ["src": .string("/api/attachments/a1"), "alt": .string("Bild")]),
            DocumentNode(type: "fileAttachment", attrs: ["id": .string("f1"), "filename": .string("spec.pdf"), "size": .number(2048)]),
            DocumentNode(type: "futureNode", content: [text("bleibt lesbar")]),
        ])
        let blocks = doc.blocks

        #expect(blocks.map(\.kind) == [
            .heading(level: 2), .paragraph, .paragraph, .paragraph, .paragraph, .paragraph, .paragraph,
            .code(language: "swift"), .divider, .image(src: "/api/attachments/a1", alt: "Bild"),
            .file(id: "f1", filename: "spec.pdf", size: 2048), .paragraph,
        ])
        #expect(blocks[1].runs == [
            InlineRun("fett", styles: [.bold]), InlineRun(" und "), InlineRun("kursiv\n", styles: [.italic]),
            InlineRun("Link", link: "https://trackr.dev"),
        ])
        // List: marker, continuation, nested numbering from the list's start attr.
        #expect(blocks[2].marker == .bullet && blocks[2].depth == 0)
        #expect(blocks[3].marker == .continuation && blocks[3].plainText == "weiter")
        #expect(blocks[4].marker == .number(3) && blocks[4].depth == 1)
        #expect(blocks[5].marker == .task(checked: true))
        #expect(blocks[6].quoteDepth == 1)
        #expect(blocks[11].plainText == "bleibt lesbar")
        #expect(Set(blocks.map(\.id)).count == blocks.count)
    }

    @Test func tablesKeepRowsAndHeader() {
        let cell = { (type: String, t: String) in DocumentNode(type: type, content: [self.p(self.text(t))]) }
        let doc = DocumentNode(type: "doc", content: [DocumentNode(type: "table", content: [
            DocumentNode(type: "tableRow", content: [cell("tableHeader", "A"), cell("tableHeader", "B")]),
            DocumentNode(type: "tableRow", content: [cell("tableCell", "1"), cell("tableCell", "2")]),
        ])])
        guard case .table(let rows, let header) = doc.blocks.first?.kind else { Issue.record("no table"); return }
        #expect(header)
        #expect(rows.map { $0.map { $0.map(\.text).joined() } } == [["A", "B"], ["1", "2"]])
    }

    @Test func togglingATaskWritesThroughTheEngine() async throws {
        let doc = DocumentNode(type: "doc", content: [
            DocumentNode(type: "taskList", content: [
                item("taskItem", checked: false, p(text("offen")), DocumentNode(type: "taskList", content: [
                    item("taskItem", checked: false, p(text("verschachtelt"))),
                ])),
            ]),
        ])
        let nested = try #require(doc.blocks.first { $0.plainText == "verschachtelt" })
        let toggled = doc.togglingTask(forBlockAt: nested.path)
        #expect(toggled.blocks.first { $0.plainText == "verschachtelt" }?.marker == .task(checked: true))
        #expect(toggled.blocks.first { $0.plainText == "offen" }?.marker == .task(checked: false))
        // Not a task: unchanged.
        #expect(doc.togglingTask(forBlockAt: [0]) == doc)

        let engine = try CollabEngine()
        let h = try await engine.open()
        _ = try await engine.write(h, document: doc)
        let update = try await engine.write(h, document: toggled)
        #expect(update != nil)
        #expect(try await engine.read(h).blocks.first { $0.plainText == "verschachtelt" }?.marker == .task(checked: true))
    }
}
