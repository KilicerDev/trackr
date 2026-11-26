//
//  A document in ProseMirror's JSON shape — the lingua franca between the
//  native editor and the collab engine. Node and mark names are the web
//  editor's schema (web/src/lib/editor/extensions.ts); attrs stay loosely
//  typed here and get meaning in the editor layer.
//

import Foundation

public struct DocumentNode: Codable, Hashable, Sendable {
    public var type: String
    public var attrs: [String: AttrValue]?
    public var content: [DocumentNode]?
    public var marks: [Mark]?
    public var text: String?

    public init(
        type: String,
        attrs: [String: AttrValue]? = nil,
        content: [DocumentNode]? = nil,
        marks: [Mark]? = nil,
        text: String? = nil
    ) {
        self.type = type
        self.attrs = attrs
        self.content = content
        self.marks = marks
        self.text = text
    }

    public static func text(_ text: String, marks: [Mark]? = nil) -> DocumentNode {
        DocumentNode(type: "text", marks: marks, text: text)
    }

    public struct Mark: Codable, Hashable, Sendable {
        public var type: String
        public var attrs: [String: AttrValue]?

        public init(type: String, attrs: [String: AttrValue]? = nil) {
            self.type = type
            self.attrs = attrs
        }
    }

    /// Plain text of this node and its descendants (blocks are not separated).
    public var plainText: String {
        if let text { return text }
        return (content ?? []).map(\.plainText).joined()
    }
}

/// A JSON scalar (or list, for table column widths) as stored in node attrs.
public enum AttrValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case list([AttrValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else { self = .list(try c.decode([AttrValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n):
            // Keep integers integral on the wire (heading level 2, not 2.0).
            if n.rounded() == n, abs(n) < 1e15 { try c.encode(Int64(n)) } else { try c.encode(n) }
        case .string(let s): try c.encode(s)
        case .list(let l): try c.encode(l)
        }
    }

    public var string: String? { if case .string(let s) = self { s } else { nil } }
    public var int: Int? { if case .number(let n) = self { Int(n) } else { nil } }
    public var bool: Bool? { if case .bool(let b) = self { b } else { nil } }
}
