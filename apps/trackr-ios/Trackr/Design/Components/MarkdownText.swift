import SwiftUI

/// Server markdown (descriptions, comments) as inline-styled text.
/// trackr mentions are written `~[KEY-1](ticket:uuid)`; the `~` marker is
/// dropped so they render as plain links.
struct MarkdownText: View {
    let source: String

    init(_ source: String) {
        self.source = source
    }

    var body: some View {
        Text(attributed)
    }

    private var attributed: AttributedString {
        let cleaned = source.replacingOccurrences(of: "~[", with: "[")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: cleaned, options: options)) ?? AttributedString(source)
    }
}
