//
//  The native document editor: one TextKit 2 text view for the whole body.
//
//  • Text and structure: EditorText (semantic attributes) ↔ DocumentNode;
//    Return / Backspace / toolbar / markdown shortcuts go through
//    EditorCommands, plain typing through the text view itself.
//  • Look: EditorStyle sets fonts and paragraph styles; BlockFragment draws
//    bullets, numbers, checkboxes, quote rules and code boxes in the indent,
//    so the text holds no marker characters. Images, files, tables and rules
//    are attachments showing the reader's own views.
//  • Sync: every change is written right away, stating the version it was
//    made on. When others changed the document meanwhile the write is
//    refused (CollabSession.Stale) and the local change is replayed on top
//    of theirs (rebase), then written again — so nobody's typing is lost.
//    Others' changes arrive as whole documents and replace the text in place,
//    the cursor carried across.
//

import SwiftUI
import TrackrKit
import UIKit

// MARK: - SwiftUI wrapper

struct DocumentEditor: UIViewRepresentable {
    let doc: OpenDocument
    let initial: DocumentNode
    let state: EditorState
    @Binding var height: CGFloat

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays

    func makeCoordinator() -> EditorController {
        EditorController(doc: doc, state: state, overlays: overlays)
    }

    func makeUIView(context: Context) -> EditorTextView {
        let controller = context.coordinator
        let workspace = workspace, shell = shell, overlays = overlays
        controller.makeAtomView = { node in
            AnyView(AtomView(node: node)
                .environment(workspace)
                .environment(shell)
                .environment(overlays))
        }
        let view = controller.makeTextView()
        controller.load(initial, version: doc.version)
        controller.onHeight = { h in if abs(h - height) > 0.5 { height = h } }
        return view
    }

    func updateUIView(_ view: EditorTextView, context: Context) {
        context.coordinator.onHeight = { h in if abs(h - height) > 0.5 { height = h } }
        // A dropped connection pauses typing; the editor (and its text) stays.
        let editable = doc.canEdit
        if view.isEditable != editable { view.isEditable = editable }
    }

    /// The text view doesn't scroll; it's as tall as its text at the offered width.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: EditorTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        context.coordinator.layoutWidthChanged(width)
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(ceil(fitted.height), 24) + 8)
    }

    static func dismantleUIView(_ view: EditorTextView, coordinator: EditorController) {
        coordinator.detach()
    }
}

/// Toolbar state: what the selection is in, and the actions.
@Observable @MainActor
final class EditorState {
    var marks: Set<String> = []
    var textblock: Textblock = .paragraph
    var list: BlockContainer.Kind?
    var inQuote = false
    var isEmpty = true
    var isFocused = false
    @ObservationIgnored weak var controller: EditorController?

    func run(_ action: EditorAction) { controller?.perform(action) }

    /// Unticked to-dos in the document (see EditorTodos).
    func openTodos() -> [EditorCommands.Todo] { controller?.openTodos() ?? [] }

    /// Ticks each to-do and links it to the task it became.
    func completeTodos(_ links: [EditorCommands.TodoLink]) { controller?.completeTodos(links) }
}

enum EditorAction: Equatable {
    case mark(String)
    case textblock(Textblock)
    case list(BlockContainer.Kind)
    case quote
    case indent, outdent
    case undo, redo
    case dismiss
}

// MARK: - Text view

final class EditorTextView: UITextView {
    weak var controller: EditorController?

