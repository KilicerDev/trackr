//
//  The composer's text field: a UITextView where a picked person or
//  reference is one atomic pill (a text attachment) — drawn like the
//  read-side pills, skipped by the caret as one glyph and removed whole by
//  a single backspace. `serialized()` writes the web's tokens
//  (`@[Name](id)`, `~[WEB-12](task:id)`); pasting such tokens turns them
//  back into pills, and copying pills keeps them.
//

import SwiftUI
import TrackrKit
import UIKit
import UniformTypeIdentifiers

// MARK: - Model

/// State shared between the SwiftUI composer and the text view.
@Observable @MainActor
final class MentionFieldModel {
    /// No text and no pills (whitespace doesn't count).
    private(set) var isEmpty = true
    private(set) var isFocused = false
    /// An `@` / `!` being typed at the caret.
    private(set) var query: MentionDraft.Query?

    @ObservationIgnored weak var textView: UITextView?

    static let fontSize: CGFloat = 15

    var font: UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: EditorStyle.font(size: Self.fontSize))
    }

    var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: UIColor(Palette.ink)]
    }

    /// The field as a body for the server: pills become their tokens.
    func serialized() -> String {
        guard let textView else { return "" }
        return Self.serialize(textView.attributedText, range: NSRange(location: 0, length: textView.attributedText.length))
    }

    /// Replaces the query being typed with a pill and a space.
    func insertPill(display: String, token: String) {
        guard let textView, let query else { return }
        let storage = textView.textStorage
        guard query.range.location + query.range.length <= storage.length else { return }
        let run = NSMutableAttributedString(attributedString: pill(display: display, token: token))
        run.append(NSAttributedString(string: " ", attributes: baseAttributes))
        storage.replaceCharacters(in: query.range, with: run)
        textView.selectedRange = NSRange(location: query.range.location + run.length, length: 0)
        textView.typingAttributes = baseAttributes
        refresh()
    }

    func clear() {
        textView?.attributedText = NSAttributedString(string: "", attributes: baseAttributes)
        textView?.typingAttributes = baseAttributes
        refresh()
    }

    func pill(display: String, token: String) -> NSAttributedString {
        let (image, bounds) = PillAttachment.render(display, font: font)
        let attachment = PillAttachment(display: display, token: token, image: image, bounds: bounds)
        let pill = NSMutableAttributedString(attachment: attachment)
        pill.addAttributes(baseAttributes, range: NSRange(location: 0, length: pill.length))
        return pill
    }

    /// Body text (with tokens) as field content: tokens become pills.
    func attributed(fromBody body: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for segment in RichTokens.segments(body) {
            switch segment {
            case .text(let value):
                out.append(NSAttributedString(string: value, attributes: baseAttributes))
            case .mention(let id, let name):
                out.append(pill(display: "@" + name, token: RichTokens.mentionToken(name: name, id: id)))
            case .ref(let type, let id, let display):
                out.append(pill(display: display, token: RichTokens.refToken(display: display, type: type, id: id)))
            }
        }
        return out
    }

    func refresh() {
        guard let textView else { return }
        let text = textView.text ?? ""
        isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        isFocused = textView.isFirstResponder
        let selection = textView.selectedRange
        query = isFocused && selection.length == 0
            ? MentionDraft.query(in: text, caret: selection.location)
            : nil
    }

    static func serialize(_ text: NSAttributedString, range: NSRange) -> String {
        var out = ""
        text.enumerateAttribute(.attachment, in: range) { value, run, _ in
            if let pill = value as? PillAttachment {
                out += pill.token
            } else {
                out += (text.string as NSString).substring(with: run).replacingOccurrences(of: "\u{FFFC}", with: "")
            }
        }
        return out
    }

    /// Plain form for other apps: pills as `@Name` / `WEB-12`.
    static func plain(_ text: NSAttributedString, range: NSRange) -> String {
        var out = ""
        text.enumerateAttribute(.attachment, in: range) { value, run, _ in
            if let pill = value as? PillAttachment {
                out += pill.display
            } else {
                out += (text.string as NSString).substring(with: run).replacingOccurrences(of: "\u{FFFC}", with: "")
            }
        }
        return out
    }
}

// MARK: - Pill

