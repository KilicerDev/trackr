//
//  Editing that plain text editing can't express: what Return, Backspace at
//  a paragraph's start, the toolbar and markdown shortcuts do to structure.
//  Each command works on the editor's attributed string (see EditorText) and
//  returns where the selection goes. Behaviour follows the web editor
//  (ProseMirror): Return in a list makes a new item, on an empty item it
//  leaves the list; Backspace at an item's start lifts it out; content after
//  the cursor moves into the new item.
//

import Foundation

public enum EditorCommands {
    public typealias Text = NSMutableAttributedString

    // MARK: - Lookup

    public static func paragraphIndex(at location: Int, in paragraphs: [EditorText.Paragraph]) -> Int {
        for (i, p) in paragraphs.enumerated() where location <= p.contentRange.upperBound {
            if location >= p.range.location { return i }
        }
        return max(0, paragraphs.count - 1)
    }

    static func isEmpty(_ text: NSAttributedString, _ p: EditorText.Paragraph) -> Bool {
        !(text.string as NSString).substring(with: p.contentRange).contains { $0 != EditorChar.placeholder }
    }

    static func setBlock(_ block: BlockAttribute, _ range: NSRange, in text: Text) {
        guard range.length > 0 else { return }
        text.addAttribute(.trackrBlock, value: block, range: range)
    }

    /// Every character of a paragraph carries the block of its first one
    /// (after merges and pastes), and an empty last paragraph keeps a
    /// placeholder for its attributes. Returns the adjusted selection.
    @discardableResult
    public static func normalize(_ text: Text, selection: NSRange) -> NSRange {
        var selection = selection
        // Drop placeholders from paragraphs that have real content.
        var index = 0
        let ns = text.string as NSString
        var removals: [Int] = []
        while index < ns.length {
            let r = ns.range(of: String(EditorChar.placeholder), range: NSRange(location: index, length: ns.length - index))
            guard r.location != NSNotFound else { break }
            let paragraph = ns.paragraphRange(for: r)
            let content = ns.substring(with: paragraph).filter { $0 != "\n" && $0 != EditorChar.placeholder }
            if !content.isEmpty { removals.append(r.location) }
            index = r.upperBound
        }
        for location in removals.reversed() {
            text.deleteCharacters(in: NSRange(location: location, length: 1))
            if selection.location > location { selection.location -= 1 }
            else if NSLocationInRange(location, selection) { selection.length -= 1 }
        }
        let paragraphs = EditorText.paragraphs(of: text)
        for p in paragraphs where p.range.length > 0 {
            setBlock(p.block, p.range, in: text)
        }
        if let last = paragraphs.last, last.range.length == 0 {
            let block = paragraphs.count > 1 ? paragraphs[paragraphs.count - 2].block : BlockAttribute(.paragraph)
            text.append(NSAttributedString(string: String(EditorChar.placeholder), attributes: [.trackrBlock: block]))
        }
        return selection
    }

    // MARK: - Return

