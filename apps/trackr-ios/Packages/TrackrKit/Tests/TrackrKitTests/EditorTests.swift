import Foundation
import Testing
@testable import TrackrKit

private let kitchenJSON = #"{"type":"doc","content":[{"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"Runbook"}]},{"type":"paragraph","content":[{"type":"text","marks":[{"type":"bold"}],"text":"bold"},{"type":"text","text":" & "},{"type":"text","marks":[{"type":"italic"}],"text":"italic"},{"type":"text","text":" "},{"type":"text","marks":[{"type":"code"}],"text":"code"},{"type":"text","text":" "},{"type":"text","marks":[{"type":"link","attrs":{"href":"https://trackr.dev","target":"_blank","rel":"noopener noreferrer","class":null,"title":null}}],"text":"link"},{"type":"hardBreak"},{"type":"text","text":"after <break>"}]},{"type":"paragraph"},{"type":"bulletList","content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"one"}]},{"type":"bulletList","content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"nested"}]}]}]}]}]},{"type":"orderedList","attrs":{"start":3,"type":null},"content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"third"}]}]}]},{"type":"taskList","content":[{"type":"taskItem","attrs":{"checked":true},"content":[{"type":"paragraph","content":[{"type":"text","text":"done"}]}]},{"type":"taskItem","attrs":{"checked":false},"content":[{"type":"paragraph","content":[{"type":"text","text":"open"}]}]}]},{"type":"blockquote","content":[{"type":"paragraph","content":[{"type":"text","text":"quoted"}]}]},{"type":"codeBlock","attrs":{"language":"ts"},"content":[{"type":"text","text":"const a = 1;\nconst b = \"<x>\";"}]},{"type":"horizontalRule"},{"type":"table","content":[{"type":"tableRow","content":[{"type":"tableHeader","attrs":{"colspan":1,"rowspan":1,"colwidth":null,"align":null},"content":[{"type":"paragraph","content":[{"type":"text","text":"H"}]}]},{"type":"tableHeader","attrs":{"colspan":1,"rowspan":1,"colwidth":null,"align":null},"content":[{"type":"paragraph","content":[{"type":"text","text":"I"}]}]}]},{"type":"tableRow","content":[{"type":"tableCell","attrs":{"colspan":1,"rowspan":1,"colwidth":null,"align":null},"content":[{"type":"paragraph","content":[{"type":"text","text":"1"}]}]},{"type":"tableCell","attrs":{"colspan":1,"rowspan":1,"colwidth":null,"align":null},"content":[{"type":"paragraph","content":[{"type":"text","text":"2"}]}]}]}]},{"type":"image","attrs":{"src":"/api/attachments/att1","alt":"diagram","title":null,"width":null,"height":null}},{"type":"fileAttachment","attrs":{"id":"att2","filename":"spec.pdf","size":2048}},{"type":"heading","attrs":{"level":3},"content":[{"type":"text","text":"Ende"}]}]}"#

private func p(_ text: String) -> DocumentNode { DocumentNode(type: "paragraph", content: text.isEmpty ? nil : [.text(text)]) }
private func doc(_ blocks: DocumentNode...) -> DocumentNode { DocumentNode(type: "doc", content: blocks) }
private func list(_ type: String, _ items: [[DocumentNode]], checked: [Bool]? = nil) -> DocumentNode {
    DocumentNode(type: type, content: items.enumerated().map { i, content in
        DocumentNode(type: type == "taskList" ? "taskItem" : "listItem",
                     attrs: type == "taskList" ? ["checked": .bool(checked?[i] ?? false)] : nil, content: content)
    })
}

/// Text ↔ document helpers that also prove validity against the web schema.
private struct Harness {
    let engine: CollabEngine
    let text: NSMutableAttributedString

    init(_ document: DocumentNode) throws {
        engine = try CollabEngine()
        text = NSMutableAttributedString(attributedString: EditorText.attributed(from: document))
    }

    func document() -> DocumentNode { EditorText.document(from: text) }