    /// Undo is the document's (only this client's changes, see CollabSession).
    override var undoManager: UndoManager? { nil }

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(title: "Rückgängig", action: #selector(undoKey), input: "z", modifierFlags: .command),
            UIKeyCommand(title: "Wiederholen", action: #selector(redoKey), input: "z", modifierFlags: [.command, .shift]),
            UIKeyCommand(title: "Fett", action: #selector(boldKey), input: "b", modifierFlags: .command),
            UIKeyCommand(title: "Kursiv", action: #selector(italicKey), input: "i", modifierFlags: .command),
            UIKeyCommand(title: "Einrücken", action: #selector(indentKey), input: "\t", modifierFlags: []),
            UIKeyCommand(title: "Ausrücken", action: #selector(outdentKey), input: "\t", modifierFlags: .shift),
        ]
    }

    @objc private func undoKey() { controller?.perform(.undo) }
    @objc private func redoKey() { controller?.perform(.redo) }
    @objc private func boldKey() { controller?.perform(.mark("bold")) }
    @objc private func italicKey() { controller?.perform(.mark("italic")) }
    @objc private func indentKey() { controller?.perform(.indent) }
    @objc private func outdentKey() { controller?.perform(.outdent) }
}

// MARK: - Controller

@MainActor
final class EditorController: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
    private let doc: OpenDocument
    private let state: EditorState
    private let overlays: OverlayCenter
    private(set) var textView: EditorTextView!
    var makeAtomView: (@MainActor @Sendable (DocumentNode) -> AnyView)?
    var onHeight: ((CGFloat) -> Void)?

    /// The text as of the last version both sides agree on (written or received).
    private var baseString = ""
    private var baseVersion = 0
    private var writing = false
    private var dirty = false
    /// Others' change that arrived mid-composition (IME) — applied after.
    private var deferredRemote: (DocumentNode, Int)?
    private(set) var decorations: [Int: Decoration] = [:]
    private var attachments: [DocumentNode: AtomAttachment] = [:]
    private var lastWidth: CGFloat = 0

    init(doc: OpenDocument, state: EditorState, overlays: OverlayCenter) {
        self.doc = doc
        self.state = state
        self.overlays = overlays
        super.init()
        state.controller = self
    }

    func makeTextView() -> EditorTextView {
        let view = EditorTextView(usingTextLayoutManager: true)
        view.controller = self
        view.delegate = self
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.autocorrectionType = .default
        view.smartDashesType = .no
        view.smartQuotesType = .default
        view.allowsEditingTextAttributes = false
        view.keyboardDismissMode = .interactive
        view.textLayoutManager?.delegate = self
        #if !targetEnvironment(macCatalyst)
        // No on-screen keyboard on the Mac: DocumentScreen pins the toolbar instead.
        view.inputAccessoryView = makeToolbar()
        #endif

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)
        textView = view
        return view
    }

    func detach() {
        doc.onRemoteChange = nil
        state.controller = nil
    }

    // MARK: Loading & replacing

    func load(_ document: DocumentNode, version: Int) {
        let text = EditorText.attributed(from: document)
        textView.textStorage.setAttributedString(text)
        baseString = text.string
        baseVersion = version
        restyle()
        doc.onRemoteChange = { [weak self] doc, version in self?.remoteChanged(doc, version: version) }
        updateState()
    }

    /// Others changed the document (or undo/redo did): take it, keep the cursor.
    private func remoteChanged(_ document: DocumentNode, version: Int) {
        guard version != baseVersion || document != EditorText.document(from: textView.textStorage) else { return }
        // Our own pending change will hit Stale and rebase onto this.
        if writing || dirty { return }
        if textView.markedTextRange != nil {
            deferredRemote = (document, version)
            return
        }
        replace(with: document)
        baseVersion = version
    }

    private func replace(with document: DocumentNode) {
        let new = EditorText.attributed(from: document)
        let storage = textView.textStorage
        let old = storage.string
        let selection = textView.selectedRange
        let (prefix, suffix) = Self.commonEnds(old as NSString, new.string as NSString)
        let oldMiddle = NSRange(location: prefix, length: (old as NSString).length - prefix - suffix)
        let newMiddle = NSRange(location: prefix, length: (new.string as NSString).length - prefix - suffix)
        storage.beginEditing()
        storage.replaceCharacters(in: oldMiddle, with: new.attributedSubstring(from: newMiddle))
        // Attribute-only changes (a ticked box elsewhere) come along too.
        for key in [NSAttributedString.Key.trackrBlock, .trackrMarks] {
            storage.removeAttribute(key, range: NSRange(location: 0, length: storage.length))
            new.enumerateAttribute(key, in: NSRange(location: 0, length: new.length)) { value, range, _ in
                if let value { storage.addAttribute(key, value: value, range: range) }
            }
        }
        storage.endEditing()
        baseString = storage.string
        textView.selectedRange = Self.map(selection, prefix: prefix, oldMiddle: oldMiddle, newMiddle: newMiddle)
        restyle()
        updateState()
    }

    // MARK: Writing

    private func changed() {
        guard textView.markedTextRange == nil else { return }
        let selection = EditorCommands.normalize(textView.textStorage, selection: textView.selectedRange)
        if selection != textView.selectedRange { textView.selectedRange = selection }
        restyle()
        updateState()
        dirty = true
        if !writing { Task { await flush() } }
    }

    private func flush() async {
        writing = true
        defer { writing = false }
        while dirty {
            dirty = false
            let edited = EditorText.document(from: textView.textStorage)
            let editedString = textView.textStorage.string
            do {
                try await doc.write(edited, basedOn: baseVersion)
                baseString = editedString
            } catch let stale as CollabSession.Stale {
                rebase(onto: stale.latest, version: stale.version)
                dirty = true
            } catch {
                overlays.error(error)
                return
            }
        }
        if let (document, version) = deferredRemote {
            deferredRemote = nil
            remoteChanged(document, version: version)
        }
    }

    /// Replay what changed here since `baseString` on top of `latest`: the
    /// local edit as one replaced range, placed where it lands in their text.
    private func rebase(onto latest: DocumentNode, version: Int) {
        let theirs = NSMutableAttributedString(attributedString: EditorText.attributed(from: latest))
        let mine = textView.textStorage
        let base = baseString as NSString
        let (lp, ls) = Self.commonEnds(base, mine.string as NSString)
        let (rp, rs) = Self.commonEnds(base, theirs.string as NSString)
        let baseLength = base.length
        let theirLength = (theirs.string as NSString).length
        let map = { (pos: Int) -> Int in
            if pos <= rp { return pos }
            if pos >= baseLength - rs { return pos + theirLength - baseLength }
            return theirLength - rs
        }
        let start = map(lp)
        let end = max(start, map(baseLength - ls))
        let insertion = mine.attributedSubstring(from: NSRange(location: lp, length: (mine.string as NSString).length - lp - ls))
        // Their text was converted afresh (new container ids): carry the ids
        // over so a new item lands in the same list, not a list of its own.
        let ids = EditorText.containerIDMap(from: mine, to: theirs)
        theirs.replaceCharacters(in: NSRange(location: start, length: end - start), with: insertion)
        EditorText.remapContainers(theirs, in: NSRange(location: start, length: insertion.length), using: ids)
        let cursor = textView.selectedRange.location
        let newCursor = cursor >= lp ? start + min(cursor - lp, insertion.length) : map(cursor)
        let selection = EditorCommands.normalize(theirs, selection: NSRange(location: newCursor, length: 0))
        mine.setAttributedString(theirs)
        textView.selectedRange = selection
        baseString = EditorText.attributed(from: latest).string
        baseVersion = version
        restyle()
    }

    // MARK: Delegate

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard textView.markedTextRange == nil else { return true }
        let storage = textView.textStorage
        if text == "\n" {
            textView.selectedRange = EditorCommands.splitParagraph(storage, selection: range)
            changed()
            scrollToCaret()
            return false
        }
        if text.isEmpty, range.length <= 1, textView.selectedRange.length == 0 {
            let location = textView.selectedRange.location
            if let selection = EditorCommands.joinBackward(storage, at: location) {
                textView.selectedRange = selection
                changed()
                return false
            }
        }
        if text == " ", range.length == 0, let selection = EditorCommands.markdownShortcut(storage, at: range.location) {
            textView.selectedRange = selection
            Task { await doc.endUndoStep() }
            changed()
            return false
        }
        // Plain typing or pasting: remember which paragraph it goes into, so
        // the new characters get that paragraph's block — UIKit would hand
        // them the attributes of the "\n" before (the heading above, say).
        let paragraphs = EditorText.paragraphs(of: storage)
        if !paragraphs.isEmpty {
            let p = paragraphs[EditorCommands.paragraphIndex(at: range.location, in: paragraphs)]
            pendingInsert = (range.location, (text as NSString).length, p.block, typingMarks)
        }
        return true
    }

    /// The text that's about to be typed: where, how long, into which block, with which marks.
    private var pendingInsert: (location: Int, length: Int, block: BlockAttribute, marks: MarksAttribute?)?
    /// Marks for what's typed next (from the cursor, or toggled in the toolbar).
    private var typingMarks: MarksAttribute?

    func textViewDidChange(_ textView: UITextView) {
        if let insert = pendingInsert, textView.markedTextRange == nil {
            pendingInsert = nil
            let storage = textView.textStorage
            let range = NSRange(location: insert.location, length: min(insert.length, storage.length - insert.location))
            if range.length > 0 {
                storage.addAttribute(.trackrBlock, value: insert.block, range: range)
                if let marks = insert.marks, !marks.marks.isEmpty {
                    storage.addAttribute(.trackrMarks, value: marks, range: range)
                } else {
                    storage.removeAttribute(.trackrMarks, range: range)
                }
            }
        }
        changed()
        scrollToCaret()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        typingAttributesFromSelection()
        updateState()
        scrollToCaret()
    }

    func textViewDidBeginEditing(_ textView: UITextView) { state.isFocused = true }
    func textViewDidEndEditing(_ textView: UITextView) {
        state.isFocused = false
        Task { await doc.endUndoStep() }
    }

    /// New text takes the paragraph's block (never the "\n" before it) and
    /// the marks of the character before the cursor in the same paragraph.
    private func typingAttributesFromSelection() {
        let storage = textView.textStorage
        let location = textView.selectedRange.location
        let paragraphs = EditorText.paragraphs(of: storage)
        guard !paragraphs.isEmpty else { return }
        let p = paragraphs[EditorCommands.paragraphIndex(at: location, in: paragraphs)]
        var marks: MarksAttribute?
        if location > p.contentRange.location {
            marks = storage.attribute(.trackrMarks, at: location - 1, effectiveRange: nil) as? MarksAttribute
            if marks?.has("code") == true || marks?.link != nil {
                // Inline code and links don't extend past their end.
                let next = location < p.contentRange.upperBound ? storage.attribute(.trackrMarks, at: location, effectiveRange: nil) as? MarksAttribute : nil
                if next != marks { marks = MarksAttribute(marks!.marks.filter { $0.type != "code" && $0.type != "link" }) }
            }
        }
        typingMarks = marks
        var attrs = EditorStyle.attributes(for: p.block, marks: marks, checked: p.block.item?.isChecked == true && p.block.list?.kind == .taskList)
        attrs[.trackrBlock] = p.block
        if let marks, !marks.marks.isEmpty { attrs[.trackrMarks] = marks }
        attrs[.paragraphStyle] = storage.length > 0 ? storage.attribute(.paragraphStyle, at: min(p.range.location, storage.length - 1), effectiveRange: nil) : nil
        textView.typingAttributes = attrs.compactMapValues { $0 }
    }

    // MARK: Actions

    func perform(_ action: EditorAction) {
        let storage = textView.textStorage
        let range = textView.selectedRange
        switch action {
        case .mark(let type):
            if range.length > 0 {
                EditorCommands.toggleMark(type, storage, range: range)
            } else {
                // Toggle for what's typed next.
                var marks = (textView.typingAttributes[.trackrMarks] as? MarksAttribute)?.marks ?? []
                if marks.contains(where: { $0.type == type }) { marks.removeAll { $0.type == type } } else { marks.append(.init(type: type)) }
                var attrs = textView.typingAttributes
                attrs[.trackrMarks] = marks.isEmpty ? nil : MarksAttribute(marks)
                let block = attrs[.trackrBlock] as? BlockAttribute ?? BlockAttribute(.paragraph)
                attrs.merge(EditorStyle.attributes(for: block, marks: marks.isEmpty ? nil : MarksAttribute(marks), checked: false)) { $1 }
                textView.typingAttributes = attrs
                typingMarks = marks.isEmpty ? nil : MarksAttribute(marks)
                state.marks = Set(marks.map(\.type))
                return
            }
        case .textblock(let textblock): EditorCommands.setTextblock(textblock, storage, range: range)
        case .list(let kind): EditorCommands.toggleList(kind, storage, range: range)
        case .quote: EditorCommands.toggleQuote(storage, range: range)
        case .indent: EditorCommands.indent(storage, range: range)
        case .outdent: EditorCommands.outdent(storage, range: range)
        case .undo, .redo:
            Task {
                do {
                    let result = action == .undo ? try await doc.undo() : try await doc.redo()
                    if let result { replace(with: result) }
                } catch {
                    overlays.error(error)
                }
            }
            return
        case .dismiss:
            textView.resignFirstResponder()
            return
        }
        Task { await doc.endUndoStep() }
        textView.selectedRange = range
        changed()
    }

    // MARK: To-dos → tasks

    func openTodos() -> [EditorCommands.Todo] {
        guard textView != nil else { return [] }
        return EditorCommands.openTodos(textView.textStorage)
    }

    func completeTodos(_ links: [EditorCommands.TodoLink]) {
        guard textView != nil, !links.isEmpty else { return }
        let storage = textView.textStorage
        let selection = textView.selectedRange
        var changedAny = false
        for link in links where EditorCommands.completeTodo(storage, link) { changedAny = true }
        guard changedAny else { return }
        Task { await doc.endUndoStep() }
        let location = min(selection.location, storage.length)
        textView.selectedRange = NSRange(location: location, length: 0)
        changed()
    }

    // MARK: Checkboxes

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        taskParagraph(at: gesture.location(in: textView)) != nil
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard let location = taskParagraph(at: gesture.location(in: textView)) else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let selection = textView.selectedRange
        EditorCommands.toggleTask(textView.textStorage, paragraphAt: location)
        Task { await doc.endUndoStep() }
        textView.selectedRange = selection
        changed()
    }

