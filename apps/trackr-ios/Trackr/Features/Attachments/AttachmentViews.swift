//
//  Files on tasks, tickets, comments and replies: image tiles with the
//  server's thumbnail, file cards for everything else. Tap opens (images in
//  the lightbox, the rest in Quick Look); long-press offers "Löschen".
//

import SwiftUI
import TrackrKit

// MARK: - Loading

/// Attachment bytes for this session: thumbnails and originals, keyed by
/// id, one download per file no matter how many tiles ask.
@MainActor
final class AttachmentCache {
    static let shared = AttachmentCache()

    private let memory: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()
    private var inFlight: [String: Task<Data, Error>] = [:]

    func data(for attachment: API.Attachment, thumbnail: Bool, client: APIClient) async throws -> Data {
        let key = "\(attachment.id)|\(thumbnail)"
        if let hit = memory.object(forKey: key as NSString) { return hit as Data }
        if let running = inFlight[key] { return try await running.value }
        let task = Task { try await client.attachmentData(id: attachment.id, thumbnail: thumbnail) }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        let data = try await task.value
        memory.setObject(data as NSData, forKey: key as NSString, cost: data.count)
        return data
    }

    /// The original written to a temporary file under its own name, for
    /// Quick Look and sharing.
    func fileURL(for attachment: API.Attachment, client: APIClient) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "attachments/\(attachment.id)", directoryHint: .isDirectory)
        let url = folder.appending(path: attachment.filename.replacingOccurrences(of: "/", with: "-"))
        if FileManager.default.fileExists(atPath: url.path()) { return url }
        let data = try await data(for: attachment, thumbnail: false, client: client)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return url
    }
}

extension API.Attachment {
    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file)
    }

    var icon: String {
        let name = filename.lowercased()
        if mimeType == "application/pdf" { return "doc.richtext" }
        if mimeType.hasPrefix("video/") { return "film" }
        if mimeType.hasPrefix("audio/") { return "waveform" }
        if mimeType.hasPrefix("image/") { return "photo" }
        if name.hasSuffix(".zip") || name.hasSuffix(".rar") || name.hasSuffix(".7z") { return "doc.zipper" }
        if name.hasSuffix(".xls") || name.hasSuffix(".xlsx") || name.hasSuffix(".csv") || name.hasSuffix(".numbers") { return "tablecells" }
        if mimeType.hasPrefix("text/") || name.hasSuffix(".md") || name.hasSuffix(".json") || name.hasSuffix(".xml") { return "doc.text" }
        return "doc"
    }
}

// MARK: - Grid

/// Images as square tiles, other files as cards, wrapping.
struct AttachmentGrid: View {
    let attachments: [API.Attachment]
    var tileSize: CGFloat = 76
    /// Pending uploads, drawn as busy tiles at the end.
    var uploading: [UploadFile] = []
    var canDelete: (API.Attachment) -> Bool = { _ in false }
    var delete: ((API.Attachment) -> Void)?

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(attachments) { attachment in
                AttachmentTile(attachment: attachment, size: tileSize,
                               canDelete: delete != nil && canDelete(attachment),
                               delete: { delete?(attachment) })
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            ForEach(uploading) { file in
                UploadingTile(file: file, size: tileSize)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: attachments.map(\.id))
        .animation(Motion.respecting(Motion.snappy), value: uploading.map(\.id))
    }
}

struct AttachmentTile: View {
    let attachment: API.Attachment
    var size: CGFloat = 76
    var canDelete = false
    var delete: () -> Void = {}

    @Environment(Workspace.self) private var workspace
    @Environment(ShellModel.self) private var shell
    @Environment(OverlayCenter.self) private var overlays
    @State private var menu = false
    @State private var isOpening = false
    @State private var pressing = false

