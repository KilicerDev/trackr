//
//  A document as editable text, and back.
//
//  The editor edits one attributed string: every leaf block (paragraph,
//  heading, code block) is one paragraph of text, separated by "\n". What
//  can't be text (image, file, table, rule) is one U+FFFC character in a
//  paragraph of its own and carries its original node untouched.
//
//  Structure rides on the text as attributes, so the text view's own
//  editing (typing, deleting, pasting, autocorrect) keeps it:
//    • `.trackrBlock` (BlockAttribute) on every character of a paragraph,
//      its "\n" included: the leaf block's type and the chain of containers
//      it sits in (blockquote, lists, list items) with stable ids, so
//      consecutive paragraphs in the same list item regroup exactly.
//    • `.trackrMarks` (MarksAttribute) on text: bold, link, …
//
//  Hard breaks are U+2028 (a line break inside the paragraph). An empty
//  last paragraph holds a U+200B so its attributes have a place to live;
//  zero-width spaces are dropped when converting back.
//
//  The UI layer adds fonts and paragraph styles on top; conversion back
//  only reads the two keys above.
//

import Foundation

extension NSAttributedString.Key {
    public static let trackrBlock = NSAttributedString.Key("trackr.block")
    public static let trackrMarks = NSAttributedString.Key("trackr.marks")
}

public enum EditorChar {
    public static let hardBreak: Character = "\u{2028}"
    public static let object: Character = "\u{FFFC}"
    public static let placeholder: Character = "\u{200B}"
}

// MARK: - Block structure

/// One container a paragraph sits in. `id` tells "the same list item as the
/// paragraph before" from "a new item of the same kind".
public struct BlockContainer: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case blockquote, bulletList, orderedList, taskList, listItem, taskItem

        public var isList: Bool { self == .bulletList || self == .orderedList || self == .taskList }
        public var isItem: Bool { self == .listItem || self == .taskItem }

        var nodeType: String { rawValue }
    }

    public var kind: Kind
    public var id: String
    public var attrs: [String: AttrValue]?

    public init(_ kind: Kind, id: String = BlockContainer.newID(), attrs: [String: AttrValue]? = nil) {
        self.kind = kind
        self.id = id
        self.attrs = attrs
    }

    public static func newID() -> String { UUID().uuidString }

    public var isChecked: Bool { attrs?["checked"]?.bool ?? false }
}

public enum Textblock: Hashable, Sendable {
    case paragraph
    case heading(Int)
    case code(language: String?)
    /// A non-text block, kept as it came.
    case atom(DocumentNode)

    public var isAtom: Bool { if case .atom = self { true } else { false } }
}

public final class BlockAttribute: NSObject, Sendable {
    public let textblock: Textblock
    /// Outermost first.
    public let containers: [BlockContainer]

    public init(_ textblock: Textblock, containers: [BlockContainer] = []) {
        self.textblock = textblock
        self.containers = containers
    }

    public func with(textblock: Textblock? = nil, containers: [BlockContainer]? = nil) -> BlockAttribute {
        BlockAttribute(textblock ?? self.textblock, containers: containers ?? self.containers)
    }

    /// The innermost list item, if any.
    public var item: BlockContainer? { containers.last { $0.kind.isItem } }
    /// The innermost list, if any.
    public var list: BlockContainer? { containers.last { $0.kind.isList } }
    public var listDepth: Int { containers.filter { $0.kind.isList }.count }
    public var quoteDepth: Int { containers.filter { $0.kind == .blockquote }.count }

    public override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? BlockAttribute else { return false }
        return textblock == other.textblock && containers == other.containers
    }

    public override var hash: Int {
        var h = Hasher()
        h.combine(textblock)
        h.combine(containers)
        return h.finalize()
    }
}

public final class MarksAttribute: NSObject, Sendable {
    public let marks: [DocumentNode.Mark]

    public init(_ marks: [DocumentNode.Mark]) {
        self.marks = marks.sorted { $0.type < $1.type }
    }

    public func has(_ type: String) -> Bool { marks.contains { $0.type == type } }
    public var link: String? { marks.first { $0.type == "link" }?.attrs?["href"]?.string }