/// One picked person/reference — a single glyph in the text.
nonisolated final class PillAttachment: NSTextAttachment {
    let display: String
    let token: String

    init(display: String, token: String, image: UIImage, bounds: CGRect) {
        self.display = display
        self.token = token
        super.init(data: nil, ofType: nil)
        self.image = image
        self.bounds = bounds
    }

    required init?(coder: NSCoder) { nil }

    /// Neutral rounded pill (white / ink, medium), its text sitting
    /// on the line's baseline.
    @MainActor static func render(_ text: String, font: UIFont) -> (UIImage, CGRect) {
        let pillFont = EditorStyle.font(size: font.pointSize, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: pillFont, .foregroundColor: UIColor(Palette.ink)]
        let size = (text as NSString).size(withAttributes: attributes)
        let padX: CGFloat = 5, padY: CGFloat = 1.5
        let width = ceil(size.width + padX * 2)
        let height = ceil(pillFont.lineHeight + padY * 2)
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height)).image { _ in
            // The field itself is Palette.fill (or the note amber), so the
            // pill is raised white with a hairline to stand out on both.
            let rect = CGRect(x: 0, y: 0, width: width, height: height)
            UIColor(Palette.raised).setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: 6).fill()
            UIColor(Palette.cardBorder).setStroke()
            let border = UIBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 5.5)
            border.lineWidth = 1
            border.stroke()
            (text as NSString).draw(at: CGPoint(x: padX, y: padY), withAttributes: attributes)
        }
        // Text baseline inside the image = height - padY - ascender from the bottom.
        let y = -(height - padY - pillFont.ascender)
        return (image, CGRect(x: 0, y: y, width: width, height: height))
    }
}

// MARK: - Text view

/// Copy keeps pills (as tokens, for this field) and gives other apps
/// `@Name`; paste turns tokens back into pills.
final class PillTextView: UITextView {
    static let tokenType = "dev.trackr.rich-body"
    weak var model: MentionFieldModel?

    override func copy(_ sender: Any?) {
        let range = selectedRange
        guard range.length > 0 else { return }
        UIPasteboard.general.items = [[
            UTType.utf8PlainText.identifier: MentionFieldModel.plain(attributedText, range: range),
            Self.tokenType: MentionFieldModel.serialize(attributedText, range: range),
        ]]
    }

    override func cut(_ sender: Any?) {
        guard selectedRange.length > 0 else { return }
        copy(sender)
        replace(selectedTextRange!, withText: "")
    }

    override func paste(_ sender: Any?) {
        if let data = UIPasteboard.general.data(forPasteboardType: Self.tokenType),
           let body = String(data: data, encoding: .utf8) {
            insertBody(body)
        } else if let string = UIPasteboard.general.string, RichTokens.containsTokens(string) {
            insertBody(string)
        } else {
            super.paste(sender)
        }
    }

    func insertBody(_ body: String) {
        guard let model else { return }
        let run = model.attributed(fromBody: body)
        let range = selectedRange
        textStorage.replaceCharacters(in: range, with: run)
        selectedRange = NSRange(location: range.location + run.length, length: 0)
        typingAttributes = model.baseAttributes
        model.refresh()
    }
}

// MARK: - SwiftUI

struct MentionField: UIViewRepresentable {
    let model: MentionFieldModel
    var maxLines: CGFloat = 5

    func makeUIView(context: Context) -> PillTextView {
        let view = PillTextView()
        view.model = model
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.font = model.font
        view.textColor = UIColor(Palette.ink)
        view.tintColor = UIColor(Palette.ink)
        view.adjustsFontForContentSizeCategory = true
        view.typingAttributes = model.baseAttributes
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        model.textView = view
        return view
    }

    func updateUIView(_ view: PillTextView, context: Context) {
        view.model = model
        model.textView = view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PillTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 240
        let fit = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let cap = ceil(model.font.lineHeight * maxLines)
        let scrolls = fit.height > cap
        if uiView.isScrollEnabled != scrolls {
            DispatchQueue.main.async { uiView.isScrollEnabled = scrolls }
        }
        return CGSize(width: width, height: min(max(fit.height, model.font.lineHeight), cap))
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    final class Coordinator: NSObject, UITextViewDelegate {
        let model: MentionFieldModel

        init(model: MentionFieldModel) { self.model = model }

        func textViewDidChange(_ textView: UITextView) { model.refresh() }

        func textViewDidChangeSelection(_ textView: UITextView) {
            // A pill's attributes must never leak into what's typed next.
            textView.typingAttributes = model.baseAttributes
            model.refresh()
        }

        func textViewDidBeginEditing(_ textView: UITextView) { model.refresh() }
        func textViewDidEndEditing(_ textView: UITextView) { model.refresh() }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            // Dictation/keyboard paste of raw tokens: show them as pills.
            guard text.count > 1, RichTokens.containsTokens(text), let view = textView as? PillTextView else { return true }
            view.selectedRange = range
            view.insertBody(text)
            return false
        }
    }
}
