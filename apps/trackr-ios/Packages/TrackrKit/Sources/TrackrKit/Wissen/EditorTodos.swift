//
//  To-dos in a note as tasks (web parity: the note page's "convert" and
//  bulk-create). Find the open to-dos; once a task exists, tick its to-do
//  and append "  ·  KEY-12" linking to the task.
//

import Foundation

extension EditorCommands {
    /// An unticked to-do: its task item and the text of its first line.
    public struct Todo: Hashable, Sendable, Identifiable {
        public let itemID: String
        public let text: String
        public var id: String { itemID }
    }

    /// The task a to-do became: what to link at its end.
    public struct TodoLink: Hashable, Sendable {
        public let itemID: String
        public let label: String
        public let href: String

        public init(itemID: String, label: String, href: String) {
            self.itemID = itemID
            self.label = label
            self.href = href
        }
    }

    /// Unticked to-dos with text, in document order.
    public static func openTodos(_ text: NSAttributedString) -> [Todo] {
        let string = text.string as NSString
        var seen = Set<String>()
        var out: [Todo] = []
        for p in EditorText.paragraphs(of: text) {
            guard let item = p.block.item, item.kind == .taskItem, !item.isChecked,
                  seen.insert(item.id).inserted else { continue }
            let line = string.substring(with: p.contentRange)
                .filter { $0 != EditorChar.object && $0 != EditorChar.placeholder }
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty { out.append(Todo(itemID: item.id, text: line)) }
        }
        return out
    }

    /// Ticks the to-do and appends "  ·  label" (a link to `href`) to the end
    /// of its first line. False when the to-do is gone (edited away meanwhile).
    @discardableResult
    public static func completeTodo(_ text: Text, _ link: TodoLink) -> Bool {
        let paragraphs = EditorText.paragraphs(of: text)
        guard let first = paragraphs.first(where: { $0.block.item?.id == link.itemID && $0.range.length > 0 }),
              let item = first.block.item, item.kind == .taskItem
        else { return false }
        let block = first.block
        let separator = NSAttributedString(string: "  ·  ", attributes: [.trackrBlock: block])
        let mark = DocumentNode.Mark(type: "link", attrs: ["href": .string(link.href)])
        let label = NSAttributedString(string: link.label, attributes: [
            .trackrBlock: block,
            .trackrMarks: MarksAttribute([mark]),
        ])
        let end = first.contentRange.upperBound
        text.insert(label, at: end)
        text.insert(separator, at: end)
        if !item.isChecked { toggleTask(text, paragraphAt: first.range.location) }
        return true
    }
}
