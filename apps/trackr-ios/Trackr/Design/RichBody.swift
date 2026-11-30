//
//  Message/comment/description bodies: inline markdown plus the web's
//  @-mention (`@[Name](id)`) and `!` reference (`~[WEB-12](task:id)`)
//  tokens, drawn as quiet neutral pills. Names are re-resolved from the
//  directory so renames show; references are links that open the ticket,
//  task or project in place (`.opensReferences()`). Markdown tables (GFM
//  pipe tables) are cut out and drawn as a grid by `RichBodyText`.
//

import SwiftUI
import TrackrKit
import UIKit

enum RichBody {
    static let refScheme = "trackr-ref"
    private static let mentionScheme = "trackr-mention"

    /// - Parameters:
    ///   - size: body point size — pills use the same size, medium weight.
    ///   - name: current display name for a user id (nil keeps the stored one).
    static func attributed(
        _ text: String, size: CGFloat, name: (String) -> String? = { _ in nil }
    ) -> AttributedString {
        let segments = RichTokens.segments(text)
        let hasTokens = segments.contains { if case .text = $0 { false } else { true } }
        guard hasTokens else { return markdown(text) }

        // Tokens become markdown links with private schemes, so one parse
        // keeps emphasis that spans a pill intact; the runs are restyled after.
        // A hairline of room inside each pill's background.
        let pad = "\u{202F}" // narrow no-break: never wraps away from its pill
        var source = ""
        for segment in segments {
            switch segment {
            case .text(let value):
                source += value
            case .mention(let id, let stored):
                let label = "@" + (name(id) ?? stored)
                source += "[\(pad)\(escaped(label))\(pad)](\(mentionScheme)://user/\(encoded(id)))"
            case .ref(let type, let id, let display):
                source += "[\(pad)\(escaped(display))\(pad)](\(refScheme)://\(type.rawValue)/\(encoded(id)))"
            }
        }
        var out = markdown(source)
        // Attribute-only edits: the ranges stay valid (no text changes).
        let pills: [(Range<AttributedString.Index>, URL)] = out.runs[\.link].compactMap { link, range in
            guard let url = link, url.scheme == mentionScheme || url.scheme == refScheme else { return nil }
            return (range, url)
        }
        let pillFont = Font.geist(size, .medium)
        for (range, url) in pills {
            out[range].link = url.scheme == refScheme ? url : nil
            out[range].swiftUI.font = pillFont
            out[range].swiftUI.foregroundColor = Palette.ink
            out[range].swiftUI.backgroundColor = Palette.fill
        }
        return out
    }

    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    /// The reference a tapped link points to, if it's one of ours.
    static func reference(from url: URL) -> (type: API.RefType, id: String)? {
        guard url.scheme == refScheme, let host = url.host(), let type = API.RefType(rawValue: host) else { return nil }
        let id = url.path().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let id = id.removingPercentEncoding, !id.isEmpty else { return nil }
        return (type, id)
    }

    /// Backslash-escapes ASCII punctuation so a name can't turn into markup.
    private static func escaped(_ label: String) -> String {
        var out = ""
        for character in label {
            if character.isASCII, character.isPunctuation || character.isSymbol { out.append("\\") }
            out.append(character)
        }
        return out
    }

    private static func encoded(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/()"))) ?? id
    }
}

// MARK: - Blocks (text and tables)

extension RichBody {
    enum Block: Equatable {
        case text(String)
        /// Cell texts per row; the first row is the header.
        case table([[String]])
    }

