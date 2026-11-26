//
//  The stored read model (`bodyHtml`, what the web editor's generateHTML
//  writes) back into a DocumentNode, so a document can be drawn natively
//  before the live connection is up — or without one. It reads Tiptap's
//  markup (lists, task items, tables, file chips, marks) and tolerates older
//  hand-written wiki HTML (whitespace between tags, h4–h6, b/i/del, divs).
//

import Foundation

public enum DocumentHTML {
    public static func parse(_ html: String) -> DocumentNode {
        let root = Element(name: "#root")
        var stack = [root]
        for token in tokenize(html) {
            switch token {
            case .text(let text):
                stack.last!.children.append(.text(text))
            case .open(let name, let attrs, let selfClosing):
                let element = Element(name: name, attrs: attrs)
                stack.last!.children.append(.element(element))
                if !selfClosing && !voidElements.contains(name) { stack.append(element) }
            case .close(let name):
                // Close up to the matching element; ignore stray closers.
                if let index = stack.lastIndex(where: { $0.name == name }), index > 0 {
                    stack.removeSubrange(index...)
                }
            }
        }
        return DocumentNode(type: "doc", content: blocks(root.children))
    }

    // MARK: - DOM

    private final class Element {
        let name: String
        let attrs: [String: String]
        var children: [Child] = []

        init(name: String, attrs: [String: String] = [:]) {
            self.name = name
            self.attrs = attrs
        }

        var textContent: String {
            children.map { child in
                switch child {
                case .text(let t): t
                case .element(let e): e.name == "br" ? "\n" : e.textContent
                }
            }.joined()
        }

        func first(_ name: String) -> Element? {
            for case .element(let e) in children where e.name == name { return e }
            return nil
        }
    }

    private enum Child {
        case text(String)
        case element(Element)
    }

    private static let voidElements: Set<String> = ["br", "hr", "img", "input", "col", "meta", "link", "source"]
    private static let blockNames: Set<String> = [
        "p", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "blockquote", "pre", "hr", "table",
        "div", "section", "article", "figure", "img",
    ]

    // MARK: - Blocks

