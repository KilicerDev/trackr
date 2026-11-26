//
//  A document drawn natively from its blocks (TrackrKit's DocumentBlocks):
//  reading type set a little larger and airier than the rest of the app,
//  lists with real indentation, checkboxes you can tick, quotes, code,
//  tables, images and file chips. Everything from Theme.swift.
//

import SwiftUI
import TrackrKit

struct DocumentBody: View {
    let blocks: [DocumentBlock]
    var canToggle = false
    var toggle: (DocumentBlock) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                BlockView(block: block, canToggle: canToggle, toggle: toggle)
                    .padding(.top, index == 0 ? 0 : Self.gap(before: block, after: blocks[index - 1]))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The web editor's rhythm (wiki-editor.css): every block carries 3px
    /// above and below, so neighbours sit 6px apart; headings, quotes, code
    /// and rules add margins, and adjacent margins collapse like in CSS.
    static func gap(before block: DocumentBlock, after previous: DocumentBlock) -> CGFloat {
        if block.quoteDepth > 0, previous.quoteDepth == block.quoteDepth { return 4 }
        return 6 + max(margins(previous).bottom, margins(block).top)
    }

    private static func margins(_ block: DocumentBlock) -> (top: CGFloat, bottom: CGFloat) {
        if block.quoteDepth > 0 { return (4, 4) }
        switch block.kind {
        case .heading(let level):
            let size = DocumentType.size(heading: level)
            return switch level {
            case 1: (size * 1.6, 2)
            case 2: (size * 1.3, 1)
            default: (size * 1.0, 0)
            }
        case .code: return (6, 6)
        case .divider: return (8, 8)
        case .table, .image: return (6, 6)
        default: return (0, 0)
        }
    }
}

// MARK: - One block

private struct BlockView: View {
    let block: DocumentBlock
    let canToggle: Bool
    let toggle: (DocumentBlock) -> Void

    @Environment(Workspace.self) private var workspace