    var body: some View {
        // Tap and long-press as separate gestures: a Button would still fire
        // its tap when a long press lifts, opening the file behind the menu.
        Group {
            if attachment.isImage {
                AttachmentImage(attachment: attachment, thumbnail: true)
                    .frame(width: size, height: size)
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.hairline))
            } else {
                fileCard
            }
        }
        .overlay {
            if isOpening {
                RoundedRectangle(cornerRadius: 14).fill(Palette.raised.opacity(0.6))
                BusyDots()
            }
        }
        .contentShape(.rect(cornerRadius: 14))
        .scaleEffect(pressing ? 0.95 : 1)
        .animation(Motion.snappy, value: pressing)
        .onTapGesture(perform: open)
        .onLongPressGesture(minimumDuration: 0.4) {
            if canDelete { menu = true }
        } onPressingChanged: { pressing = $0 }
        .sensoryFeedback(.impact(weight: .medium), trigger: menu) { _, open in open }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Löschen") { if canDelete { delete() } }
        .popup(isPresented: $menu, width: 220) {
            VStack(alignment: .leading, spacing: 2) {
                PopupHeader(title: attachment.filename)
                PopupRow(title: "Öffnen") {
                    Image(systemName: "eye").frame(width: 18)
                } action: {
                    menu = false
                    open()
                }
                PopupRow(title: "Löschen", tone: Palette.danger) {
                    Image(systemName: "trash").foregroundStyle(Palette.danger).frame(width: 18)
                } action: {
                    menu = false
                    delete()
                }
            }
            .padding(6)
        }
        .accessibilityLabel("\(attachment.filename), \(attachment.sizeText)")
        .accessibilityHint(canDelete ? "Lange drücken zum Löschen" : "")
    }

    private var fileCard: some View {
        HStack(spacing: 10) {
            Image(systemName: attachment.icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.inkSoft)
                .frame(width: 38, height: 38)
                .background(Palette.raised, in: .rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.filename)
                    .font(.geist(13.5, .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(attachment.sizeText)
                    .font(.geist(12))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .padding(.leading, 7)
        .padding(.trailing, 14)
        .frame(height: 52)
        .frame(maxWidth: 260, alignment: .leading)
        .background(Palette.fill.opacity(0.85), in: .rect(cornerRadius: 14))
    }

    private func open() {
        if attachment.isImage {
            animate(Motion.panel) { shell.lightbox = attachment }
            return
        }
        guard !isOpening else { return }
        isOpening = true
        Task {
            defer { isOpening = false }
            do {
                shell.quickLook = try await AttachmentCache.shared.fileURL(for: attachment, client: workspace.client)
            } catch {
                overlays.error(error)
            }
        }
    }
}

/// A picked file on its way up: its name and the busy dots.
struct UploadingTile: View {
    let file: UploadFile
    var size: CGFloat = 76

    var body: some View {
        HStack(spacing: 10) {
            BusyDots()
                .frame(width: 38, height: 38)
                .background(Palette.raised, in: .rect(cornerRadius: 10))
            Text(file.name)
                .font(.geist(13.5, .medium))
                .foregroundStyle(Palette.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.leading, 7)
        .padding(.trailing, 14)
        .frame(height: 52)
        .frame(maxWidth: 260, alignment: .leading)
        .background(Palette.fill.opacity(0.6), in: .rect(cornerRadius: 14))
    }
}

/// The image (or its thumbnail), with a soft placeholder while it loads.
struct AttachmentImage: View {
    let attachment: API.Attachment
    var thumbnail = true
    var contentMode: ContentMode = .fill

    @Environment(Workspace.self) private var workspace
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else {
                Rectangle().fill(Palette.fill)
                Image(systemName: failed ? "photo.badge.exclamationmark" : "photo")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Palette.tertiary)
            }
        }
        .animation(Motion.fade, value: image != nil)
        .task(id: attachment.id) {
            let wantsThumb = thumbnail && attachment.hasThumbnail
            do {
                let data = try await AttachmentCache.shared.data(for: attachment, thumbnail: wantsThumb, client: workspace.client)
                image = UIImage(data: data)
                failed = image == nil
            } catch {
                failed = true
            }
        }
    }
}

// MARK: - Section

/// The panel's action row ("Datei", room for more) and, once there are
/// any, the files under an "Anhänge" header.
struct AttachmentsSection<Actions: View>: View {
    let attachments: [API.Attachment]
    let canAdd: Bool
    let canDelete: (API.Attachment) -> Bool
    let upload: ([UploadFile]) async throws -> Void
    let delete: (API.Attachment) async throws -> Void
    /// More wide buttons next to "Datei" (same `PanelActionLabel` look).
    @ViewBuilder var actions: Actions

    @Environment(OverlayCenter.self) private var overlays
    @State private var uploading: [UploadFile] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if canAdd {
                HStack(spacing: 10) {
                    FilePickerButton(pick: add) {
                        PanelActionLabel(icon: "paperclip", title: "Datei")
                    }
                    actions
                }
            }