    public static func splitParagraph(_ text: Text, selection: NSRange) -> NSRange {
        if selection.length > 0 { text.deleteCharacters(in: selection) }
        var location = selection.location
        var paragraphs = EditorText.paragraphs(of: text)
        let i = paragraphIndex(at: location, in: paragraphs)
        let p = paragraphs[i]
        let block = p.block

        if case .code = block.textblock {
            let attrs = text.length > 0 ? text.attributes(at: min(max(location - 1, p.range.location), max(text.length - 1, 0)), effectiveRange: nil) : [:]
            text.insert(NSAttributedString(string: String(EditorChar.hardBreak), attributes: attrs), at: location)
            return NSRange(location: location + 1, length: 0)
        }
        // Return on an empty item or quote line steps out instead.
        if isEmpty(text, p), block.item != nil || block.quoteDepth > 0, case .paragraph = block.textblock {
            outdent(text, range: NSRange(location: location, length: 0))
            return NSRange(location: location, length: 0)
        }

        // A placeholder before the cursor goes; the new line gets its own.
        let contentString = (text.string as NSString).substring(with: p.contentRange)
        let atEnd = location >= p.contentRange.upperBound
            || contentString.suffix(from: contentString.index(contentString.startIndex, offsetBy: min(contentString.count, location - p.contentRange.location))).allSatisfy { $0 == EditorChar.placeholder }

        var newBlock = block
        switch block.textblock {
        case .heading where atEnd, .atom:
            newBlock = block.with(textblock: .paragraph)
        default:
            break
        }
        if let item = block.item, let itemIndex = block.containers.lastIndex(of: item) {
            let fresh = BlockContainer(item.kind, attrs: item.kind == .taskItem ? ["checked": .bool(false)] : item.attrs)
            var containers = Array(block.containers[...itemIndex])
            containers[itemIndex] = fresh
            newBlock = newBlock.with(containers: containers)
            // Content after the cursor inside the old item moves along.
            var j = i + 1
            while j < paragraphs.count, paragraphs[j].block.containers.count > itemIndex,
                  paragraphs[j].block.containers[itemIndex].id == item.id {
                var moved = paragraphs[j].block.containers
                moved[itemIndex] = fresh
                setBlock(paragraphs[j].block.with(containers: moved), paragraphs[j].range, in: text)
                j += 1
            }
        }
        if case .atom = block.textblock { location = p.contentRange.upperBound }

        let marks = location > p.contentRange.location ? text.attribute(.trackrMarks, at: location - 1, effectiveRange: nil) : nil
        var newline: [NSAttributedString.Key: Any] = [.trackrBlock: block]
        if let marks { newline[.trackrMarks] = marks }
        text.insert(NSAttributedString(string: "\n", attributes: newline), at: location)
        paragraphs = EditorText.paragraphs(of: text)
        let second = paragraphs[i + 1]
        setBlock(newBlock, second.range, in: text)
        if second.range.length == 0 || isEmpty(text, second) && second.contentRange.length == 0 {
            text.insert(NSAttributedString(string: String(EditorChar.placeholder), attributes: [.trackrBlock: newBlock]), at: second.contentRange.location)
        }
        return NSRange(location: location + 1, length: 0)
    }

    // MARK: - Backspace

    /// Backspace with an empty selection at a paragraph's start. Returns nil
    /// when plain text deletion should happen instead (merging with the
    /// paragraph before).
    public static func joinBackward(_ text: Text, at location: Int) -> NSRange? {
        let paragraphs = EditorText.paragraphs(of: text)
        let i = paragraphIndex(at: location, in: paragraphs)
        let p = paragraphs[i]
        let before = (text.string as NSString).substring(with: NSRange(location: p.contentRange.location, length: location - p.contentRange.location))
        guard before.allSatisfy({ $0 == EditorChar.placeholder }) else { return nil }
        let block = p.block

        if block.item != nil || block.quoteDepth > 0 {
            outdent(text, range: NSRange(location: location, length: 0))
            return NSRange(location: location, length: 0)
        }
        switch block.textblock {
        case .heading, .code:
            setBlock(block.with(textblock: .paragraph), p.range, in: text)
            return NSRange(location: location, length: 0)
        default:
            break
        }
        guard i > 0 else { return NSRange(location: location, length: 0) }
        // Merge into the previous paragraph ourselves when only a placeholder
        // stands in the way (the text view would just eat the placeholder).
        if isEmpty(text, p) {
            let previous = paragraphs[i - 1]
            let removal = NSRange(location: previous.contentRange.upperBound, length: p.range.upperBound - previous.contentRange.upperBound)
            text.deleteCharacters(in: removal)
            let target = previous.contentRange.upperBound
            normalize(text, selection: NSRange(location: target, length: 0))
            return NSRange(location: target, length: 0)
        }
        return nil
    }

    // MARK: - Block types

    public static func setTextblock(_ textblock: Textblock, _ text: Text, range: NSRange) {
        for p in touched(text, range) where !p.block.textblock.isAtom {
            var target = textblock
            // Toggling the same type off returns to text.
            if p.block.textblock == textblock, textblock != .paragraph { target = .paragraph }
            setBlock(p.block.with(textblock: target), p.range, in: text)
        }
    }