    public override func isEqual(_ object: Any?) -> Bool {
        (object as? MarksAttribute)?.marks == marks
    }

    public override var hash: Int { marks.hashValue }
}

// MARK: - Conversion

public enum EditorText {
    private static let containerTypes: [String: BlockContainer.Kind] = [
        "blockquote": .blockquote, "bulletList": .bulletList, "orderedList": .orderedList,
        "taskList": .taskList, "listItem": .listItem, "taskItem": .taskItem,
    ]

    // MARK: Document → text

    public static func attributed(from doc: DocumentNode) -> NSAttributedString {
        var paragraphs: [(BlockAttribute, NSAttributedString)] = []

        func walk(_ node: DocumentNode, path: [BlockContainer]) {
            if let kind = containerTypes[node.type] {
                let container = BlockContainer(kind, attrs: node.attrs)
                for child in node.content ?? [] { walk(child, path: path + [container]) }
                // An empty container still needs a paragraph to exist in text.
                if (node.content ?? []).isEmpty { paragraphs.append((BlockAttribute(.paragraph, containers: path + [container]), .init())) }
                return
            }
            switch node.type {
            case "paragraph":
                paragraphs.append((BlockAttribute(.paragraph, containers: path), inline(node.content ?? [], code: false)))
            case "heading":
                paragraphs.append((BlockAttribute(.heading(node.attrs?["level"]?.int ?? 1), containers: path),
                                   inline(node.content ?? [], code: false)))
            case "codeBlock":
                paragraphs.append((BlockAttribute(.code(language: node.attrs?["language"]?.string), containers: path),
                                   inline(node.content ?? [], code: true)))
            default:
                paragraphs.append((BlockAttribute(.atom(node), containers: path), NSAttributedString(string: String(EditorChar.object))))
            }
        }
        for child in doc.content ?? [] { walk(child, path: []) }
        if paragraphs.isEmpty { paragraphs.append((BlockAttribute(.paragraph), .init())) }

        let out = NSMutableAttributedString()
        for (index, (block, text)) in paragraphs.enumerated() {
            let start = out.length
            out.append(text)
            let isLast = index == paragraphs.count - 1
            if !isLast {
                out.append(NSAttributedString(string: "\n"))
            } else if text.length == 0 {
                out.append(NSAttributedString(string: String(EditorChar.placeholder)))
            }
            out.addAttribute(.trackrBlock, value: block, range: NSRange(location: start, length: out.length - start))
        }
        return out
    }