            if !attachments.isEmpty || !uploading.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Text("Anhänge").font(.label14).foregroundStyle(Palette.ink)
                        Text("\(attachments.count)")
                            .font(.geist(13)).monospacedDigit().foregroundStyle(Palette.secondary)
                            .contentTransition(.numericText(value: Double(attachments.count)))
                    }
                    AttachmentGrid(attachments: attachments, uploading: uploading, canDelete: canDelete) { attachment in
                        Task {
                            do {
                                try await delete(attachment)
                                overlays.toast("\(attachment.filename) gelöscht", tone: .success)
                            } catch {
                                overlays.error(error)
                            }
                        }
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: attachments.isEmpty && uploading.isEmpty)
    }

    private func add(_ files: [UploadFile]) {
        animate { uploading += files }
        Task {
            defer { animate { uploading.removeAll { file in files.contains(file) } } }
            do {
                try await upload(files)
                overlays.toast(files.count == 1 ? "Datei hochgeladen" : "\(files.count) Dateien hochgeladen", tone: .success)
            } catch {
                overlays.error(error)
            }
        }
    }
}

extension AttachmentsSection where Actions == EmptyView {
    init(attachments: [API.Attachment], canAdd: Bool, canDelete: @escaping (API.Attachment) -> Bool,
         upload: @escaping ([UploadFile]) async throws -> Void, delete: @escaping (API.Attachment) async throws -> Void) {
        self.init(attachments: attachments, canAdd: canAdd, canDelete: canDelete, upload: upload, delete: delete) { EmptyView() }
    }
}

/// A wide soft button in a panel's action row: icon + label, centered.
struct PanelActionLabel: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
            Text(title).font(.geist(14.5, .medium))
        }
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(Palette.fill.opacity(0.85), in: .rect(cornerRadius: 14))
        .contentShape(.rect(cornerRadius: 14))
    }
}

// MARK: - Lightbox

/// Full-window image viewer: pinch or double-tap to zoom, drag down or
/// tap ✕ to close, share from the top bar.
struct AttachmentLightbox: View {
    let attachment: API.Attachment
    let close: () -> Void

    @Environment(Workspace.self) private var workspace
    @State private var zoom: CGFloat = 1
    @State private var settledZoom: CGFloat = 1
    @State private var drag: CGSize = .zero
    @State private var shareURL: URL?

    var body: some View {
        ZStack {
            Color.black.opacity(0.92 - min(abs(drag.height) / 900, 0.5))
                .ignoresSafeArea()
                .onTapGesture(perform: close)

            AttachmentImage(attachment: attachment, thumbnail: false, contentMode: .fit)
                .scaleEffect(zoom)
                .offset(drag)
                .padding(.vertical, 70)
                .gesture(
                    MagnifyGesture()
                        .onChanged { zoom = max(1, settledZoom * $0.magnification) }
                        .onEnded { _ in
                            settledZoom = zoom
                            if zoom < 1.05 { animate(Motion.snappy) { zoom = 1; settledZoom = 1 } }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { value in drag = zoom > 1 ? value.translation : CGSize(width: 0, height: value.translation.height) }
                        .onEnded { value in
                            if zoom <= 1, abs(value.translation.height) > 140 || abs(value.predictedEndTranslation.height) > 420 {
                                close()
                            } else if zoom <= 1 {
                                animate(Motion.snappy) { drag = .zero }
                            }
                        }
                )
                .onTapGesture(count: 2) {
                    animate(Motion.snappy) {
                        zoom = zoom > 1 ? 1 : 2.5
                        settledZoom = zoom
                        drag = .zero
                    }
                }

            VStack {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(attachment.filename).font(.geist(15, .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(attachment.sizeText).font(.geist(12.5)).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                    if let shareURL {
                        ShareLink(item: shareURL) { lightboxButton("square.and.arrow.up") }
                            .accessibilityLabel("Teilen")
                    }
                    Button(action: close) { lightboxButton("xmark") }
                        .buttonStyle(.press)
                        .accessibilityLabel("Schließen")
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                Spacer()
            }
        }
        .task(id: attachment.id) {
            shareURL = try? await AttachmentCache.shared.fileURL(for: attachment, client: workspace.client)
        }
    }

    private func lightboxButton(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(.white.opacity(0.14), in: .circle)
    }
}