    /// The paragraph start offset when `point` hits a task's checkbox.
    private func taskParagraph(at point: CGPoint) -> Int? {
        guard let layout = textView.textLayoutManager,
              let fragment = layout.textLayoutFragment(for: point),
              let content = layout.textContentManager,
              let start = Optional(content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)),
              let decoration = decorations[start], case .task = decoration.marker
        else { return nil }
        let frame = fragment.layoutFragmentFrame
        let line = fragment.textLineFragments.first
        let firstLine = line?.typographicBounds ?? .zero
        let textStart = frame.minX + firstLine.minX + (line.map { $0.locationForCharacter(at: 0).x } ?? 0)
        let markerX = textStart - decoration.markerWidth
        let hit = CGRect(x: markerX - 8, y: frame.minY + firstLine.minY - 6, width: decoration.markerWidth + 8, height: firstLine.height + 12)
        return hit.contains(point) ? start : nil
    }

    // MARK: Styling

    func layoutWidthChanged(_ width: CGFloat) {
        guard width > 0 else { return }
        lastWidth = width
    }

    private func restyle() {
        let storage = textView.textStorage
        let paragraphs = EditorText.paragraphs(of: storage)
        let decorated = EditorStyle.decorations(for: paragraphs)
        var map: [Int: Decoration] = [:]
        storage.beginEditing()
        for (i, p) in paragraphs.enumerated() where p.range.length > 0 {
            map[p.range.location] = decorated[i]
            let block = p.block
            let checked = block.list?.kind == .taskList && block.item?.isChecked == true
            let paragraph = EditorStyle.paragraphStyle(block, previous: i > 0 ? paragraphs[i - 1].block : nil)
            for key in EditorStyle.displayKeys { storage.removeAttribute(key, range: p.range) }
            storage.enumerateAttribute(.trackrMarks, in: p.range) { value, range, _ in
                storage.addAttributes(EditorStyle.attributes(for: block, marks: value as? MarksAttribute, checked: checked), range: range)
            }
            storage.addAttribute(.paragraphStyle, value: paragraph, range: p.range)
            if case .atom(let node) = block.textblock {
                let ns = storage.string as NSString
                let object = ns.range(of: String(EditorChar.object), range: p.contentRange)
                if object.location != NSNotFound { storage.addAttribute(.attachment, value: attachment(for: node), range: object) }
            }
        }
        storage.endEditing()
        if map != decorations {
            decorations = map
            if let layout = textView.textLayoutManager { layout.invalidateLayout(for: layout.documentRange) }
        }
        state.isEmpty = !storage.string.contains { $0 != EditorChar.placeholder && $0 != "\n" }
        reportHeight()
    }

    private func attachment(for node: DocumentNode) -> AtomAttachment {
        if let cached = attachments[node] { return cached }
        let made = AtomAttachment(node: node, makeView: makeAtomView)
        attachments[node] = made
        return made
    }

    /// Text grew or shrank: have SwiftUI measure again (sizeThatFits).
    private func reportHeight() {
        guard let textView, lastWidth > 0 else { return }
        let size = textView.sizeThatFits(CGSize(width: lastWidth, height: .greatestFiniteMagnitude))
        onHeight?(ceil(size.height))
    }

    private func updateState() {
        let storage = textView.textStorage
        let paragraphs = EditorText.paragraphs(of: storage)
        guard !paragraphs.isEmpty else { return }
        let p = paragraphs[EditorCommands.paragraphIndex(at: textView.selectedRange.location, in: paragraphs)]
        state.textblock = p.block.textblock
        state.list = p.block.list?.kind
        state.inQuote = p.block.quoteDepth > 0
        let range = textView.selectedRange
        if range.length > 0 {
            state.marks = Set(["bold", "italic", "strike", "code", "underline"].filter { EditorCommands.isMarked($0, storage, range: range) })
        } else {
            state.marks = Set((textView.typingAttributes[.trackrMarks] as? MarksAttribute)?.marks.map(\.type) ?? [])
        }
    }

    // MARK: Caret

    /// The editor sits in the screen's scroll view; keep the caret above the keyboard.
    private func scrollToCaret() {
        guard textView.isFirstResponder, let position = textView.selectedTextRange?.end else { return }
        var view: UIView? = textView.superview
        while let v = view, !(v is UIScrollView) { view = v.superview }
        guard let scroll = view as? UIScrollView else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let caret = self.textView.caretRect(for: position)
            let rect = self.textView.convert(caret, to: scroll).insetBy(dx: 0, dy: -60)
            scroll.scrollRectToVisible(rect, animated: true)
        }
    }

    // MARK: Toolbar

    private func makeToolbar() -> UIView {
        let host = UIHostingController(rootView: EditorToolbar(state: state))
        host.view.backgroundColor = .clear
        host.sizingOptions = [.intrinsicContentSize]
        let container = ToolbarContainer(frame: CGRect(x: 0, y: 0, width: 320, height: 56))
        container.host = host
        host.view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: container.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    // MARK: Helpers

    static func commonEnds(_ a: NSString, _ b: NSString) -> (prefix: Int, suffix: Int) {
        let limit = min(a.length, b.length)
        var prefix = 0
        while prefix < limit, a.character(at: prefix) == b.character(at: prefix) { prefix += 1 }
        var suffix = 0
        while suffix < limit - prefix, a.character(at: a.length - 1 - suffix) == b.character(at: b.length - 1 - suffix) { suffix += 1 }
        return (prefix, suffix)
    }

    /// A selection carried across a replaced middle.
    static func map(_ selection: NSRange, prefix: Int, oldMiddle: NSRange, newMiddle: NSRange) -> NSRange {
        let delta = newMiddle.length - oldMiddle.length
        func point(_ p: Int) -> Int {
            if p <= prefix { return p }
            if p >= oldMiddle.upperBound { return p + delta }
            return min(p, newMiddle.upperBound)
        }
        let start = point(selection.location)
        let end = point(selection.upperBound)
        return NSRange(location: start, length: max(0, end - start))
    }
}