    /// Writes through the real schema; throws if the editor made an invalid tree.
    func valid() async throws -> DocumentNode {
        let h = try await engine.open()
        _ = try await engine.write(h, document: document())
        return try await engine.read(h)
    }

    func location(of needle: String, offset: Int = 0) -> Int {
        (text.string as NSString).range(of: needle).location + offset
    }

    var summary: [String] {
        document().blocks.map { b in
            let marker: String = switch b.marker {
            case .none: ""
            case .bullet: "• "
            case .number(let n): "\(n). "
            case .task(let c): c ? "[x] " : "[ ] "
            case .continuation: "  "
            }
            let kind: String = if case .heading(let l) = b.kind { "h\(l) " } else { "" }
            return String(repeating: "  ", count: b.depth) + String(repeating: "> ", count: b.quoteDepth) + marker + kind + b.plainText
        }
    }
}

struct EditorTextTests {
    @Test func everyNodeRoundTripsThroughText() async throws {
        let original = try JSONDecoder().decode(DocumentNode.self, from: Data(kitchenJSON.utf8))
        let engine = try CollabEngine()
        let a = try await engine.open()
        _ = try await engine.write(a, document: original)
        let expected = try await engine.read(a)

        let h = try Harness(expected)
        #expect(try await h.valid() == expected)
    }

    @Test func neighbouringListsStaySeparate() async throws {
        let original = doc(list("bulletList", [[p("a")]]), list("bulletList", [[p("b")]]))
        let h = try Harness(original)
        let roundTrip = try await h.valid()
        #expect(roundTrip.content?.count == 2)
    }

    @Test func emptyDocumentIsOneEmptyParagraph() async throws {
        let h = try Harness(DocumentNode(type: "doc"))
        #expect(h.text.string == "\u{200B}")
        #expect(try await h.valid().content?.first?.type == "paragraph")
    }
}

struct EditorCommandTests {
    @Test func returnInAListMakesANewItemAndLeavesOnAnEmptyOne() async throws {
        let h = try Harness(doc(list("bulletList", [[p("eins")]])))
        var sel = EditorCommands.splitParagraph(h.text, selection: NSRange(location: h.location(of: "eins", offset: 4), length: 0))
        h.text.insert(NSAttributedString(string: "zwei", attributes: h.text.attributes(at: sel.location, effectiveRange: nil)), at: sel.location)
        EditorCommands.normalize(h.text, selection: sel)
        #expect(h.summary == ["• eins", "• zwei"])

        sel = EditorCommands.splitParagraph(h.text, selection: NSRange(location: h.location(of: "zwei", offset: 4), length: 0))
        #expect(h.summary == ["• eins", "• zwei", "• "])
        _ = EditorCommands.splitParagraph(h.text, selection: sel)
        #expect(h.summary == ["• eins", "• zwei", ""])
        _ = try await h.valid()
    }

    @Test func returnSplitsTheItemAndCarriesNestedContent() async throws {
        let nested = list("bulletList", [[p("kind")]])
        let h = try Harness(doc(list("bulletList", [[p("vorher nachher"), nested]])))
        _ = EditorCommands.splitParagraph(h.text, selection: NSRange(location: h.location(of: " nachher"), length: 0))
        #expect(h.summary == ["• vorher", "•  nachher", "  • kind"])
        _ = try await h.valid()
    }

    @Test func returnAtTheEndOfAHeadingContinuesAsText() async throws {
        let h = try Harness(doc(DocumentNode(type: "heading", attrs: ["level": .number(2)], content: [.text("Titel")])))
        _ = EditorCommands.splitParagraph(h.text, selection: NSRange(location: 5, length: 0))
        let blocks = h.document().blocks
        #expect(blocks.map(\.kind) == [.heading(level: 2), .paragraph])
        _ = try await h.valid()
    }

    @Test func returnInCodeIsALineBreak() async throws {
        let h = try Harness(doc(DocumentNode(type: "codeBlock", content: [.text("a")])))
        _ = EditorCommands.splitParagraph(h.text, selection: NSRange(location: 1, length: 0))
        let code = try await h.valid().content?.first
        #expect(code?.type == "codeBlock")
        #expect(code?.plainText == "a\n")
    }

