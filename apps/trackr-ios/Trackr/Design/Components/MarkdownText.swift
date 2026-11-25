import SwiftUI

/// Server markdown (descriptions, messages): paragraphs with inline styles,
/// and ``` fenced code blocks in a grey mono box. trackr mentions are written
/// `~[KEY-1](ticket:uuid)`; the `~` marker is dropped so they render as links.
struct MarkdownText: View {
    let source: String

    init(_ source: String) {
        self.source = source
    }

    var body: some View {
        let blocks = Self.blocks(source)
        if blocks.count == 1, case .text(let text) = blocks[0] {
            Self.inline(text)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .text(let text):
                        Self.inline(text)
                    case .code(let code):
                        Text(code)
                            .font(.mono(.footnote))
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.systemGray6), in: .rect(cornerRadius: 10))
                    }
                }
            }
        }
    }

    private enum Block { case text(String), code(String) }

    /// Splits on ``` fences (an optional language after the opening fence).
    private static func blocks(_ source: String) -> [Block] {
        let parts = source.components(separatedBy: "```")
        guard parts.count > 2 else { return [.text(source)] }
        var blocks: [Block] = []
        for (index, part) in parts.enumerated() {
            if index % 2 == 0 {
                let text = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { blocks.append(.text(text)) }
            } else {
                var lines = part.components(separatedBy: "\n")
                if let first = lines.first, !first.contains(" "), first.count < 20 { lines.removeFirst() } // language tag
                let code = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
                if !code.isEmpty { blocks.append(.code(code)) }
            }
        }
        return blocks
    }

    private static func inline(_ text: String) -> Text {
        let cleaned = text.replacingOccurrences(of: "~[", with: "[")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Text((try? AttributedString(markdown: cleaned, options: options)) ?? AttributedString(text))
    }
}