private final class ToolbarContainer: UIView {
    var host: UIViewController?
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 56) }
}

// MARK: - Layout fragments

extension EditorController: NSTextLayoutManagerDelegate {
    nonisolated func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager,
        textLayoutFragmentFor location: any NSTextLocation,
        in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        var offset = -1
        if let content = textLayoutManager.textContentManager {
            offset = content.offset(from: content.documentRange.location, to: textElement.elementRange?.location ?? location)
        }
        let key = offset
        // TextKit asks on the main thread; the table lives there.
        let decoration: Decoration? = MainActor.assumeIsolated { decorations[key] }
        let fragment = BlockFragment(textElement: textElement, range: textElement.elementRange)
        fragment.decoration = decoration ?? Decoration()
        return fragment
    }
}

/// Palette and measures for drawing off the main actor (TextKit draws
/// fragments wherever it likes). Same values as Theme.swift / EditorStyle.
private nonisolated enum Ink {
    private static func uiColor(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    /// Resolved for the appearance being drawn (TextKit draws inside the
    /// view's draw pass, where `UITraitCollection.current` is the view's).
    private static func color(_ light: UInt32, _ dark: UInt32) -> CGColor {
        (UITraitCollection.current.userInterfaceStyle == .dark ? uiColor(dark) : uiColor(light)).cgColor
    }
    static var ink: CGColor { color(0x1B1B19, 0xEDEDE8) }
    static var inkSoft: CGColor { color(0x3B3B37, 0xCBCBC4) }
    static var secondary: UIColor { UIColor(cgColor: color(0x74746D, 0x9C9C94)) }
    static var tertiary: CGColor { color(0xA4A49C, 0x6E6E67) }
    static var lime: CGColor { uiColor(0xCDEA7C).cgColor }
    static var card: CGColor { color(0xF5F5F2, 0x20201E) }
    static var cardBorder: CGColor { color(0xE5E5E0, 0x30302C) }
    static let codeInset: CGFloat = 16
    static let quoteIndent: CGFloat = 17
}

/// Draws a paragraph's furniture around its text: the list marker on the
/// first line, quote rules down the left, the code box behind.
nonisolated final class BlockFragment: NSTextLayoutFragment {
    var decoration = Decoration()

    override var renderingSurfaceBounds: CGRect {
        let base = super.renderingSurfaceBounds
        let frame = layoutFragmentFrame
        return base.union(CGRect(x: -frame.minX, y: -16, width: max(frame.width, base.maxX) + 32, height: frame.height + 32))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        let d = decoration
        let frame = layoutFragmentFrame
        context.saveGState()

        if d.isCode {
            let firstLine = textLineFragments.first
            let start = point.x + (firstLine?.typographicBounds.minX ?? 0) + (firstLine.map { $0.locationForCharacter(at: 0).x } ?? 0)
            let box = CGRect(x: start - Ink.codeInset, y: point.y - 12,
                             width: frame.maxX - start + Ink.codeInset * 2 - frame.minX, height: frame.height + 24 - 14)
            let path = UIBezierPath(roundedRect: box, cornerRadius: 12)
            context.setFillColor(Ink.card)
            context.addPath(path.cgPath)
            context.fillPath()
            context.setStrokeColor(Ink.cardBorder)
            context.setLineWidth(1)
            context.addPath(UIBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 12).cgPath)
            context.strokePath()
        }

        // Where this paragraph's text starts on its first line; markers and
        // rules are placed from there (the fragment origin may already be indented).
        let line = textLineFragments.first
        let bounds = line?.typographicBounds ?? .zero
        let textStart = point.x + bounds.minX + (line.map { $0.locationForCharacter(at: 0).x } ?? 0)
        let paragraphStart = textStart - d.textIndent

        for level in 0 ..< d.quoteDepth {
            let x = paragraphStart + CGFloat(level) * Ink.quoteIndent
            context.setFillColor(Ink.ink)
            context.fill(CGRect(x: x, y: point.y - 3, width: 3, height: frame.height + 6))
        }

        if let line {
            let baseline = point.y + bounds.minY + line.glyphOrigin.y
            let markerX = textStart - d.markerWidth
            let size = d.fontSize
            switch d.marker {
            case .bullet(let nested):
                let r: CGFloat = 2.75
                let center = CGPoint(x: markerX + 8 + r, y: baseline - size * 0.33)
                let dot = CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
                if nested {
                    context.setStrokeColor(Ink.inkSoft)
                    context.setLineWidth(1.2)
                    context.strokeEllipse(in: dot.insetBy(dx: 0.6, dy: 0.6))
                } else {
                    context.setFillColor(Ink.inkSoft)
                    context.fillEllipse(in: dot)
                }
            case .number(let n):
                let label = NSAttributedString(string: "\(n).", attributes: [
                    .font: UIFont(name: "Geist-Regular", size: size)?.monospacedDigits ?? .monospacedDigitSystemFont(ofSize: size, weight: .regular),
                    .foregroundColor: Ink.secondary,
                ])
                let width = label.size().width
                let font = label.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
                label.draw(at: CGPoint(x: markerX + d.markerWidth - 7 - width, y: baseline - (font?.ascender ?? size * 0.8)))
            case .task(let checked):
                let side: CGFloat = 18
                let box = CGRect(x: markerX, y: baseline - size * 0.36 - side / 2, width: side, height: side)
                if checked {
                    context.setFillColor(Ink.ink)
                    context.fillEllipse(in: box)
                    context.setStrokeColor(Ink.lime)
                    context.setLineWidth(2)
                    context.setLineCap(.round)
                    context.setLineJoin(.round)
                    let inset = box.insetBy(dx: side * 0.28, dy: side * 0.28)
                    context.move(to: CGPoint(x: inset.minX, y: inset.midY + inset.height * 0.05))
                    context.addLine(to: CGPoint(x: inset.minX + inset.width * 0.38, y: inset.maxY - inset.height * 0.08))
                    context.addLine(to: CGPoint(x: inset.maxX, y: inset.minY + inset.height * 0.1))
                    context.strokePath()
                } else {
                    context.setStrokeColor(Ink.tertiary)
                    context.setLineWidth(1.5)
                    context.strokeEllipse(in: box.insetBy(dx: 0.75, dy: 0.75))
                }
            case .none:
                break
            }
        }
        context.restoreGState()
        super.draw(at: point, in: context)
    }
}