    @Test func backspaceAtAnItemStartLiftsIt() async throws {
        let h = try Harness(doc(list("bulletList", [[p("oben"), list("bulletList", [[p("unten")]])]])))
        #expect(h.summary == ["• oben", "  • unten"])
        _ = EditorCommands.joinBackward(h.text, at: h.location(of: "unten"))
        #expect(h.summary == ["• oben", "• unten"])
        _ = EditorCommands.joinBackward(h.text, at: h.location(of: "unten"))
        #expect(h.summary == ["• oben", "unten"])
        _ = try await h.valid()
        // In plain text it's a normal merge.
        #expect(EditorCommands.joinBackward(h.text, at: h.location(of: "unten")) == nil)
    }

    @Test func indentAndOutdentAreInverse() async throws {
        let original = doc(list("bulletList", [[p("a")], [p("b")], [p("c")]]))
        let h = try Harness(original)
        EditorCommands.indent(h.text, range: NSRange(location: h.location(of: "b"), length: 0))
        #expect(h.summary == ["• a", "  • b", "• c"])
        _ = try await h.valid()
        EditorCommands.indent(h.text, range: NSRange(location: h.location(of: "c"), length: 0))
        #expect(h.summary == ["• a", "  • b", "  • c"])
        EditorCommands.outdent(h.text, range: NSRange(location: h.location(of: "b"), length: 0))
        // c follows b back up, nested under it.
        #expect(h.summary == ["• a", "• b", "  • c"])
        _ = try await h.valid()
    }

    @Test func listsToggleOnSwitchAndOff() async throws {
        let h = try Harness(doc(p("eins"), p("zwei")))
        let all = NSRange(location: 0, length: h.text.length)
        EditorCommands.toggleList(.bulletList, h.text, range: all)
        #expect(h.summary == ["• eins", "• zwei"])
        #expect(try await h.valid().content?.count == 1)
        EditorCommands.toggleList(.orderedList, h.text, range: NSRange(location: 0, length: 0))
        #expect(h.summary == ["1. eins", "2. zwei"])
        EditorCommands.toggleList(.taskList, h.text, range: all)
        #expect(h.summary == ["[ ] eins", "[ ] zwei"])
        _ = try await h.valid()
        EditorCommands.toggleTask(h.text, paragraphAt: h.location(of: "zwei"))
        #expect(h.summary == ["[ ] eins", "[x] zwei"])
        EditorCommands.toggleList(.taskList, h.text, range: all)
        #expect(h.summary == ["eins", "zwei"])
        _ = try await h.valid()
    }

    @Test func quotesAndHeadingsToggle() async throws {
        let h = try Harness(doc(p("Satz")))
        EditorCommands.toggleQuote(h.text, range: NSRange(location: 0, length: 0))
        #expect(h.summary == ["> Satz"])
        EditorCommands.setTextblock(.heading(2), h.text, range: NSRange(location: 0, length: 0))
        #expect(h.summary == ["> h2 Satz"])
        _ = try await h.valid()
        EditorCommands.setTextblock(.heading(2), h.text, range: NSRange(location: 0, length: 0))
        EditorCommands.toggleQuote(h.text, range: NSRange(location: 0, length: 0))
        #expect(h.summary == ["Satz"])
    }

    @Test func markdownShortcuts() async throws {
        for (typed, expected) in [("-", "• "), ("1.", "1. "), ("4.", "4. "), ("[]", "[ ] "), ("[x]", "[x] "), ("##", "h2 "), (">", "> ")] {
            let h = try Harness(doc(p(typed + "Text")))
            let sel = EditorCommands.markdownShortcut(h.text, at: typed.count)
            #expect(sel != nil, "\(typed)")
            #expect(h.summary == [expected + "Text"], "\(typed)")
            _ = try await h.valid()
        }
        let plain = try Harness(doc(p("ab")))
        #expect(EditorCommands.markdownShortcut(plain.text, at: 2) == nil)
    }