    /// Per list level, like the web's `li > ul { padding-left: 1.5em }`.
    private static let indent: CGFloat = 24

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if block.depth > 0 {
                Color.clear.frame(width: CGFloat(block.depth) * Self.indent, height: 1)
            }
            if block.marker != .none {
                marker.frame(width: markerWidth, height: lineHeight, alignment: markerAlignment)
            }
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, CGFloat(block.quoteDepth) * 17)
        .overlay(alignment: .leading) {
            if block.quoteDepth > 0 {
                HStack(spacing: 14) {
                    ForEach(0 ..< block.quoteDepth, id: \.self) { _ in
                        Rectangle().fill(Palette.ink).frame(width: 3)
                    }
                }
            }
        }
    }

    /// Text starts 1.6em in for bullets and numbers; a checkbox plus its gap for tasks.
    private var markerWidth: CGFloat {
        if case .task = block.marker { return 30 }
        return 25.6
    }

    private var markerAlignment: Alignment {
        if case .number = block.marker { return .trailing }
        return .leading
    }

    private var lineHeight: CGFloat {
        if case .heading(let level) = block.kind { return DocumentType.lineHeight(DocumentType.size(heading: level), level == 1 ? 1.25 : 1.3) }
        return DocumentType.lineHeight(DocumentType.bodySize, 1.5)
    }

    private var isChecked: Bool { block.marker == .task(checked: true) }

    // MARK: Marker

    @ViewBuilder
    private var marker: some View {
        switch block.marker {
        case .bullet:
            Group {
                if block.depth == 0 {
                    Circle().fill(Palette.inkSoft)
                } else {
                    Circle().strokeBorder(Palette.inkSoft, lineWidth: 1.2)
                }
            }
            .frame(width: 5.5, height: 5.5)
            .padding(.leading, 8)
        case .number(let n):
            Text("\(n).")
                .font(.geist(DocumentType.bodySize))
                .monospacedDigit()
                .foregroundStyle(Palette.secondary)
                .padding(.trailing, 7)
        case .task(let checked):
            Button {
                toggle(block)
            } label: {
                CheckCircle(isOn: checked, size: 18)
                    .frame(width: markerWidth, height: lineHeight, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.press)
            .disabled(!canToggle)
            .sensoryFeedback(.success, trigger: checked) { _, now in now }
            .accessibilityLabel(checked ? "Erledigt" : "Offen")
            .accessibilityHint(canToggle ? "Doppeltippen zum Umschalten" : "")
        case .none, .continuation:
            EmptyView()
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch block.kind {
        case .paragraph:
            if block.runs.isEmpty || block.plainText.isEmpty {
                // An empty paragraph is a deliberate blank line on the web.
                Color.clear.frame(height: lineHeight)
            } else {
                Text(DocumentType.attributed(block.runs, size: DocumentType.bodySize, weight: .regular, host: workspace.host))
                    .foregroundStyle(isChecked ? Palette.secondary : Palette.ink.opacity(0.9))
                    .strikethrough(isChecked, color: Palette.tertiary)
                    .lineSpacing(DocumentType.lineSpacing(DocumentType.bodySize, 1.5))
                    .tint(Palette.ink)
                    .textSelection(.enabled)
                    .animation(Motion.respecting(Motion.snappy), value: isChecked)
            }
        case .heading(let level):
            let size = DocumentType.size(heading: level)
            Text(DocumentType.attributed(block.runs, size: size, weight: level == 1 ? .bold : .semibold, host: workspace.host))
                .foregroundStyle(Palette.ink)
                .tracking(level == 1 ? -0.6 : -0.3)
                .lineSpacing(DocumentType.lineSpacing(size, level == 1 ? 1.25 : 1.3))
                .tint(Palette.ink)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
        case .code(let language):
            CodeBlock(code: block.plainText, language: language)
        case .divider:
            Rectangle().fill(Palette.cardBorder).frame(height: 1).frame(height: lineHeight / 2)
        case .image(let src, let alt):
            DocumentImage(src: src, alt: alt)
        case .file(let id, let filename, let size):
            DocumentFileChip(id: id, filename: filename, size: size)
        case .table(let rows, let headerRow):
            DocumentTable(rows: rows, headerRow: headerRow)
        }
    }
}

// MARK: - Type

enum DocumentType {
    /// The web editor's sizes: 16 body, 30 / 24 / 20 headings.
    static let bodySize: CGFloat = 16

    static func size(heading level: Int) -> CGFloat {
        switch level {
        case 1: 30
        case 2: 24
        default: 20
        }
    }

    /// Line box height for `size` at a CSS line-height `ratio`.
    static func lineHeight(_ size: CGFloat, _ ratio: CGFloat) -> CGFloat {
        (size * ratio).rounded()
    }

    /// SwiftUI's lineSpacing is added to the font's own line height; this is
    /// what it takes to land on the web's line box.
    static func lineSpacing(_ size: CGFloat, _ ratio: CGFloat) -> CGFloat {
        let natural = (UIFont(name: "Geist", size: size) ?? .systemFont(ofSize: size)).lineHeight
        return max(0, lineHeight(size, ratio) - natural)
    }

    /// Runs → styled text. Links resolve against the server (the web stores
    /// some as relative paths) and read as underlined ink.
    static func attributed(_ runs: [InlineRun], size: CGFloat, weight: Font.Weight, host: URL) -> AttributedString {
        var out = AttributedString()
        for run in runs {
            var piece = AttributedString(run.text)
            let bold = run.styles.contains(.bold)
            let w: Font.Weight = bold ? (weight == .regular ? .semibold : .bold) : weight
            // Geist ships upright only; italics borrow the system's italic,
            // the closest grotesque that actually slants.
            let font: Font = if run.styles.contains(.code) {
                .geistMono(size * 0.88, w)
            } else if run.styles.contains(.italic) {
                .system(size: size, weight: w).italic()
            } else {
                .geist(size, w)
            }
            piece.font = font
            if run.styles.contains(.code) {
                piece.backgroundColor = Palette.fill
                piece.foregroundColor = Palette.ink
            }
            if run.styles.contains(.underline) { piece.underlineStyle = .single }
            if run.styles.contains(.strike) { piece.strikethroughStyle = .single }
            if let link = run.link, let url = resolve(link, host: host) {
                piece.link = url
                piece.foregroundColor = Palette.ink
                piece.underlineStyle = .init(pattern: .solid, color: Palette.tertiary)
            }
            out += piece
        }
        return out
    }

    static func resolve(_ link: String, host: URL) -> URL? {
        if link.hasPrefix("/") { return URL(string: link, relativeTo: host)?.absoluteURL }
        return URL(string: link)
    }
}

// MARK: - Code

private struct CodeBlock: View {
    let code: String
    let language: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let language, !language.isEmpty {
                Text(language.uppercased())
                    .font(.geist(10.5, .semibold))
                    .tracking(0.6)
                    .foregroundStyle(Palette.tertiary)
            }
            ScrollView(.horizontal) {
                Text(code)
                    .font(.geistMono(13.5))
                    .foregroundStyle(Palette.ink)
                    .lineSpacing(DocumentType.lineSpacing(13.5, 1.55))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.cardBorder))
    }
}

// MARK: - Images & files

/// `/api/attachments/<id>` → the attachment id (nil for outside URLs).
private func attachmentID(from src: String) -> String? {
    guard let range = src.range(of: "/api/attachments/") else { return nil }
    let rest = src[range.upperBound...]
    let id = rest.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
    return id.isEmpty ? nil : String(id)
}

private struct DocumentImage: View {
    let src: String
    let alt: String?

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @State private var image: UIImage?
    @State private var failed = false