    private static func inline(_ nodes: [DocumentNode], code: Bool) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for node in nodes {
            switch node.type {
            case "text":
                var text = node.text ?? ""
                if code { text = text.replacingOccurrences(of: "\n", with: String(EditorChar.hardBreak)) }
                var attrs: [NSAttributedString.Key: Any] = [:]
                if let marks = node.marks, !marks.isEmpty { attrs[.trackrMarks] = MarksAttribute(marks) }
                out.append(NSAttributedString(string: text, attributes: attrs))
            case "hardBreak":
                out.append(NSAttributedString(string: String(EditorChar.hardBreak)))
            default:
                out.append(NSAttributedString(string: node.plainText))
            }
        }
        return out
    }

    // MARK: Text → document

    public struct Paragraph {
        public let range: NSRange
        /// The paragraph's content, without its "\n".
        public let contentRange: NSRange
        public let block: BlockAttribute
    }

    /// The paragraphs of `text` with their block attributes. A missing
    /// attribute (pasted plain text) takes the previous paragraph's.
    public static func paragraphs(of text: NSAttributedString) -> [Paragraph] {
        let string = text.string as NSString
        var out: [Paragraph] = []
        var location = 0
        var previous = BlockAttribute(.paragraph)
        while location <= string.length {
            let rest = NSRange(location: location, length: string.length - location)
            let newline = string.range(of: "\n", range: rest)
            let end = newline.location == NSNotFound ? string.length : newline.location
            let content = NSRange(location: location, length: end - location)
            let full = NSRange(location: location, length: end - location + (newline.location == NSNotFound ? 0 : 1))
            let block = full.length > 0
                ? (text.attribute(.trackrBlock, at: full.location, effectiveRange: nil) as? BlockAttribute ?? previous)
                : previous
            out.append(Paragraph(range: full, contentRange: content, block: block))
            previous = block
            if newline.location == NSNotFound { break }
            location = newline.location + 1
        }
        return out
    }

    public static func document(from text: NSAttributedString) -> DocumentNode {
        let all = paragraphs(of: text)
        var leaves: [(BlockAttribute, [DocumentNode])] = []
        for (index, paragraph) in all.enumerated() {
            let content = text.attributedSubstring(from: paragraph.contentRange)
            let visible = content.string.filter { $0 != EditorChar.placeholder }
            // The phantom line after a trailing "\n" isn't a paragraph.
            if index == all.count - 1, all.count > 1, paragraph.range.length == 0 { continue }
            switch paragraph.block.textblock {
            case .atom(let node):
                leaves.append((paragraph.block, [node]))
                let rest = visible.filter { $0 != EditorChar.object }
                if !rest.isEmpty {
                    leaves.append((paragraph.block.with(textblock: .paragraph), [paragraphNode(.paragraph, inline(of: content, code: false))]))
                }
            case .paragraph, .heading, .code:
                let isCode: Bool = if case .code = paragraph.block.textblock { true } else { false }
                leaves.append((paragraph.block, [paragraphNode(paragraph.block.textblock, inline(of: content, code: isCode))]))
            }
        }
        return DocumentNode(type: "doc", content: tree(leaves))
    }

    private static func paragraphNode(_ textblock: Textblock, _ inline: [DocumentNode]) -> DocumentNode {
        let content = inline.isEmpty ? nil : inline
        return switch textblock {
        case .paragraph: DocumentNode(type: "paragraph", content: content)
        case .heading(let level): DocumentNode(type: "heading", attrs: ["level": .number(Double(level))], content: content)
        case .code(let language):
            DocumentNode(type: "codeBlock", attrs: ["language": language.map(AttrValue.string) ?? .null], content: content)
        case .atom(let node): node
        }
    }

    private static func inline(of text: NSAttributedString, code: Bool) -> [DocumentNode] {
        var out: [DocumentNode] = []
        text.enumerateAttribute(.trackrMarks, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            let marks = (value as? MarksAttribute)?.marks
            let raw = (text.string as NSString).substring(with: range)
            var buffer = ""
            func flush() {
                guard !buffer.isEmpty else { return }
                out.append(.text(buffer, marks: code || marks?.isEmpty != false ? nil : marks))
                buffer = ""
            }
            for ch in raw {
                switch ch {
                case EditorChar.placeholder, EditorChar.object: continue
                case EditorChar.hardBreak:
                    if code { buffer.append("\n") } else { flush(); out.append(DocumentNode(type: "hardBreak")) }
                default: buffer.append(ch)
                }
            }
            flush()
        }
        // Merge neighbours with the same marks.
        var merged: [DocumentNode] = []
        for node in out {
            if node.type == "text", let last = merged.last, last.type == "text", last.marks == node.marks {
                merged[merged.count - 1].text = (last.text ?? "") + (node.text ?? "")
            } else {
                merged.append(node)
            }
        }
        return merged
    }

    /// Regroup leaves by their container chains into a valid tree.
    private static func tree(_ leaves: [(BlockAttribute, [DocumentNode])]) -> [DocumentNode] {
        final class Open {
            let container: BlockContainer?
            var children: [DocumentNode] = []
            init(_ container: BlockContainer?) { self.container = container }
        }
        var stack = [Open(nil)]

        func close() {
            let top = stack.removeLast()
            guard let container = top.container else { return }
            var children = top.children
            switch container.kind {
            case .listItem, .taskItem:
                // Items start with a paragraph (schema: "paragraph block*").
                if children.first?.type != "paragraph" {
                    if let first = children.first, first.type == "heading" {
                        children[0] = DocumentNode(type: "paragraph", content: first.content)
                    } else {
                        children.insert(DocumentNode(type: "paragraph"), at: 0)
                    }
                }
            case .blockquote:
                if children.isEmpty { children = [DocumentNode(type: "paragraph")] }
            case .bulletList, .orderedList, .taskList:
                break
            }
            var attrs = container.attrs
            if container.kind == .taskItem { attrs = ["checked": .bool(container.isChecked)] }
            stack.last!.children.append(DocumentNode(type: container.kind.nodeType, attrs: attrs, content: children))
        }

        for (block, nodes) in leaves {
            let path = normalized(block.containers)
            var common = 0
            while common < path.count, common + 1 < stack.count, stack[common + 1].container?.id == path[common].id {
                common += 1
            }
            while stack.count > common + 1 { close() }
            for container in path[common...] { stack.append(Open(container)) }
            stack.last!.children += nodes
        }
        while stack.count > 1 { close() }
        let root = stack[0].children
        return root.isEmpty ? [DocumentNode(type: "paragraph")] : root
    }

    /// A list holds items and an item sits in a list — patch chains that
    /// editing left half-done so the result always fits the schema.
    static func normalized(_ path: [BlockContainer]) -> [BlockContainer] {
        var out: [BlockContainer] = []
        for (i, container) in path.enumerated() {
            if container.kind.isItem, !(out.last?.kind.isList ?? false) {
                // An item without its list: give it one (stable id from the item).
                let listKind: BlockContainer.Kind = container.kind == .taskItem ? .taskList : .bulletList
                out.append(BlockContainer(listKind, id: "list-of-" + container.id))
            }
            if container.kind == .taskItem, let list = out.last, list.kind != .taskList {
                out[out.count - 1] = BlockContainer(.taskList, id: list.id)
            }
            if container.kind == .listItem, let list = out.last, list.kind == .taskList {
                out[out.count - 1] = BlockContainer(.bulletList, id: list.id)
            }
            out.append(container)
            if container.kind.isList, i == path.count - 1 || !path[i + 1].kind.isItem {
                // A list without an item directly inside: add one.
                out.append(BlockContainer(container.kind == .taskList ? .taskItem : .listItem, id: "item-of-" + container.id))
            }
        }
        return out
    }
}