    public static func toggleList(_ kind: BlockContainer.Kind, _ text: Text, range: NSRange) {
        precondition(kind.isList)
        let selected = touched(text, range)
        guard !selected.isEmpty else { return }
        if selected.allSatisfy({ $0.block.list?.kind == kind }) {
            // Off: out of the list, one level.
            for p in selected.reversed() { liftOneLevel(text, p) }
            return
        }
        if selected.allSatisfy({ $0.block.list != nil }) {
            // Switch the kind of the lists they're in (the whole list, like the web).
            let listIDs = Set(selected.compactMap { $0.block.list?.id })
            for p in EditorText.paragraphs(of: text) where p.range.length > 0 {
                let changed = p.block.containers.map { c -> BlockContainer in
                    if c.kind.isList, listIDs.contains(c.id) {
                        return BlockContainer(kind, id: c.id, attrs: kind == .orderedList ? c.attrs : nil)
                    }
                    return c
                }
                let fixed = itemKinds(changed)
                if fixed != p.block.containers { setBlock(p.block.with(containers: fixed), p.range, in: text) }
            }
            return
        }
        // On: each paragraph its own item, consecutive ones in one list —
        // continuing a list of the same kind right above.
        let all = EditorText.paragraphs(of: text)
        var list: BlockContainer?
        var lastIndex = -2
        for p in selected where p.block.list == nil {
            let index = all.firstIndex { $0.range.location == p.range.location } ?? 0
            if index != lastIndex + 1 {
                list = nil
                if index > 0, let above = all[index - 1].block.list, above.kind == kind,
                   Array(all[index - 1].block.containers.prefix { $0.id != above.id }) == p.block.containers {
                    list = above
                }
            }
            let container = list ?? BlockContainer(kind)
            list = container
            lastIndex = index
            let item = BlockContainer(kind == .taskList ? .taskItem : .listItem, attrs: kind == .taskList ? ["checked": .bool(false)] : nil)
            let textblock: Textblock = if case .heading = p.block.textblock { .paragraph } else { p.block.textblock }
            setBlock(BlockAttribute(textblock, containers: p.block.containers + [container, item]), p.range, in: text)
        }
    }

    public static func toggleQuote(_ text: Text, range: NSRange) {
        let selected = touched(text, range)
        guard !selected.isEmpty else { return }
        if selected.allSatisfy({ $0.block.quoteDepth > 0 }) {
            for p in selected {
                var containers = p.block.containers
                if let i = containers.lastIndex(where: { $0.kind == .blockquote }) { containers.remove(at: i) }
                setBlock(p.block.with(containers: EditorText.normalized(containers)), p.range, in: text)
            }
            return
        }
        let quote = BlockContainer(.blockquote)
        for p in selected {
            setBlock(p.block.with(containers: [quote] + p.block.containers), p.range, in: text)
        }
    }

    /// Tick or untick the task item a paragraph belongs to.
    public static func toggleTask(_ text: Text, paragraphAt location: Int) {
        let paragraphs = EditorText.paragraphs(of: text)
        let p = paragraphs[paragraphIndex(at: location, in: paragraphs)]
        guard let item = p.block.item, item.kind == .taskItem else { return }
        let flipped = BlockContainer(.taskItem, id: item.id, attrs: ["checked": .bool(!item.isChecked)])
        for q in paragraphs where q.range.length > 0 && q.block.containers.contains(where: { $0.id == item.id }) {
            let containers = q.block.containers.map { $0.id == item.id ? flipped : $0 }
            setBlock(q.block.with(containers: containers), q.range, in: text)
        }
    }

    // MARK: - Indent

    /// Sink list items under the item above (Tab / "Einrücken").
    public static func indent(_ text: Text, range: NSRange) {
        for target in touched(text, range) {
            let paragraphs = EditorText.paragraphs(of: text)
            guard let i = paragraphs.firstIndex(where: { $0.range.location == target.range.location }),
                  let item = paragraphs[i].block.item, let list = paragraphs[i].block.list,
                  let itemIndex = paragraphs[i].block.containers.lastIndex(of: item),
                  // Only an item's first paragraph moves it.
                  i == 0 || paragraphs[i - 1].block.containers.count <= itemIndex || paragraphs[i - 1].block.containers[itemIndex].id != item.id
            else { continue }
            // The item right above in the same list.
            let prefix = Array(paragraphs[i].block.containers[..<itemIndex])
            guard i > 0 else { continue }
            let above = paragraphs[i - 1].block.containers
            guard above.count > itemIndex, Array(above[..<itemIndex]) == prefix else { continue }
            let previousItem = above[itemIndex]
            // Join a nested list of the same kind it already has.
            let nested: BlockContainer = if above.count > itemIndex + 1, above[itemIndex + 1].kind == list.kind {
                above[itemIndex + 1]
            } else {
                BlockContainer(list.kind, id: "sub-\(previousItem.id)-\(list.kind.rawValue)")
            }
            var j = i
            while j < paragraphs.count, paragraphs[j].block.containers.count > itemIndex,
                  paragraphs[j].block.containers[itemIndex].id == item.id {
                var containers = paragraphs[j].block.containers
                containers.replaceSubrange(0 ... itemIndex, with: prefix + [previousItem, nested, item])
                setBlock(paragraphs[j].block.with(containers: containers), paragraphs[j].range, in: text)
                j += 1
            }
        }
    }