private nonisolated extension UIFont {
    var monospacedDigits: UIFont {
        let features: [[UIFontDescriptor.FeatureKey: Int]] = [[.type: kNumberSpacingType, .selector: kMonospacedNumbersSelector]]
        return UIFont(descriptor: fontDescriptor.addingAttributes([.featureSettings: features]), size: pointSize)
    }
}

// MARK: - Atoms (image, file, table, rule)

nonisolated final class AtomAttachment: NSTextAttachment {
    let node: DocumentNode
    let makeView: (@MainActor @Sendable (DocumentNode) -> AnyView)?

    init(node: DocumentNode, makeView: (@MainActor @Sendable (DocumentNode) -> AnyView)?) {
        self.node = node
        self.makeView = makeView
        super.init(data: nil, ofType: nil)
        allowsTextAttachmentView = true
    }

    required init?(coder: NSCoder) { fatalError("not coded") }

    override func viewProvider(for parentView: UIView?, location: any NSTextLocation, textContainer: NSTextContainer?) -> NSTextAttachmentViewProvider? {
        let provider = AtomViewProvider(textAttachment: self, parentView: parentView, textLayoutManager: textContainer?.textLayoutManager, location: location)
        provider.tracksTextAttachmentViewBounds = true
        return provider
    }
}

