import Foundation

// @-mentions and `!` entity references — the web's wire format
// (web/src/lib/utils/mentions.ts, refs.ts), stored inside markdown bodies:
//
//   `@[Display Name](userId)`        a person
//   `~[SIWEB-15](task:<uuid>)`        a ticket, task or project
//
// The display part is what was true when written; renderers re-resolve
// names from a directory so renames stay correct.

// MARK: - Shapes

extension API {
    /// Someone an @-mention can reach on this ticket/task (server-scoped).
    public struct MentionUser: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let color: String
        /// Trackr staff — the only people offered in an internal note.
        public let isStaff: Bool?

        enum CodingKeys: String, CodingKey {
            case id, name, color
            case isStaff = "internal"
        }

        public init(id: String, name: String, color: String, isStaff: Bool? = nil) {
            self.id = id
            self.name = name
            self.color = color
            self.isStaff = isStaff
        }

        public var isInternal: Bool { isStaff ?? false }
    }

    public enum RefType: String, Codable, Sendable, CaseIterable {
        case ticket, task, project
    }

    /// One `!` picker suggestion (GET /api/v1/search, ref types only).
    public struct RefCandidate: Codable, Sendable, Hashable, Identifiable {
        public let type: String
        public let id: String
        public let title: String
        public let subtitle: String?
        public let displayId: String?

        public var refType: RefType? { RefType(rawValue: type) }
    }

    struct SearchResults: Codable, Sendable {
        let results: [RefCandidate]
    }
}

// MARK: - Tokens

public enum RichToken: Equatable, Sendable {
    case text(String)
    case mention(id: String, name: String)
    case ref(type: API.RefType, id: String, display: String)
}

public enum RichTokens {
    /// `@[Name](id)` — web MENTION_RE.
    static let mentionRegex = try! NSRegularExpression(pattern: #"@\[([^\]]+)\]\(([^)]+)\)"#)
    /// `~[DISPLAY](type:id)` — web REF_RE.
    static let refRegex = try! NSRegularExpression(pattern: #"~\[([^\]]+)\]\((ticket|task|project):([^)]+)\)"#)

    public static func mentionToken(name: String, id: String) -> String {
        "@[\(name)](\(id))"
    }

    public static func refToken(display: String, type: API.RefType, id: String) -> String {
        "~[\(display)](\(type.rawValue):\(id))"
    }

    /// Ordered text / mention / ref segments.
    public static func segments(_ text: String) -> [RichToken] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let matches: [(NSTextCheckingResult, Bool)] =
            (mentionRegex.matches(in: text, range: full).map { ($0, true) }
                + refRegex.matches(in: text, range: full).map { ($0, false) })
            .sorted { $0.0.range.location < $1.0.range.location }
        var out: [RichToken] = []
        var cursor = 0
        for (match, isMention) in matches where match.range.location >= cursor {
            if match.range.location > cursor {
                out.append(.text(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))))
            }
            if isMention {
                out.append(.mention(id: ns.substring(with: match.range(at: 2)), name: ns.substring(with: match.range(at: 1))))
            } else if let type = API.RefType(rawValue: ns.substring(with: match.range(at: 2))) {
                out.append(.ref(type: type, id: ns.substring(with: match.range(at: 3)), display: ns.substring(with: match.range(at: 1))))
            }
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length { out.append(.text(ns.substring(from: cursor))) }
        return out
    }

    public static func containsTokens(_ text: String) -> Bool {
        segments(text).contains { if case .text = $0 { false } else { true } }
    }

    /// `@Name` / `SIWEB-15` for plain contexts (previews, toasts).
    public static func plain(_ text: String) -> String {
        segments(text).map { token in
            switch token {
            case .text(let value): value
            case .mention(_, let name): "@\(name)"
            case .ref(_, _, let display): display
            }
        }.joined()
    }
}

// MARK: - Composer draft

/// What a composer shows while typing (`@Anna Berg`, `SIWEB-15`) and the
/// picks behind it; `serialized` turns the picked runs back into tokens.
/// Text typed by hand that only looks like a pick stays plain unless a
/// pick with that exact display exists.
public struct MentionDraft: Sendable, Equatable {
    public struct Pick: Sendable, Equatable {
        /// What sits in the field: `@Anna Berg` or `SIWEB-15`.
        public let display: String
        public let token: String
    }

    /// A trigger being typed at the caret.
    public struct Query: Equatable, Sendable {
        public enum Kind: Sendable { case mention, ref }
        public let kind: Kind
        /// Without the `@` / `!`.
        public let text: String
        /// UTF-16 range of the trigger + query in the field text.
        public let range: NSRange
    }

    public private(set) var picks: [Pick] = []

    public init() {}