    /// Lift list items (or quote lines) one level ("Ausrücken", Backspace at start).
    public static func outdent(_ text: Text, range: NSRange) {
        for target in touched(text, range).reversed() {
            let paragraphs = EditorText.paragraphs(of: text)
            guard let p = paragraphs.first(where: { $0.range.location == target.range.location }) else { continue }
            liftOneLevel(text, p)
        }
    }

    private static func liftOneLevel(_ text: Text, _ target: EditorText.Paragraph) {
        let paragraphs = EditorText.paragraphs(of: text)
        guard let i = paragraphs.firstIndex(where: { $0.range.location == target.range.location }) else { return }
        let block = paragraphs[i].block
        guard let item = block.item, let itemIndex = block.containers.lastIndex(of: item), itemIndex >= 1 else {
            // Not in a list: step out of the innermost quote.
            if let q = block.containers.lastIndex(where: { $0.kind == .blockquote }) {
                var containers = block.containers
                containers.remove(at: q)
                setBlock(block.with(containers: containers), paragraphs[i].range, in: text)
            }
            return
        }
        let list = block.containers[itemIndex - 1]
        let outer = Array(block.containers[..<(itemIndex - 1)])
        let outerItem = outer.last { $0.kind.isItem }
        let inItem = { (p: EditorText.Paragraph) in
            p.block.containers.count > itemIndex && p.block.containers[itemIndex].id == item.id
        }

        // This item (all its paragraphs) …
        var j = i
        while j < paragraphs.count, inItem(paragraphs[j]) {
            var containers = paragraphs[j].block.containers
            if let outerItem, outer.last?.id == outerItem.id {
                // Nested: becomes a sibling of the item it was nested in.
                let outerList = outer[outer.count - 2]
                let lifted = BlockContainer(outerList.kind == .taskList ? .taskItem : .listItem, id: item.id,
                                            attrs: outerList.kind == .taskList ? ["checked": .bool(item.isChecked)] : nil)
                containers.replaceSubrange(0 ... itemIndex, with: Array(outer.dropLast()) + [lifted])
            } else {
                // Top level: plain paragraphs again (only the item's first line keeps going as text).
                containers.removeSubrange((itemIndex - 1) ... itemIndex)
            }
            setBlock(paragraphs[j].block.with(containers: containers), paragraphs[j].range, in: text)
            j += 1
        }
        // … and the items after it in the same list follow underneath it.
        guard let outerItem, outer.last?.id == outerItem.id else { return }
        let liftedPrefix = EditorText.paragraphs(of: text)[i].block.containers
        while j < paragraphs.count, paragraphs[j].block.containers.count > itemIndex - 1,
              paragraphs[j].block.containers[itemIndex - 1].id == list.id {
            var containers = paragraphs[j].block.containers
            containers.replaceSubrange(0 ..< (itemIndex - 1), with: liftedPrefix)
            setBlock(paragraphs[j].block.with(containers: containers), paragraphs[j].range, in: text)
            j += 1
        }
    }

    // MARK: - Marks

    /// Toggle a mark over a non-empty range. Returns whether it's now on.
    @discardableResult
    public static func toggleMark(_ type: String, attrs: [String: AttrValue]? = nil, _ text: Text, range: NSRange) -> Bool {
        guard range.length > 0 else { return false }
        let has = isMarked(type, text, range: range)
        text.enumerateAttribute(.trackrMarks, in: range) { value, r, _ in
            var marks = (value as? MarksAttribute)?.marks ?? []
            marks.removeAll { $0.type == type }
            if !has { marks.append(DocumentNode.Mark(type: type, attrs: attrs)) }
            let raw = (text.string as NSString).substring(with: r)
            if raw.allSatisfy({ $0 == "\n" || $0 == EditorChar.object }) { return }
            if marks.isEmpty { text.removeAttribute(.trackrMarks, range: r) } else { text.addAttribute(.trackrMarks, value: MarksAttribute(marks), range: r) }
        }
        return !has
    }

    public static func isMarked(_ type: String, _ text: NSAttributedString, range: NSRange) -> Bool {
        var all = true
        var any = false
        text.enumerateAttribute(.trackrMarks, in: range) { value, r, stop in
            let raw = (text.string as NSString).substring(with: r)
            if raw.allSatisfy({ $0 == "\n" || $0 == EditorChar.placeholder }) { return }
            any = true
            if (value as? MarksAttribute)?.has(type) != true { all = false; stop.pointee = true }
        }
        return any && all
    }