    /// Splits a body into text runs and GFM pipe tables (a header row, a
    /// `---|---` delimiter row, then body rows until a blank line or a line
    /// without a pipe). Tables inside ``` fences stay text.
    static func blocks(_ text: String) -> [Block] {
        let lines = text.components(separatedBy: "\n")
        var blocks: [Block] = []
        var pending: [String] = []
        var inFence = false
        var i = 0

        func flushText() {
            let joined = pending.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !joined.isEmpty { blocks.append(.text(joined)) }
            pending = []
        }

        while i < lines.count {
            let line = lines[i]
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { inFence.toggle() }
            if !inFence, i + 1 < lines.count, line.contains("|"), isDelimiterRow(lines[i + 1]) {
                let header = cells(line)
                var rows = [header]
                var j = i + 2
                while j < lines.count, lines[j].contains("|"),
                      !lines[j].trimmingCharacters(in: .whitespaces).isEmpty {
                    var row = cells(lines[j])
                    // Pad or cut to the header's width, like GFM.
                    if row.count < header.count { row += Array(repeating: "", count: header.count - row.count) }
                    rows.append(Array(row.prefix(header.count)))
                    j += 1
                }
                flushText()
                blocks.append(.table(rows))
                i = j
                continue
            }
            pending.append(line)
            i += 1
        }
        flushText()
        return blocks
    }

    private static func isDelimiterRow(_ line: String) -> Bool {
        let parts = cells(line)
        guard !parts.isEmpty, line.contains("-") else { return false }
        return parts.allSatisfy { part in
            var core = Substring(part)
            if core.hasPrefix(":") { core = core.dropFirst() }
            if core.hasSuffix(":") { core = core.dropLast() }
            return !core.isEmpty && core.allSatisfy { $0 == "-" }
        }
    }

    /// The cells of one table row: outer pipes dropped, `\|` kept literal.
    private static func cells(_ line: String) -> [String] {
        var row = line.trimmingCharacters(in: .whitespaces)
        if row.hasPrefix("|") { row.removeFirst() }
        if row.hasSuffix("|"), !row.hasSuffix("\\|") { row.removeLast() }
        var out: [String] = []
        var cell = ""
        var escaped = false
        for character in row {
            if escaped {
                cell.append(character == "|" ? "|" : "\\\(character)")
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                out.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
            } else {
                cell.append(character)
            }
        }
        if escaped { cell.append("\\") }
        out.append(cell.trimmingCharacters(in: .whitespaces))
        return out
    }
}

/// A description, comment or message body: rich text, with markdown tables
/// drawn as a grid. The text can be selected and copied (drag on the Mac,
/// long-press on touch); `onTap` fires for a plain tap that isn't on a link
/// and doesn't just end a selection — the task panel uses it to start editing.
struct RichBodyText: View {
    let text: String
    var size: CGFloat
    var color: Color = Palette.inkSoft
    var onTap: (() -> Void)? = nil
    var name: (String) -> String? = { _ in nil }

    var body: some View {
        let blocks = RichBody.blocks(text)
        if blocks.count <= 1, case .text(let value)? = blocks.first {
            selectable(value)
        } else if blocks.isEmpty {
            selectable(text)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .text(let value):
                        selectable(value)
                    case .table(let rows):
                        RichTable(rows: rows, size: size - 1, name: name)
                            .textSelection(.enabled)
                            .contentShape(.rect)
                            .onTapGesture { onTap?() }
                    }
                }
            }
        }
    }

    private func selectable(_ value: String) -> some View {
        SelectableText(text: RichBody.attributed(value, size: size, name: name), size: size, color: color, onTap: onTap)
    }
}

