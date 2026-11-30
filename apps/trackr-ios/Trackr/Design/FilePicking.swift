//
//  Picking files to upload: a small popup offers "Fotos" (photo library)
//  or "Dateien" (Files app). The two pickers themselves are the only
//  system sheets besides sign-in — there's no custom way into either.
//

import PhotosUI
import SwiftUI
import TrackrKit
import UniformTypeIdentifiers

/// Wraps any label into a button that ends in a list of `UploadFile`s.
struct FilePickerButton<Label: View>: View {
    var edge: HorizontalEdge = .leading
    let pick: ([UploadFile]) -> Void
    @ViewBuilder var label: Label

    @State private var menu = false

    var body: some View {
        Button { menu.toggle() } label: { label }
            .buttonStyle(.press)
            .filePicker(isPresented: $menu, edge: edge, pick: pick)
    }
}

extension View {
    /// "Fotos & Videos" / "Dateien" menu anchored on this view, then the
    /// matching system picker; ends in `pick` with the chosen files.
    func filePicker(isPresented: Binding<Bool>, edge: HorizontalEdge = .leading,
                    pick: @escaping ([UploadFile]) -> Void) -> some View {
        modifier(FilePickerMenu(isPresented: isPresented, edge: edge, pick: pick))
    }
}

private struct FilePickerMenu: ViewModifier {
    @Binding var isPresented: Bool
    let edge: HorizontalEdge
    let pick: ([UploadFile]) -> Void

    @State private var isImporting = false
    @State private var isPickingPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @Environment(OverlayCenter.self) private var overlays

    func body(content: Content) -> some View {
        content
            .popup(isPresented: $isPresented, edge: edge, width: 230) {
                VStack(alignment: .leading, spacing: 2) {
                    PopupRow(title: "Fotos & Videos") {
                        Image(systemName: "photo.on.rectangle").frame(width: 18)
                    } action: {
                        isPresented = false
                        isPickingPhotos = true
                    }
                    PopupRow(title: "Dateien") {
                        Image(systemName: "folder").frame(width: 18)
                    } action: {
                        isPresented = false
                        isImporting = true
                    }
                }
                .padding(6)
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    let files = FileSources.files(from: urls)
                    if !files.isEmpty { pick(files) }
                    if files.count < urls.count {
                        overlays.toast(urls.count == 1 ? "Datei konnte nicht gelesen werden"
                                                       : "Nicht alle Dateien konnten gelesen werden", tone: .error)
                    }
                case .failure(let error):
                    overlays.error(error)
                }
            }
            .photosPicker(isPresented: $isPickingPhotos, selection: $photoItems, maxSelectionCount: 10,
                          matching: .any(of: [.images, .videos]))
            .onChange(of: photoItems) {
                guard !photoItems.isEmpty else { return }
                let items = photoItems
                photoItems = []
                Task {
                    let files = await FileSources.files(from: items)
                    if !files.isEmpty { pick(files) }
                }
            }
    }
}

enum FileSources {
    /// Files from the document picker (security-scoped URLs).
    static func files(from urls: [URL]) -> [UploadFile] {
        urls.compactMap { url in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return nil }
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            return UploadFile(name: url.lastPathComponent, mimeType: type, data: data)
        }
    }

    /// Photos become JPEG at most 2560 px on the long side (HEIC isn't
    /// readable everywhere the files end up, and full-size camera shots are
    /// heavy for an attachment); videos go as they are.
    static func files(from items: [PhotosPickerItem]) async -> [UploadFile] {
        var files: [UploadFile] = []
        let stamp = Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash))
        for (index, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let suffix = items.count > 1 ? "-\(index + 1)" : ""
            let type = item.supportedContentTypes.first
            if type?.conforms(to: .movie) == true {
                let ext = type?.preferredFilenameExtension ?? "mov"
                files.append(UploadFile(name: "Video-\(stamp)\(suffix).\(ext)",
                                        mimeType: type?.preferredMIMEType ?? "video/quicktime", data: data))
            } else if let image = UIImage(data: data), let jpeg = downscaled(image).jpegData(compressionQuality: 0.82) {
                files.append(UploadFile(name: "Foto-\(stamp)\(suffix).jpg", mimeType: "image/jpeg", data: jpeg))
            }
        }
        return files
    }

    private static func downscaled(_ image: UIImage, maxSide: CGFloat = 2560) -> UIImage {
        let side = max(image.size.width, image.size.height)
        guard side > maxSide else { return image }
        let scale = maxSide / side
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }
}

/// Picked-but-not-sent files: removable pills.
struct StagedFiles: View {
    @Binding var files: [UploadFile]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(files) { file in
                Button {
                    animate { files.removeAll { $0.id == file.id } }
                } label: {
                    Pill(text: file.name, trailingIcon: "xmark")
                        .frame(maxWidth: 220)
                }
                .buttonStyle(.press)
                .accessibilityLabel("\(file.name) entfernen")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.respecting(Motion.snappy), value: files)
    }
}