// MARK: - Rebase support

extension EditorText {
    /// Container ids in `local` mapped to the ids the same containers have in
    /// `remote` (a fresh conversion of an updated document), found by lining
    /// up paragraphs that are unchanged at the start and at the end.
    public static func containerIDMap(from local: NSAttributedString, to remote: NSAttributedString) -> [String: String] {
        let a = paragraphs(of: local)
        let b = paragraphs(of: remote)
        let la = local.string as NSString, rb = remote.string as NSString
        var map: [String: String] = [:]
        func pair(_ x: Paragraph, _ y: Paragraph) -> Bool {
            guard la.substring(with: x.contentRange) == rb.substring(with: y.contentRange),
                  x.block.containers.count == y.block.containers.count else { return false }
            for (c, d) in zip(x.block.containers, y.block.containers) where c.kind == d.kind {
                map[c.id] = d.id
            }
            return true
        }
        var front = 0
        while front < min(a.count, b.count), pair(a[front], b[front]) { front += 1 }
        var back = 0
        while back < min(a.count, b.count) - front, pair(a[a.count - 1 - back], b[b.count - 1 - back]) { back += 1 }
        return map
    }

    /// Rewrite container ids in `range` through `map` (ids not in it stay).
    public static func remapContainers(_ text: NSMutableAttributedString, in range: NSRange, using map: [String: String]) {
        guard !map.isEmpty, range.length > 0 else { return }
        text.enumerateAttribute(.trackrBlock, in: range) { value, r, _ in
            guard let block = value as? BlockAttribute else { return }
            let containers = block.containers.map { c in
                map[c.id].map { BlockContainer(c.kind, id: $0, attrs: c.attrs) } ?? c
            }
            if containers != block.containers { text.addAttribute(.trackrBlock, value: block.with(containers: containers), range: r) }
        }
    }
}