/// A read-only, selectable UITextView showing a `RichBody.attributed` string
/// in Geist. SwiftUI's `Text` only offers "copy all" on iOS; this gives real
/// range selection. `!` reference links go through the environment's
/// `openURL` (see `.opensReferences()`).
private struct SelectableText: UIViewRepresentable {
    let text: AttributedString
    let size: CGFloat
    let color: Color
    let onTap: (() -> Void)?

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.delegate = context.coordinator
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.openURL = context.environment.openURL
        view.linkTextAttributes = [.foregroundColor: UIColor(Palette.ink)]
        let string = Self.uiKit(text, font: font(compatibleWith: view.traitCollection), color: UIColor(color))
        if view.attributedText != string { view.attributedText = string }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? UIView.layoutFittingExpandedSize.width
        guard width.isFinite, width > 0 else { return nil }
        let fit = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(fit.height))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func font(compatibleWith traits: UITraitCollection) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: EditorStyle.font(size: size), compatibleWith: traits)
    }

    /// SwiftUI-scoped runs (markdown intents, pill font/colors) as UIKit attributes.
    private static func uiKit(_ text: AttributedString, font base: UIFont, color: UIColor) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let size = base.pointSize
        for run in text.runs {
            let intent = run.inlinePresentationIntent ?? []
            let isPill = run.swiftUI.font != nil
            let weight: UIFont.Weight = intent.contains(.stronglyEmphasized) ? .semibold : isPill ? .medium : .regular
            var attributes: [NSAttributedString.Key: Any] = [
                .font: EditorStyle.font(size: intent.contains(.code) ? size * 0.92 : size, weight: weight,
                                        italic: intent.contains(.emphasized), mono: intent.contains(.code)),
                .foregroundColor: run.swiftUI.foregroundColor.map { UIColor($0) } ?? color,
            ]
            if let background = run.swiftUI.backgroundColor { attributes[.backgroundColor] = UIColor(background) }
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link { attributes[.link] = link }
            out.append(NSAttributedString(string: String(text[run.range].characters), attributes: attributes))
        }
        return out
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var onTap: (() -> Void)?
        var openURL: OpenURLAction?

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            guard case .link(let url) = textItem.content, let openURL else { return defaultAction }
            return UIAction { _ in openURL(url) }
        }

        @objc func tapped(_ recognizer: UITapGestureRecognizer) {
            onTap?()
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard onTap != nil, let view = recognizer.view as? UITextView else { return false }
            // A tap that ends a selection only clears it.
            if view.selectedRange.length > 0 { return false }
            // Links handle their own taps.
            let point = recognizer.location(in: view)
            if let position = view.closestPosition(to: point) {
                let index = view.offset(from: view.beginningOfDocument, to: position)
                let probe = [index, index - 1].filter { $0 >= 0 && $0 < view.attributedText.length }
                if probe.contains(where: { view.attributedText.attribute(.link, at: $0, effectiveRange: nil) != nil }) { return false }
            }
            return true
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// A pipe table in a body; same look as Wissen tables, sideways scroll
/// when it's wider than the panel.
private struct RichTable: View {
    let rows: [[String]]
    let size: CGFloat
    let name: (String) -> String?

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            let isHeader = r == 0
                            Text(RichBody.attributed(cell, size: size, name: name))
                                .font(.geist(size, isHeader ? .semibold : .regular))
                                .foregroundStyle(isHeader ? Palette.ink : Palette.inkSoft)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .frame(minWidth: 72, maxWidth: 240, maxHeight: .infinity, alignment: .topLeading)
                                .background(isHeader ? Palette.band : Palette.raised)
                                .overlay(Rectangle().strokeBorder(Palette.hairline, lineWidth: 0.5))
                        }
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.hairline))
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: - Opening references

private struct OpensReferences: ViewModifier {
    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            guard let ref = RichBody.reference(from: url) else { return .systemAction }
            Task { await open(ref.type, ref.id) }
            return .handled
        })
    }

    private func open(_ type: API.RefType, _ id: String) async {
        do {
            switch type {
            case .task:
                if workspace.tasks.task(id: id) == nil { try await workspace.tasks.refreshDetail(id: id) }
                // Task panels also live in Woche and Projekte — stay there.
                if [.tasks, .week, .projects].contains(shell.section) {
                    animate(Motion.panel) { shell.selectedTaskID = id }
                } else {
                    shell.showTask(id)
                }
            case .ticket:
                if workspace.tickets.ticket(id: id) == nil {
                    try await workspace.tickets.refreshDetail(id: id, insertIfNew: true)
                }
                shell.showTicket(id)
            case .project:
                shell.showProject(id)
            }
        } catch {
            overlays.error(error)
        }
    }
}

extension View {
    /// Taps on `!` references in rich bodies open the ticket/task/project.
    func opensReferences() -> some View { modifier(OpensReferences()) }
}