nonisolated final class AtomViewProvider: NSTextAttachmentViewProvider {
    private nonisolated(unsafe) var host: UIHostingController<AnyView>?

    override func loadView() {
        makeHost()
    }

    /// TextKit calls providers on the main thread; SwiftUI hosting needs it.
    private func makeHost() {
        nonisolated(unsafe) let provider = self
        MainActor.assumeIsolated {
            guard provider.host == nil, let atom = provider.textAttachment as? AtomAttachment else { return }
            let host = UIHostingController(rootView: atom.makeView?(atom.node) ?? AnyView(EmptyView()))
            host.view.backgroundColor = .clear
            provider.host = host
            provider.view = host.view
        }
    }

    override func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any],
        location: any NSTextLocation,
        textContainer: NSTextContainer?,
        proposedLineFragment: CGRect,
        position: CGPoint
    ) -> CGRect {
        let width = max(40, proposedLineFragment.width - position.x)
        makeHost()
        nonisolated(unsafe) let provider = self
        let height: CGFloat = MainActor.assumeIsolated {
            provider.host?.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height ?? 44
        }
        return CGRect(x: 0, y: 0, width: width, height: max(20, height))
    }
}

/// A non-text block inside the editor: the reader's own view for it.
private struct AtomView: View {
    let node: DocumentNode