    @Test func marksToggleOverARange() async throws {
        let h = try Harness(doc(p("fett und normal")))
        EditorCommands.toggleMark("bold", h.text, range: NSRange(location: 0, length: 4))
        #expect(EditorCommands.isMarked("bold", h.text, range: NSRange(location: 0, length: 4)))
        let runs = try await h.valid().blocks.first?.runs
        #expect(runs == [InlineRun("fett", styles: [.bold]), InlineRun(" und normal")])
        EditorCommands.toggleMark("bold", h.text, range: NSRange(location: 0, length: 4))
        #expect(try await h.valid().blocks.first?.runs == [InlineRun("fett und normal")])
    }

    @Test func orderedNumbersFollowItems() {
        let text = EditorText.attributed(from: doc(DocumentNode(type: "orderedList", attrs: ["start": .number(3)], content: [
            DocumentNode(type: "listItem", content: [p("a"), p("a weiter")]),
            DocumentNode(type: "listItem", content: [p("b")]),
        ])))
        #expect(EditorCommands.ordinals(EditorText.paragraphs(of: text)) == [0: 3, 2: 4])
    }

    @Test func openTodosBecomeLinkedTicked() async throws {
        let h = try Harness(doc(
            p("Agenda"),
            list("taskList", [[p("Angebot schicken")], [p("schon erledigt")], [p("")], [p("Termin klären")]],
                 checked: [false, true, false, false])
        ))
        let todos = EditorCommands.openTodos(h.text)
        #expect(todos.map(\.text) == ["Angebot schicken", "Termin klären"])

        let link = EditorCommands.TodoLink(itemID: todos[1].itemID, label: "WEB-12", href: "/tasks?task=WEB-12")
        #expect(EditorCommands.completeTodo(h.text, link))
        #expect(h.summary == ["Agenda", "[ ] Angebot schicken", "[x] schon erledigt", "[ ] ", "[x] Termin klären  ·  WEB-12"])
        #expect(EditorCommands.openTodos(h.text).map(\.text) == ["Angebot schicken"])

        // The key is a link to the task, and the tree stays valid.
        let range = (h.text.string as NSString).range(of: "WEB-12")
        let marks = h.text.attribute(.trackrMarks, at: range.location, effectiveRange: nil) as? MarksAttribute
        #expect(marks?.link == "/tasks?task=WEB-12")
        _ = try await h.valid()

        // A to-do edited away meanwhile is skipped.
        #expect(!EditorCommands.completeTodo(h.text, .init(itemID: "gone", label: "X-1", href: "/")))
    }
}

struct EditorRebaseTests {
    @Test func aNewItemRebasedOntoAFreshConversionStaysInItsList() async throws {
        let original = doc(list("bulletList", [[p("eins")], [p("zwei")]]))
        let mine = NSMutableAttributedString(attributedString: EditorText.attributed(from: original))
        let sel = EditorCommands.splitParagraph(mine, selection: NSRange(location: (mine.string as NSString).length, length: 0))
        mine.replaceCharacters(in: sel, with: NSAttributedString(string: "drei", attributes: mine.attributes(at: sel.location, effectiveRange: nil)))
        EditorCommands.normalize(mine, selection: sel)

        // Someone else's version arrives (same content, fresh container ids);
        // splice my new paragraph onto it as the editor's rebase does.
        let theirs = NSMutableAttributedString(attributedString: EditorText.attributed(from: original))
        let map = EditorText.containerIDMap(from: mine, to: theirs)
        let insertionStart = (theirs.string as NSString).length
        let tail = mine.attributedSubstring(from: NSRange(location: insertionStart, length: (mine.string as NSString).length - insertionStart))
        theirs.append(tail)
        EditorText.remapContainers(theirs, in: NSRange(location: insertionStart, length: tail.length), using: map)

        let merged = EditorText.document(from: theirs)
        #expect(merged.content?.count == 1)
        #expect(merged.blocks.map(\.plainText) == ["eins", "zwei", "drei"])
    }
}