    private static func blocks(_ children: [Child]) -> [DocumentNode] {
        var out: [DocumentNode] = []
        var pendingInline: [Child] = []

        func flushInline() {
            defer { pendingInline = [] }
            let runs = inline(pendingInline, marks: [])
            if runs.contains(where: { $0.type != "text" || !($0.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                out.append(DocumentNode(type: "paragraph", content: trimmed(runs)))
            }
        }

        for child in children {
            guard case .element(let e) = child, isBlock(e) else {
                pendingInline.append(child)
                continue
            }
            flushInline()
            out += block(e)
        }
        flushInline()
        return out
    }

    private static func isBlock(_ e: Element) -> Bool {
        blockNames.contains(e.name) || e.attrs["data-file-attachment"] != nil
    }

    private static func block(_ e: Element) -> [DocumentNode] {
        if let id = e.attrs["data-file-attachment"] {
            return [DocumentNode(type: "fileAttachment", attrs: [
                "id": .string(id),
                "filename": .string(e.attrs["data-filename"] ?? e.textContent),
                "size": .number(Double(e.attrs["data-size"] ?? "") ?? 0),
            ])]
        }
        switch e.name {
        case "p":
            return [paragraph(e.children)]
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = min(3, Int(e.name.dropFirst()) ?? 1)
            return [DocumentNode(type: "heading", attrs: ["level": .number(Double(level))], content: nonEmpty(trimmed(inline(e.children, marks: []))))]
        case "ul" where e.attrs["data-type"] == "taskList":
            return [DocumentNode(type: "taskList", content: listItems(e) { item in
                let body = item.first("div")?.children ?? item.children.filter {
                    if case .element(let l) = $0 { return l.name != "label" } else { return true }
                }
                return DocumentNode(type: "taskItem", attrs: ["checked": .bool(item.attrs["data-checked"] == "true")],
                                    content: itemContent(body))
            })]
        case "ul":
            return [DocumentNode(type: "bulletList", content: listItems(e) { DocumentNode(type: "listItem", content: itemContent($0.children)) })]
        case "ol":
            let start = Double(e.attrs["start"] ?? "") ?? 1
            return [DocumentNode(type: "orderedList", attrs: ["start": .number(start)],
                                 content: listItems(e) { DocumentNode(type: "listItem", content: itemContent($0.children)) })]
        case "li":
            return [DocumentNode(type: "bulletList", content: [DocumentNode(type: "listItem", content: itemContent(e.children))])]
        case "blockquote":
            let inner = blocks(e.children)
            return [DocumentNode(type: "blockquote", content: inner.isEmpty ? [DocumentNode(type: "paragraph")] : inner)]
        case "pre":
            let code = e.first("code")
            let language = code?.attrs["class"]?.split(separator: " ")
                .first { $0.hasPrefix("language-") }.map { String($0.dropFirst("language-".count)) }
            let text = (code ?? e).textContent
            return [DocumentNode(type: "codeBlock", attrs: ["language": language.map(AttrValue.string) ?? .null],
                                 content: text.isEmpty ? nil : [.text(text)])]
        case "hr":
            return [DocumentNode(type: "horizontalRule")]
        case "img":
            var attrs: [String: AttrValue] = ["src": .string(e.attrs["src"] ?? "")]
            if let alt = e.attrs["alt"] { attrs["alt"] = .string(alt) }
            if let title = e.attrs["title"] { attrs["title"] = .string(title) }
            return [DocumentNode(type: "image", attrs: attrs)]
        case "table":
            let rows = descendants(e, named: "tr").map { tr in
                DocumentNode(type: "tableRow", content: tr.children.compactMap { child -> DocumentNode? in
                    guard case .element(let cell) = child, cell.name == "td" || cell.name == "th" else { return nil }
                    let inner = blocks(cell.children)
                    return DocumentNode(type: cell.name == "th" ? "tableHeader" : "tableCell",
                                        content: inner.isEmpty ? [DocumentNode(type: "paragraph")] : inner)
                })
            }
            return rows.isEmpty ? [] : [DocumentNode(type: "table", content: rows)]
        default:
            // div, section, figure …: their children are the blocks.
            return blocks(e.children)
        }
    }

    private static func paragraph(_ children: [Child]) -> DocumentNode {
        DocumentNode(type: "paragraph", content: nonEmpty(trimmed(inline(children, marks: []))))
    }

    private static func listItems(_ list: Element, _ make: (Element) -> DocumentNode) -> [DocumentNode] {
        list.children.compactMap { child in
            guard case .element(let li) = child, li.name == "li" else { return nil }
            return make(li)
        }
    }

    /// A list item's content: blocks, with loose inline text wrapped in a paragraph
    /// (the schema wants the item to start with one).
    private static func itemContent(_ children: [Child]) -> [DocumentNode] {
        var content = blocks(children)
        if content.first?.type != "paragraph" { content.insert(DocumentNode(type: "paragraph"), at: 0) }
        return content
    }

    private static func descendants(_ e: Element, named name: String) -> [Element] {
        e.children.flatMap { child -> [Element] in
            guard case .element(let c) = child else { return [] }
            return c.name == name ? [c] : descendants(c, named: name)
        }
    }

    // MARK: - Inline

    private static func inline(_ children: [Child], marks: [DocumentNode.Mark]) -> [DocumentNode] {
        var out: [DocumentNode] = []
        for child in children {
            switch child {
            case .text(let raw):
                let text = raw.replacingOccurrences(of: "[ \\t\\n\\r\\f]+", with: " ", options: .regularExpression)
                guard !text.isEmpty else { continue }
                out.append(.text(text, marks: marks.isEmpty ? nil : marks))
            case .element(let e):
                switch e.name {
                case "br":
                    out.append(DocumentNode(type: "hardBreak"))
                case "label", "input", "colgroup", "style", "script":
                    continue
                default:
                    out += inline(e.children, marks: marks + mark(for: e))
                }
            }
        }
        return merged(out)
    }

    private static func mark(for e: Element) -> [DocumentNode.Mark] {
        switch e.name {
        case "strong", "b": [.init(type: "bold")]
        case "em", "i": [.init(type: "italic")]
        case "s", "del", "strike": [.init(type: "strike")]
        case "u": [.init(type: "underline")]
        case "code": [.init(type: "code")]
        case "a":
            if let href = e.attrs["href"] { [.init(type: "link", attrs: ["href": .string(href)])] } else { [] }
        default: []
        }
    }

    /// Adjacent text with the same marks becomes one node.
    private static func merged(_ nodes: [DocumentNode]) -> [DocumentNode] {
        var out: [DocumentNode] = []
        for node in nodes {
            if node.type == "text", let last = out.last, last.type == "text", last.marks == node.marks {
                out[out.count - 1].text = (last.text ?? "") + (node.text ?? "")
            } else {
                out.append(node)
            }
        }
        return out
    }

    /// Whitespace from markup indentation shouldn't lead or trail a block.
    private static func trimmed(_ nodes: [DocumentNode]) -> [DocumentNode] {
        var nodes = nodes
        if let first = nodes.first, first.type == "text" {
            nodes[0].text = String((first.text ?? "").drop { $0 == " " })
            if nodes[0].text?.isEmpty == true { nodes.removeFirst() }
        }
        if let last = nodes.last, last.type == "text" {
            var text = last.text ?? ""
            while text.hasSuffix(" ") { text.removeLast() }
            if text.isEmpty { nodes.removeLast() } else { nodes[nodes.count - 1].text = text }
        }
        return nodes
    }

    private static func nonEmpty(_ nodes: [DocumentNode]) -> [DocumentNode]? {
        nodes.isEmpty ? nil : nodes
    }

    // MARK: - Tokens

    private enum Token {
        case text(String)
        case open(String, [String: String], selfClosing: Bool)
        case close(String)
    }

    private static func tokenize(_ html: String) -> [Token] {
        var tokens: [Token] = []
        var i = html.startIndex
        var text = ""

        // Code blocks read their raw text (whitespace intact); only inline
        // text collapses whitespace later.
        func flushText() {
            guard !text.isEmpty else { return }
            tokens.append(.text(decodeEntities(text)))
            text = ""
        }

        while i < html.endIndex {
            let c = html[i]
            guard c == "<" else {
                text.append(c)
                i = html.index(after: i)
                continue
            }
            // Comments and doctypes.
            if html[i...].hasPrefix("<!--") {
                flushText()
                i = html[i...].range(of: "-->")?.upperBound ?? html.endIndex
                continue
            }
            guard let end = html[i...].firstIndex(of: ">") else {
                text.append(contentsOf: html[i...])
                break
            }
            let inner = html[html.index(after: i)..<end]
            i = html.index(after: end)
            if inner.hasPrefix("!") || inner.hasPrefix("?") { continue }
            flushText()
            if inner.hasPrefix("/") {
                tokens.append(.close(inner.dropFirst().trimmingCharacters(in: .whitespaces).lowercased()))
                continue
            }
            let selfClosing = inner.hasSuffix("/")
            let body = selfClosing ? inner.dropLast() : inner[...]
            let nameEnd = body.firstIndex { $0 == " " || $0 == "\n" || $0 == "\t" } ?? body.endIndex
            let name = body[..<nameEnd].lowercased()
            tokens.append(.open(name, attributes(body[nameEnd...]), selfClosing: selfClosing))
        }
        flushText()
        return tokens
    }

    private static func attributes(_ s: Substring) -> [String: String] {
        var attrs: [String: String] = [:]
        var i = s.startIndex
        while i < s.endIndex {
            while i < s.endIndex, s[i].isWhitespace { i = s.index(after: i) }
            let nameStart = i
            while i < s.endIndex, !s[i].isWhitespace, s[i] != "=" { i = s.index(after: i) }
            let name = s[nameStart..<i].lowercased()
            guard !name.isEmpty else { break }
            while i < s.endIndex, s[i].isWhitespace { i = s.index(after: i) }
            guard i < s.endIndex, s[i] == "=" else {
                attrs[name] = ""
                continue
            }
            i = s.index(after: i)
            while i < s.endIndex, s[i].isWhitespace { i = s.index(after: i) }
            var value = ""
            if i < s.endIndex, s[i] == "\"" || s[i] == "'" {
                let quote = s[i]
                i = s.index(after: i)
                let valueStart = i
                while i < s.endIndex, s[i] != quote { i = s.index(after: i) }
                value = String(s[valueStart..<i])
                if i < s.endIndex { i = s.index(after: i) }
            } else {
                let valueStart = i
                while i < s.endIndex, !s[i].isWhitespace { i = s.index(after: i) }
                value = String(s[valueStart..<i])
            }
            attrs[name] = decodeEntities(value)
        }
        return attrs
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "#39": "'", "nbsp": "\u{00A0}",
        "ndash": "–", "mdash": "—", "hellip": "…", "laquo": "«", "raquo": "»", "bdquo": "„", "ldquo": "“", "rdquo": "”",
        "lsquo": "‘", "rsquo": "’", "auml": "ä", "ouml": "ö", "uuml": "ü", "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß", "euro": "€",
    ]

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "&", let semi = s[i...].prefix(12).firstIndex(of: ";") {
                let entity = String(s[s.index(after: i)..<semi])
                var replacement: String?
                if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
                    replacement = UInt32(entity.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                } else if entity.hasPrefix("#") {
                    replacement = named[entity] ?? UInt32(entity.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                } else {
                    replacement = named[entity]
                }
                if let replacement {
                    out += replacement
                    i = s.index(after: semi)
                    continue
                }
            }
            out.append(s[i])
            i = s.index(after: i)
        }
        return out
    }
}