    private var attachment: API.Attachment? {
        attachmentID(from: src).map {
            API.Attachment(id: $0, entityType: "document", entityId: "", filename: alt ?? "Bild",
                           mimeType: "image/png", sizeBytes: 0)
        }
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 520)
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline.opacity(0.7)))
                    .onTapGesture {
                        if let attachment { animate(Motion.panel) { shell.lightbox = attachment } }
                    }
                    .accessibilityLabel(alt ?? "Bild")
                    .transition(.opacity)
            } else if failed {
                HStack(spacing: 8) {
                    Image(systemName: "photo").font(.system(size: 13, weight: .medium))
                    Text(alt ?? "Bild nicht verfügbar").font(.geist(13.5))
                }
                .foregroundStyle(Palette.tertiary)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Palette.card, in: .rect(cornerRadius: 12))
            } else {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Palette.card)
                    .frame(height: 180)
                    .overlay(BusyDots(color: Palette.tertiary))
            }
        }
        .animation(Motion.respecting(Motion.fade), value: image != nil)
        .task(id: src) { await load() }
    }

    private func load() async {
        do {
            let data: Data
            if let attachment {
                data = try await AttachmentCache.shared.data(for: attachment, thumbnail: false, client: workspace.client)
            } else if let url = URL(string: src), url.scheme?.hasPrefix("http") == true {
                data = try await URLSession.shared.data(from: url).0
            } else {
                failed = true
                return
            }
            if let decoded = UIImage(data: data) { image = decoded } else { failed = true }
        } catch {
            failed = true
        }
    }
}

private struct DocumentFileChip: View {
    let id: String
    let filename: String
    let size: Int

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @State private var opening = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                let ext = (filename as NSString).pathExtension.uppercased()
                Text(ext.isEmpty ? "DATEI" : String(ext.prefix(4)))
                    .font(.geist(10.5, .bold))
                    .foregroundStyle(Palette.inkSoft)
                    .frame(width: 40, height: 40)
                    .background(Palette.dangerSoft, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(filename).font(.geist(14.5, .medium)).foregroundStyle(Palette.ink)
                        .lineLimit(1).truncationMode(.middle)
                    if size > 0 {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                            .font(.geist(12.5)).foregroundStyle(Palette.secondary)
                    }
                }
                Spacer(minLength: 8)
                if opening { BusyDots() } else {
                    Image(systemName: "arrow.down.circle").font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.secondary)
                }
            }
            .padding(10)
            .padding(.trailing, 6)
            .frame(maxWidth: 420, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.cardBorder))
            .contentShape(.rect)
        }
        .buttonStyle(.pressSoft)
        .accessibilityLabel("Datei \(filename) öffnen")
    }

    private func open() {
        guard !opening else { return }
        opening = true
        let attachment = API.Attachment(id: id, entityType: "document", entityId: "", filename: filename,
                                        mimeType: "application/octet-stream", sizeBytes: size)
        Task {
            defer { opening = false }
            do { shell.quickLook = try await AttachmentCache.shared.fileURL(for: attachment, client: workspace.client) }
            catch { overlays.error(error) }
        }
    }
}

// MARK: - Tables

private struct DocumentTable: View {
    let rows: [[[InlineRun]]]
    let headerRow: Bool

    @Environment(Workspace.self) private var workspace

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            let isHeader = headerRow && r == 0
                            Text(DocumentType.attributed(cell, size: 14.5, weight: isHeader ? .semibold : .regular, host: workspace.host))
                                .foregroundStyle(isHeader ? Palette.ink : Palette.inkSoft)
                                .lineSpacing(3)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .frame(minWidth: 96, maxWidth: 280, maxHeight: .infinity, alignment: .topLeading)
                                .background(isHeader ? Palette.band : Palette.raised)
                                .overlay(Rectangle().strokeBorder(Palette.hairline, lineWidth: 0.5))
                        }
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.hairline))
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: - Loading

/// Soft text lines breathing while the document connects.
struct DocumentSkeleton: View {
    @State private var phase = false
    private let widths: [CGFloat] = [0.55, 0.95, 0.88, 0.92, 0.4, 0.0, 0.8, 0.9, 0.65]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(widths.enumerated()), id: \.offset) { i, w in
                GeometryReader { geo in
                    Capsule()
                        .fill(Palette.fill)
                        .frame(width: geo.size.width * w, height: i == 0 ? 18 : 11)
                }
                .frame(height: i == 0 ? 22 : w == 0 ? 4 : 12)
                .opacity(phase ? 0.45 : 1)
                .animation(Motion.respecting(.easeInOut(duration: 0.9).repeatForever().delay(Double(i) * 0.06)), value: phase)
            }
        }
        .onAppear { phase = true }
        .accessibilityLabel("Lädt")
    }
}
