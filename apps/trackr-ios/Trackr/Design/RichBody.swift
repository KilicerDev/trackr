//
//  Message/comment/description bodies: inline markdown plus the web's
//  @-mention (`@[Name](id)`) and `!` reference (`~[WEB-12](task:id)`)
//  tokens, drawn as quiet neutral pills. Names are re-resolved from the
//  directory so renames show; references are links that open the ticket,
//  task or project in place (`.opensReferences()`).
//

import SwiftUI
import TrackrKit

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
