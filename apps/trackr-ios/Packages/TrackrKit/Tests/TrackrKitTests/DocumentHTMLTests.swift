import Foundation
import Testing
@testable import TrackrKit

/// The read model as the web stores it: generateHTML of a document with
/// every node and mark, and that document as the editor holds it.
private enum Kitchen {
    static let html = #"""
<h2>Runbook</h2><p><strong>bold</strong> &amp; <em>italic</em> <code>code</code> <a target="_blank" rel="noopener noreferrer" href="https://trackr.dev">link</a><br>after &lt;break&gt;</p><p></p><ul><li><p>one</p><ul><li><p>nested</p></li></ul></li></ul><ol start="3"><li><p>third</p></li></ol><ul data-type="taskList"><li data-checked="true" data-type="taskItem"><label><input type="checkbox" checked="checked"><span></span></label><div><p>done</p></div></li><li data-checked="false" data-type="taskItem"><label><input type="checkbox"><span></span></label><div><p>open</p></div></li></ul><blockquote><p>quoted</p></blockquote><pre><code class="language-ts">const a = 1;
const b = "&lt;x&gt;";</code></pre><hr><table style="min-width: 50px;"><colgroup><col style="min-width: 25px;"><col style="min-width: 25px;"></colgroup><tbody><tr><th colspan="1" rowspan="1"><p>H</p></th><th colspan="1" rowspan="1"><p>I</p></th></tr><tr><td colspan="1" rowspan="1"><p>1</p></td><td colspan="1" rowspan="1"><p>2</p></td></tr></tbody></table><img class="wiki-image" src="/api/attachments/att1" alt="diagram"><a data-file-attachment="att2" data-filename="spec.pdf" data-size="2048" href="/api/attachments/att2/download" download="spec.pdf" class="wiki-file"><span class="wiki-file__name">spec.pdf</span><span class="wiki-file__size">2.0 KB</span></a><h3>Ende</h3>
"""#
    static let json = #"{"type":"doc","content":[{"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"Runbook"}]},{"type":"paragraph","content":[{"type":"text","marks":[{"type":"bold"}],"text":"bold"},{"type":"text","text":" & "},{"type":"text","marks":[{"type":"italic"}],"text":"italic"},{"type":"text","text":" "},{"type":"text","marks":[{"type":"code"}],"text":"code"},{"type":"text","text":" "},{"type":"text","marks":[{"type":"link","attrs":{"href":"https://trackr.dev","target":"_blank","rel":"noopener noreferrer","class":null,"title":null}}],"text":"link"},{"type":"hardBreak"},{"type":"text","text":"after <break>"}]},{"type":"paragraph"},{"type":"bulletList","content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"one"}]},{"type":"bulletList","content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"nested"}]}]}]}]}]},{"type":"orderedList","attrs":{"start":3,"type":null},"content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"third"}]}]}]},{"type":"taskList","content":[{"type":"taskItem","attrs":{"checked":true},"content":[{"type":"paragraph","content":[{"type":"text","text":"done"}]}]},{"type":"taskItem","attrs":{"checked":false},"content":[{"type":"paragraph","content":[{"type":"text","text":"open"}]}]}]},{"type":"blockquote","content":[{"type":"paragraph","content":[{"type":"text","text":"quoted"}]}]},{"type":"codeBlock","attrs":{"language":"ts"},"content":[{"type":"text","text":"const a = 1;\nconst b = \"<x>\";"}]},{"type":"horizontalRule"},{"type":"table","content":[{"type":"tableRow","content":[{"type":"tableHeader","attrs":{"colspan":1,"rowspan":1,"colwidth":null,"align":null},"content":[{"type":"paragraph","content":[{"type":"text","text":"H"}]}]},{"type":"tableHeader","attrs":{"colspan":1,"rowspan":1,"colwidth":null,"align":null},"content":[{"type":"paragraph","content":[{"type":"text","text":"I"}]}]}]},{"type":"tableRow","content":[{"type":"tableCell","attrs":{"colspan":1,"rowspan":1,"colwidth":null,"align":null},"content":[{"type":"paragraph","content":[{"type":"text","text":"1"}]}]},{"type":"tableCell","attrs":{"colspan":1,"rowspan":1,"colwidth":null,"align":null},"content":[{"type":"paragraph","content":[{"type":"text","text":"2"}]}]}]}]},{"type":"image","attrs":{"src":"/api/attachments/att1","alt":"diagram","title":null,"width":null,"height":null}},{"type":"fileAttachment","attrs":{"id":"att2","filename":"spec.pdf","size":2048}},{"type":"heading","attrs":{"level":3},"content":[{"type":"text","text":"Ende"}]}]}"#
}

struct DocumentHTMLTests {
    @Test func webEditorHTMLReadsBackToTheSameBlocks() throws {
        let expected = try JSONDecoder().decode(DocumentNode.self, from: Data(Kitchen.json.utf8))
        let parsed = DocumentHTML.parse(Kitchen.html)
        #expect(parsed.blocks == expected.blocks)
    }

    @Test func parsedDocumentsAreValidForTheEditor() async throws {
        // What we parse must be writable through the real schema.
        let engine = try CollabEngine()
        let h = try await engine.open()
        _ = try await engine.write(h, document: DocumentHTML.parse(Kitchen.html))
        #expect(try await engine.read(h).blocks == DocumentHTML.parse(Kitchen.html).blocks)
    }

    @Test func toleratesOlderHandWrittenHTML() {
        let html = """
        <h1>Titel</h1>
        <p>
          Erste Zeile mit <b>fett</b> &amp; <i>kursiv</i>&nbsp;und &#8222;Zitat&#8220;
        </p>
        <div><h5>Klein</h5><ul>
          <li>ohne p</li>
          <li><p>mit p</p></li>
        </ul></div>
        <!-- Kommentar -->
        Loser Text
        """
        let blocks = DocumentHTML.parse(html).blocks
        #expect(blocks.map(\.kind) == [.heading(level: 1), .paragraph, .heading(level: 3), .paragraph, .paragraph, .paragraph])
        #expect(blocks[1].plainText == "Erste Zeile mit fett & kursiv\u{00A0}und „Zitat“")
        #expect(blocks[1].runs.first { $0.text == "fett" }?.styles == [.bold])
        #expect(blocks[3].marker == .bullet && blocks[3].plainText == "ohne p")
        #expect(blocks[4].plainText == "mit p")
        #expect(blocks[5].plainText == "Loser Text")
    }

    @Test func emptyAndBrokenInputDoesNotCrash() {
        #expect(DocumentHTML.parse("").blocks.isEmpty)
        #expect(DocumentHTML.parse("<p>offen <strong>nie zu").blocks.first?.plainText == "offen nie zu")
        #expect(DocumentHTML.parse("</p></div>Text<").blocks.first?.plainText == "Text<")
    }
}