    var body: some View {
        Group {
            switch node.type {
            case "image":
                DocumentImage(src: node.attrs?["src"]?.string ?? "", alt: node.attrs?["alt"]?.string)
                    .frame(maxWidth: .infinity, alignment: .leading)
            case "fileAttachment":
                DocumentFileChip(id: node.attrs?["id"]?.string ?? "", filename: node.attrs?["filename"]?.string ?? "",
                                 size: node.attrs?["size"]?.int ?? 0)
            case "table":
                if case .table(let rows, let header) = DocumentNode(type: "doc", content: [node]).blocks.first?.kind {
                    DocumentTable(rows: rows, headerRow: header)
                }
            case "horizontalRule":
                Rectangle().fill(Palette.cardBorder).frame(height: 1).frame(maxWidth: .infinity).padding(.vertical, 10)
            default:
                Text(node.plainText.isEmpty ? node.type : node.plainText)
                    .font(.geist(14)).foregroundStyle(Palette.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Toolbar

/// Above the keyboard: undo/redo, marks, block types, lists, quote, indent.
/// On the Mac (no keyboard to ride on) it's pinned below the document.
struct EditorToolbar: View {
    let state: EditorState

    var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    tool("arrow.uturn.backward", "Rückgängig", on: false) { state.run(.undo) }
                    tool("arrow.uturn.forward", "Wiederholen", on: false) { state.run(.redo) }
                    divider
                    textTool("H1", on: state.textblock == .heading(1)) { state.run(.textblock(.heading(1))) }
                    textTool("H2", on: state.textblock == .heading(2)) { state.run(.textblock(.heading(2))) }
                    textTool("H3", on: state.textblock == .heading(3)) { state.run(.textblock(.heading(3))) }
                    divider
                    tool("bold", "Fett", on: state.marks.contains("bold")) { state.run(.mark("bold")) }
                    tool("italic", "Kursiv", on: state.marks.contains("italic")) { state.run(.mark("italic")) }
                    tool("strikethrough", "Durchgestrichen", on: state.marks.contains("strike")) { state.run(.mark("strike")) }
                    tool("chevron.left.forwardslash.chevron.right", "Code", on: state.marks.contains("code")) { state.run(.mark("code")) }
                    divider
                    tool("list.bullet", "Liste", on: state.list == .bulletList) { state.run(.list(.bulletList)) }
                    tool("list.number", "Nummeriert", on: state.list == .orderedList) { state.run(.list(.orderedList)) }
                    tool("checklist", "Checkliste", on: state.list == .taskList) { state.run(.list(.taskList)) }
                    tool("text.quote", "Zitat", on: state.inQuote) { state.run(.quote) }
                    tool("curlybraces", "Codeblock", on: isCode) { state.run(.textblock(.code(language: nil))) }
                    divider
                    tool("decrease.indent", "Ausrücken", on: false) { state.run(.outdent) }
                    tool("increase.indent", "Einrücken", on: false) { state.run(.indent) }
                }
                .padding(.horizontal, 6)
            }
            .scrollIndicators(.hidden)
            #if !targetEnvironment(macCatalyst)
            Button { state.run(.dismiss) } label: {
                Image(systemName: "keyboard.chevron.compact.down")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.surface)
                    .frame(width: 40, height: 40)
                    .background(Palette.ink, in: .circle)
            }
            .buttonStyle(.press)
            .accessibilityLabel("Tastatur ausblenden")
            #endif
        }
        .padding(.leading, 4)
        .padding(.trailing, 8)
        .frame(height: 52)
        .background(Palette.raised, in: .capsule)
        .overlay(Capsule().strokeBorder(Palette.hairline))
        .floatingShadow(0.8)
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
        .animation(Motion.respecting(Motion.snappy), value: state.marks)
        .animation(Motion.respecting(Motion.snappy), value: state.textblock)
    }

    private var isCode: Bool { if case .code = state.textblock { true } else { false } }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(width: 1, height: 22).padding(.horizontal, 3)
    }

    private func tool(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(on ? Palette.surface : Palette.ink)
                .frame(width: 38, height: 38)
                .background(on ? Palette.ink : .clear, in: .circle)
        }
        .buttonStyle(.press)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func textTool(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.geist(13.5, .semibold))
                .foregroundStyle(on ? Palette.surface : Palette.ink)
                .frame(width: 38, height: 38)
                .background(on ? Palette.ink : .clear, in: .circle)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Überschrift \(title.dropFirst())")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