    /// A stored body as editable field text: tokens become their display
    /// runs (picks), so editing never shows `@[…](…)` — `serialized` of an
    /// untouched result gives the stored body back.
    public static func restoring(
        _ stored: String, name: (String) -> String? = { _ in nil }
    ) -> (text: String, draft: MentionDraft) {
        var draft = MentionDraft()
        var text = ""
        for segment in RichTokens.segments(stored) {
            switch segment {
            case .text(let value):
                text += value
            case .mention(let id, let storedName):
                let current = name(id) ?? storedName
                let display = "@" + current
                text += display
                if !draft.picks.contains(where: { $0.display == display }) {
                    // The stored token stays as it was, so focusing and leaving a
                    // field never rewrites a body just because someone was renamed.
                    draft.picks.append(Pick(display: display, token: RichTokens.mentionToken(name: storedName, id: id)))
                }
            case .ref(let type, let id, let display):
                text += display
                if !draft.picks.contains(where: { $0.display == display }) {
                    draft.picks.append(Pick(display: display, token: RichTokens.refToken(display: display, type: type, id: id)))
                }
            }
        }
        return (text, draft)
    }

    /// `@` or `!` at the start or after whitespace, then no whitespace up to
    /// the caret (`caret` = UTF-16 offset).
    public static func query(in text: String, caret: Int) -> Query? {
        let ns = text as NSString
        guard caret >= 0, caret <= ns.length else { return nil }
        var index = caret - 1
        while index >= 0 {
            let unit = ns.character(at: index)
            guard let scalar = Unicode.Scalar(unit) else { index -= 1; continue }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { return nil }
            if scalar == "@" || scalar == "!" {
                if index > 0, let before = Unicode.Scalar(ns.character(at: index - 1)),
                   !CharacterSet.whitespacesAndNewlines.contains(before) {
                    return nil
                }
                let range = NSRange(location: index, length: caret - index)
                let query = ns.substring(with: NSRange(location: index + 1, length: caret - index - 1))
                return Query(kind: scalar == "@" ? .mention : .ref, text: query, range: range)
            }
            index -= 1
        }
        return nil
    }

    /// Replaces the query with the pick's display + a space. Returns the new
    /// text and the caret (UTF-16) after the inserted run.
    public mutating func insert(
        _ display: String, token: String, replacing range: NSRange, in text: String
    ) -> (text: String, caret: Int) {
        let ns = text as NSString
        guard range.location + range.length <= ns.length else { return (text, ns.length) }
        let run = display + " "
        let next = ns.replacingCharacters(in: range, with: run)
        if !picks.contains(where: { $0.display == display }) {
            picks.append(Pick(display: display, token: token))
        }
        return (next, range.location + (run as NSString).length)
    }

    public mutating func insertMention(
        _ user: API.MentionUser, replacing range: NSRange, in text: String
    ) -> (text: String, caret: Int) {
        insert("@" + user.name, token: RichTokens.mentionToken(name: user.name, id: user.id), replacing: range, in: text)
    }

    public mutating func insertRef(
        _ ref: API.RefCandidate, replacing range: NSRange, in text: String
    ) -> (text: String, caret: Int)? {
        guard let type = ref.refType, let display = ref.displayId, !display.isEmpty else { return nil }
        return insert(display, token: RichTokens.refToken(display: display, type: type, id: ref.id), replacing: range, in: text)
    }

    /// Forgets picks whose run was deleted from the field.
    public mutating func prune(_ text: String) {
        picks.removeAll { !text.contains($0.display) }
    }

    public mutating func reset() { picks = [] }

    /// The field text with every picked run turned back into its token.
    /// Longest displays first (`@Anna Berg` before `@Anna`), and a run only
    /// counts when it isn't followed by more of a word.
    public func serialized(_ text: String) -> String {
        guard !picks.isEmpty else { return text }
        var out = ""
        var rest = Substring(text)
        let ordered = picks.sorted { $0.display.count > $1.display.count }
        scan: while !rest.isEmpty {
            for pick in ordered where rest.hasPrefix(pick.display) {
                let after = rest.dropFirst(pick.display.count)
                if let next = after.first, next.isLetter || next.isNumber || next == "-" || next == "_" {
                    continue
                }
                out += pick.token
                rest = after
                continue scan
            }
            out.append(rest.removeFirst())
        }
        return out
    }
}

// MARK: - Endpoints

extension APIClient {
    /// `!` picker suggestions — the server scopes them to what the caller
    /// may read; `orgId` keeps a ticket thread to its own org's tickets.
    public func refCandidates(
        query: String, types: [API.RefType], orgId: String? = nil
    ) async throws -> [API.RefCandidate] {
        var items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "types", value: types.map(\.rawValue).joined(separator: ",")),
        ]
        if let orgId { items.append(URLQueryItem(name: "orgId", value: orgId)) }
        let response: API.SearchResults = try await get("/api/v1/search", query: items)
        return response.results.filter { $0.refType != nil && $0.displayId?.isEmpty == false }
    }
}
