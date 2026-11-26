//
//  A document as a flat list of blocks a native view can lay out top to
//  bottom: nesting (lists, quotes) becomes depth + marker, inline formatting
//  becomes styled runs. UI-free — the app turns runs into fonts.
//
//  Every block keeps its `path` (child indices from the doc root) so an
//  interaction (ticking a checkbox) can be applied back to the DocumentNode
//  and written through the CollabSession.
//

import Foundation

public enum InlineStyle: String, Hashable, Sendable, CaseIterable {
    case bold, italic, underline, strike, code
}

public struct InlineRun: Hashable, Sendable {
    public var text: String
    public var styles: Set<InlineStyle>
    /// Link target as written in the document (may be relative).
    public var link: String?

    public init(_ text: String, styles: Set<InlineStyle> = [], link: String? = nil) {
        self.text = text
        self.styles = styles
        self.link = link
    }
}

public struct DocumentBlock: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case paragraph
        case heading(level: Int)
        case code(language: String?)
        case divider
        /// `src` as stored — usually `/api/attachments/<id>`.
        case image(src: String, alt: String?)
        case file(id: String, filename: String, size: Int)
        /// Rows of cells; each cell's paragraphs joined by line breaks.
        case table(rows: [[[InlineRun]]], headerRow: Bool)
    }

    public enum Marker: Hashable, Sendable {
        case none
        case bullet
        case number(Int)
        case task(checked: Bool)
        /// A further paragraph inside a list item: indented, no marker.
        case continuation
    }

    public let path: [Int]
    public let kind: Kind
    public let runs: [InlineRun]
    public let marker: Marker
    /// List nesting: top-level blocks and top-level list items are 0.
    public let depth: Int
    /// Blockquote nesting.
    public let quoteDepth: Int

    public var id: String { path.map(String.init).joined(separator: ".") }
    public var plainText: String { runs.map(\.text).joined() }
}

extension DocumentNode {
    /// Flatten into renderable blocks. Unknown node types (a newer web schema)
    /// degrade to their text so content is never silently dropped.
    public var blocks: [DocumentBlock] {
        var out: [DocumentBlock] = []
        for (i, child) in (content ?? []).enumerated() {
            Self.flatten(child, path: [i], depth: 0, quote: 0, marker: .none, into: &out)
        }
        return out
    }

    private static func flatten(
        _ node: DocumentNode, path: [Int], depth: Int, quote: Int, marker: DocumentBlock.Marker,
        into out: inout [DocumentBlock]
    ) {
        func block(_ kind: DocumentBlock.Kind, runs: [InlineRun] = []) {
            out.append(DocumentBlock(path: path, kind: kind, runs: runs, marker: marker, depth: depth, quoteDepth: quote))
        }
        let children = node.content ?? []

        switch node.type {
        case "paragraph":
            block(.paragraph, runs: inlineRuns(children))
        case "heading":
            block(.heading(level: node.attrs?["level"]?.int ?? 1), runs: inlineRuns(children))
        case "codeBlock":
            block(.code(language: node.attrs?["language"]?.string), runs: [InlineRun(node.plainText)])
        case "horizontalRule":
            block(.divider)
        case "image":
            block(.image(src: node.attrs?["src"]?.string ?? "", alt: node.attrs?["alt"]?.string))
        case "fileAttachment":
            block(.file(
                id: node.attrs?["id"]?.string ?? "",
                filename: node.attrs?["filename"]?.string ?? "",
                size: node.attrs?["size"]?.int ?? 0
            ))
        case "table":
            let rows = children.map { row in
                (row.content ?? []).map { cell -> [InlineRun] in
                    var runs: [InlineRun] = []
                    for (n, paragraph) in (cell.content ?? []).enumerated() {
                        if n > 0 { runs.append(InlineRun("\n")) }
                        runs += inlineRuns(paragraph.content ?? [])
                    }
                    return runs
                }
            }
            let headerRow = children.first?.content?.allSatisfy { $0.type == "tableHeader" } ?? false
            block(.table(rows: rows, headerRow: headerRow))
        case "blockquote":
            for (i, child) in children.enumerated() {
                flatten(child, path: path + [i], depth: depth, quote: quote + 1, marker: marker, into: &out)
            }
        case "bulletList", "orderedList", "taskList":
            let start = node.attrs?["start"]?.int ?? 1
            let nested = marker == .none ? depth : depth + 1
            for (i, item) in children.enumerated() {
                let itemMarker: DocumentBlock.Marker = switch node.type {
                case "orderedList": .number(start + i)
                case "taskList": .task(checked: item.attrs?["checked"]?.bool ?? false)
                default: .bullet
                }
                for (j, part) in (item.content ?? []).enumerated() {
                    let isList = ["bulletList", "orderedList", "taskList"].contains(part.type)
                    flatten(
                        part, path: path + [i, j], depth: nested, quote: quote,
                        marker: isList ? itemMarker : (j == 0 ? itemMarker : .continuation),
                        into: &out
                    )
                }
            }
        default:
            if node.text != nil || children.contains(where: { $0.type == "text" }) {
                block(.paragraph, runs: inlineRuns(node.text != nil ? [node] : children))
            } else {
                for (i, child) in children.enumerated() {
                    flatten(child, path: path + [i], depth: depth, quote: quote, marker: marker, into: &out)
                }
            }
        }
    }

    private static func inlineRuns(_ nodes: [DocumentNode]) -> [InlineRun] {
        var runs: [InlineRun] = []
        for node in nodes {
            switch node.type {
            case "text":
                var styles = Set<InlineStyle>()
                var link: String?
                for mark in node.marks ?? [] {
                    if let style = InlineStyle(rawValue: mark.type) { styles.insert(style) }
                    if mark.type == "link" { link = mark.attrs?["href"]?.string }
                }
                let run = InlineRun(node.text ?? "", styles: styles, link: link)
                // Merge with the previous run when formatting is identical.
                if let last = runs.last, last.styles == run.styles, last.link == run.link {
                    runs[runs.count - 1].text += run.text
                } else {
                    runs.append(run)
                }
            case "hardBreak":
                if runs.isEmpty { runs.append(InlineRun("\n")) } else { runs[runs.count - 1].text += "\n" }
            default:
                runs += inlineRuns(node.content ?? [])
            }
        }
        return runs
    }
}

// MARK: - Edits by path

extension DocumentNode {
    public func node(at path: [Int]) -> DocumentNode? {
        guard let first = path.first else { return self }
        guard let content, content.indices.contains(first) else { return nil }
        return content[first].node(at: Array(path.dropFirst()))
    }

    /// A copy with the node at `path` replaced by `transform(node)`; unchanged if the path is invalid.
    public func updating(at path: [Int], _ transform: (DocumentNode) -> DocumentNode) -> DocumentNode {
        guard let first = path.first else { return transform(self) }
        guard var content, content.indices.contains(first) else { return self }
        content[first] = content[first].updating(at: Array(path.dropFirst()), transform)
        var copy = self
        copy.content = content
        return copy
    }

    /// Tick/untick the task item a block belongs to. A block's path points at
    /// the item's paragraph; the task item is its parent.
    public func togglingTask(forBlockAt path: [Int]) -> DocumentNode {
        guard path.count >= 2 else { return self }
        let itemPath = Array(path.dropLast())
        guard node(at: itemPath)?.type == "taskItem" else { return self }
        return updating(at: itemPath) { item in
            var item = item
            let checked = item.attrs?["checked"]?.bool ?? false
            var attrs = item.attrs ?? [:]
            attrs["checked"] = .bool(!checked)
            item.attrs = attrs
            return item
        }
    }
}