    // MARK: - Markdown shortcuts

    /// Called when a space is typed at `location`: "- ", "1. ", "[] ", "# ",
    /// "> " at a paragraph's start turn into structure. Returns the new
    /// selection when a shortcut applied (the space is then not inserted).
    public static func markdownShortcut(_ text: Text, at location: Int) -> NSRange? {
        let paragraphs = EditorText.paragraphs(of: text)
        let p = paragraphs[paragraphIndex(at: location, in: paragraphs)]
        guard case .paragraph = p.block.textblock else { return nil }
        let prefixRange = NSRange(location: p.contentRange.location, length: location - p.contentRange.location)
        let prefix = (text.string as NSString).substring(with: prefixRange).filter { $0 != EditorChar.placeholder }
        let apply: (NSMutableAttributedString, NSRange) -> Void
        switch prefix {
        case "-", "*", "+": apply = { toggleList(.bulletList, $0, range: $1) }
        case "[]", "[ ]": apply = { toggleList(.taskList, $0, range: $1) }
        case "[x]", "[X]":
            apply = { t, r in
                toggleList(.taskList, t, range: r)
                toggleTask(t, paragraphAt: r.location)
            }
        case "#", "##", "###": apply = { setTextblock(.heading(prefix.count), $0, range: $1) }
        case ">": apply = { toggleQuote($0, range: $1) }
        case "```": apply = { setTextblock(.code(language: nil), $0, range: $1) }
        default:
            guard prefix.count >= 2, prefix.last == "." || prefix.last == ")", let n = Int(prefix.dropLast()), n > 0 else { return nil }
            apply = { t, r in
                toggleList(.orderedList, t, range: r)
                if n != 1 { setListStart(n, t, at: r.location) }
            }
        }
        text.deleteCharacters(in: prefixRange)
        let at = NSRange(location: prefixRange.location, length: 0)
        apply(text, at)
        normalize(text, selection: at)
        return at
    }

    static func setListStart(_ start: Int, _ text: Text, at location: Int) {
        let paragraphs = EditorText.paragraphs(of: text)
        guard let list = paragraphs[paragraphIndex(at: location, in: paragraphs)].block.list else { return }
        let updated = BlockContainer(list.kind, id: list.id, attrs: ["start": .number(Double(start))])
        for p in paragraphs where p.range.length > 0 && p.block.containers.contains(where: { $0.id == list.id }) {
            setBlock(p.block.with(containers: p.block.containers.map { $0.id == list.id ? updated : $0 }), p.range, in: text)
        }
    }

    // MARK: - Helpers

    private static func touched(_ text: NSAttributedString, _ range: NSRange) -> [EditorText.Paragraph] {
        let paragraphs = EditorText.paragraphs(of: text)
        return paragraphs.filter { p in
            p.range.length > 0 && (NSIntersectionRange(p.range, range).length > 0
                || (range.length == 0 && range.location >= p.range.location && range.location <= p.contentRange.upperBound))
        }
    }

    /// Items match their list: taskItem in a taskList, listItem otherwise.
    private static func itemKinds(_ containers: [BlockContainer]) -> [BlockContainer] {
        var out = containers
        for i in out.indices where out[i].kind.isItem && i > 0 {
            let wantsTask = out[i - 1].kind == .taskList
            if wantsTask, out[i].kind != .taskItem {
                out[i] = BlockContainer(.taskItem, id: out[i].id, attrs: ["checked": .bool(false)])
            } else if !wantsTask, out[i].kind == .taskItem {
                out[i] = BlockContainer(.listItem, id: out[i].id)
            }
        }
        return out
    }

    // MARK: - List numbers

    /// The number each ordered-list item's first paragraph shows, by paragraph index.
    public static func ordinals(_ paragraphs: [EditorText.Paragraph]) -> [Int: Int] {
        var seen: [String: [String]] = [:]
        var out: [Int: Int] = [:]
        var previousItem: String?
        for (i, p) in paragraphs.enumerated() {
            guard let list = p.block.list, list.kind == .orderedList, let item = p.block.item else {
                previousItem = p.block.item?.id
                continue
            }
            var items = seen[list.id] ?? []
            if !items.contains(item.id) { items.append(item.id) }
            seen[list.id] = items
            if previousItem != item.id {
                out[i] = (list.attrs?["start"]?.int ?? 1) + (items.firstIndex(of: item.id) ?? 0)
            }
            previousItem = item.id
        }
        return out
    }
}
