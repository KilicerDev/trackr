//
//  How the editor's text looks: the same measures as the reader
//  (DocumentType / DocumentBody.gap, from the web's wiki-editor.css), set
//  as fonts and paragraph styles on top of the semantic attributes
//  (EditorText). Markers, quote rules and code backgrounds are drawn by
//  BlockFragment from the per-paragraph Decoration computed here.
//

import SwiftUI
import TrackrKit
import UIKit

enum EditorStyle {
    static let listIndent: CGFloat = 24
    static let bulletWidth: CGFloat = 25.6
    static let taskWidth: CGFloat = 30
    static let quoteIndent: CGFloat = 17
    static let codeInset: CGFloat = 16

    // MARK: Fonts

    static func font(size: CGFloat, weight: UIFont.Weight = .regular, italic: Bool = false, mono: Bool = false) -> UIFont {
        if italic, !mono {
            // Geist has no italic; the system's slants (as in the reader).
            return UIFont.systemFont(ofSize: size, weight: weight).withTraits(.traitItalic)
        }
        let face = switch weight {
        case .bold, .heavy, .black: "Bold"
        case .semibold: "SemiBold"
        case .medium: "Medium"
        default: "Regular"
        }
        let name = (mono ? "GeistMono-" : "Geist-") + face
        return UIFont(name: name, size: size)
            ?? (mono ? .monospacedSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight))
    }

    static func size(_ textblock: Textblock) -> CGFloat {
        switch textblock {
        case .heading(let level): DocumentType.size(heading: level)
        case .code: 13.5
        default: DocumentType.bodySize
        }
    }

    static func lineRatio(_ textblock: Textblock) -> CGFloat {
        switch textblock {
        case .heading(1): 1.25
        case .heading: 1.3
        case .code: 1.55
        default: 1.5
        }
    }

    // MARK: Paragraph geometry

    /// Where a paragraph's text starts: list levels, the marker column, quotes.
    static func textIndent(_ block: BlockAttribute) -> CGFloat {
        var x = CGFloat(block.quoteDepth) * quoteIndent
        let depth = block.listDepth
        if depth > 0 {
            x += CGFloat(depth - 1) * listIndent
            x += block.list?.kind == .taskList ? taskWidth : bulletWidth
        }
        if case .code = block.textblock { x += codeInset }
        return x
    }

    static func paragraphStyle(_ block: BlockAttribute, previous: BlockAttribute?) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        let indent = textIndent(block)
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        if case .code = block.textblock { style.tailIndent = -codeInset }
        let size = size(block.textblock)
        style.lineSpacing = DocumentType.lineSpacing(size, lineRatio(block.textblock))
        style.paragraphSpacingBefore = previous.map { gap(before: block, after: $0) } ?? 0
        if case .code = block.textblock {
            // Room for the code box's padding.
            style.paragraphSpacingBefore += 14
            style.paragraphSpacing = 14
        }
        return style
    }

    /// DocumentBody.gap, for editor paragraphs. lineSpacing already adds a
    /// little after every line, so the gap is trimmed by it.
    static func gap(before block: BlockAttribute, after previous: BlockAttribute) -> CGFloat {
        if block.quoteDepth > 0, previous.quoteDepth == block.quoteDepth { return 2 }
        let margins = { (b: BlockAttribute) -> (CGFloat, CGFloat) in
            if b.quoteDepth > 0 { return (4, 4) }
            switch b.textblock {
            case .heading(let level):
                let s = DocumentType.size(heading: level)
                return level == 1 ? (s * 1.6, 2) : level == 2 ? (s * 1.3, 1) : (s, 0)
            case .code: return (6, 6)
            case .atom: return (6, 6)
            default: return (0, 0)
            }
        }
        let trailing = DocumentType.lineSpacing(size(previous.textblock), lineRatio(previous.textblock))
        return max(0, 6 + max(margins(previous).1, margins(block).0) - trailing)
    }

    // MARK: Runs

    static func attributes(for block: BlockAttribute, marks: MarksAttribute?, checked: Bool) -> [NSAttributedString.Key: Any] {
        let size = size(block.textblock)
        let isCode: Bool = if case .code = block.textblock { true } else { false }
        let bold = marks?.has("bold") == true
        let weight: UIFont.Weight = switch block.textblock {
        case .heading(1): .bold
        case .heading: .semibold
        default: bold ? .semibold : .regular
        }
        let inlineCode = marks?.has("code") == true
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font(size: inlineCode ? size * 0.88 : size, weight: weight,
                        italic: marks?.has("italic") == true, mono: isCode || inlineCode),
            .foregroundColor: checked ? UIColor(Palette.secondary) : UIColor(Palette.ink).withAlphaComponent(isHeading(block) ? 1 : 0.9),
        ]
        if inlineCode { attrs[.backgroundColor] = UIColor(Palette.fill) }
        if marks?.has("underline") == true || marks?.link != nil {
            attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            if marks?.link != nil { attrs[.underlineColor] = UIColor(Palette.tertiary) }
        }
        if marks?.has("strike") == true || checked {
            attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attrs[.strikethroughColor] = UIColor(Palette.tertiary)
        }
        return attrs
    }

    private static func isHeading(_ block: BlockAttribute) -> Bool {
        if case .heading = block.textblock { true } else { false }
    }

    static let displayKeys: [NSAttributedString.Key] = [
        .font, .foregroundColor, .backgroundColor, .underlineStyle, .underlineColor,
        .strikethroughStyle, .strikethroughColor, .paragraphStyle, .attachment,
    ]
}

// MARK: - Decorations

/// What BlockFragment draws for one paragraph.
nonisolated struct Decoration: Equatable, Sendable {
    enum Marker: Equatable, Sendable {
        case none
        case bullet(nested: Bool)
        case number(Int)
        case task(checked: Bool)
    }

    var marker: Marker = .none
    /// x where the paragraph's text starts.
    var textIndent: CGFloat = 0
    var markerWidth: CGFloat = 0
    var quoteDepth = 0
    var isCode = false
    var fontSize: CGFloat = 16
}

extension EditorStyle {
    static func decorations(for paragraphs: [EditorText.Paragraph]) -> [Decoration] {
        let ordinals = EditorCommands.ordinals(paragraphs)
        var out: [Decoration] = []
        for (i, p) in paragraphs.enumerated() {
            let block = p.block
            var d = Decoration()
            d.textIndent = textIndent(block)
            d.quoteDepth = block.quoteDepth
            d.fontSize = size(block.textblock)
            if case .code = block.textblock { d.isCode = true }
            let previousItem = i > 0 ? paragraphs[i - 1].block.item?.id : nil
            if let item = block.item, item.id != previousItem || i == 0 {
                d.markerWidth = item.kind == .taskItem ? taskWidth : bulletWidth
                switch block.list?.kind {
                case .taskList: d.marker = .task(checked: item.isChecked)
                case .orderedList: d.marker = .number(ordinals[i] ?? 1)
                default: d.marker = .bullet(nested: block.listDepth > 1)
                }
            }
            out.append(d)
        }
        return out
    }
}

// MARK: - Font helpers

extension UIFont {
    func withTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(traits)) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
