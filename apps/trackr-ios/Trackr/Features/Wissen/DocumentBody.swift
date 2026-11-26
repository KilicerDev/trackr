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

    /// Headings breathe, list items stay together, paragraphs sit in between.
    static func gap(before block: DocumentBlock, after previous: DocumentBlock) -> CGFloat {
        if case .heading(let level) = block.kind { return level == 1 ? 30 : 24 }
        if case .heading = previous.kind { return 10 }
        if block.marker != .none, previous.marker != .none { return block.marker == .continuation ? 4 : 7 }
        if block.quoteDepth > 0, previous.quoteDepth > 0 { return 8 }
        return 14
    }
}

// MARK: - One block

private struct BlockView: View {
    let block: DocumentBlock
    let canToggle: Bool
    let toggle: (DocumentBlock) -> Void

    @Environment(Workspace.self) private var workspace

    private static let indent: CGFloat = 24
    private static let markerWidth: CGFloat = 26

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if block.depth > 0 {
                Color.clear.frame(width: CGFloat(block.depth) * Self.indent, height: 1)
            }
            if block.marker != .none {
                marker.frame(width: Self.markerWidth, height: lineHeight, alignment: .leading)
            }
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, CGFloat(block.quoteDepth) * 18)
        .overlay(alignment: .leading) {
            if block.quoteDepth > 0 {
                HStack(spacing: 15) {
                    ForEach(0 ..< block.quoteDepth, id: \.self) { _ in
                        Capsule().fill(Palette.limeDeep).frame(width: 3)
                    }
                }
            }
        }
    }

    private var lineHeight: CGFloat {
        if case .heading(let level) = block.kind { return DocumentType.size(heading: level) * 1.35 }
        return DocumentType.bodySize * 1.4 + 2
    }

    private var isChecked: Bool { block.marker == .task(checked: true) }

    // MARK: Marker

    @ViewBuilder
    private var marker: some View {
        switch block.marker {
        case .bullet:
            Circle()
                .fill(block.depth == 0 ? Palette.inkSoft : Palette.secondary)
                .frame(width: block.depth == 0 ? 5.5 : 5, height: block.depth == 0 ? 5.5 : 5)
                .padding(.leading, 6)
        case .number(let n):
            Text("\(n).")
                .font(.geist(DocumentType.bodySize, .medium))
                .monospacedDigit()
                .foregroundStyle(Palette.secondary)
        case .task(let checked):
            Button {
                toggle(block)
            } label: {
                CheckCircle(isOn: checked, size: 19)
                    .frame(width: Self.markerWidth, height: lineHeight, alignment: .leading)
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
                Color.clear.frame(height: 6)
            } else {
                Text(DocumentType.attributed(block.runs, size: DocumentType.bodySize, weight: .regular, host: workspace.host))
                    .foregroundStyle(isChecked ? Palette.secondary : Palette.inkSoft)
                    .strikethrough(isChecked, color: Palette.tertiary)
                    .lineSpacing(DocumentType.lineSpacing)
                    .tint(Palette.ink)
                    .textSelection(.enabled)
                    .animation(Motion.respecting(Motion.snappy), value: isChecked)
            }
        case .heading(let level):
            Text(DocumentType.attributed(block.runs, size: DocumentType.size(heading: level), weight: .semibold, host: workspace.host))
                .foregroundStyle(Palette.ink)
                .tracking(level == 1 ? -0.5 : -0.2)
                .lineSpacing(2)
                .tint(Palette.ink)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
        case .code(let language):
            CodeBlock(code: block.plainText, language: language)
        case .divider:
            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.vertical, 6)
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
    static let bodySize: CGFloat = 16.5
    static let lineSpacing: CGFloat = 5

    static func size(heading level: Int) -> CGFloat {
        switch level {
        case 1: 27
        case 2: 21.5
        default: 18
        }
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
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .scrollIndicators(.hidden)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.cardBorder))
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
