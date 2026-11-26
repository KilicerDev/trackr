import Foundation

// MARK: - Shapes

extension API {
    /// A stored file on a task, ticket, comment or ticket message (the
    /// server's `AttachmentPublic`).
    public struct Attachment: Codable, Sendable, Hashable, Identifiable {
        public let id: String
        public let entityType: String
        public let entityId: String
        public let filename: String
        public let mimeType: String
        public let sizeBytes: Int
        public let width: Int?
        public let height: Int?
        /// A WebP preview exists (`?thumb`), images only.
        public let hasThumbnail: Bool
        public let uploadedBy: String?
        public let createdAt: String?

        public var isImage: Bool { mimeType.hasPrefix("image/") && mimeType != "image/svg+xml" }

        public init(
            id: String, entityType: String, entityId: String, filename: String, mimeType: String,
            sizeBytes: Int, width: Int? = nil, height: Int? = nil, hasThumbnail: Bool = false,
            uploadedBy: String? = nil, createdAt: String? = nil
        ) {
            self.id = id
            self.entityType = entityType
            self.entityId = entityId
            self.filename = filename
            self.mimeType = mimeType
            self.sizeBytes = sizeBytes
            self.width = width
            self.height = height
            self.hasThumbnail = hasThumbnail
            self.uploadedBy = uploadedBy
            self.createdAt = createdAt
        }
    }
}

/// What a file can be attached to after the fact.
public enum AttachmentParent: String, Sendable {
    case task, ticket
}

// MARK: - Endpoints

extension APIClient {
    /// The file's bytes; `thumbnail` asks for the small WebP preview
    /// (images that have one).
    public func attachmentData(id: String, thumbnail: Bool = false) async throws -> Data {
        let query = thumbnail ? [URLQueryItem(name: "thumb", value: "1")] : []
        return try await raw("GET", "/api/attachments/\(id)", query: query).0
    }

    /// Adds one file to an existing task or ticket.
    public func uploadAttachment(_ file: UploadFile, to parent: AttachmentParent, id: String) async throws -> API.Attachment {
        struct Created: Decodable { let attachment: API.Attachment }
        var form = MultipartForm()
        form.add(name: "entityType", value: parent.rawValue)
        form.add(name: "entityId", value: id)
        form.add(name: "file", file: file)
        let (data, _) = try await multipart("/api/attachments", form: form)
        return try JSONDecoder().decode(Created.self, from: data).attachment
    }

    /// Soft-deletes a file (uploader, or whoever may edit the parent).
    public func deleteAttachment(id: String) async throws {
        _ = try await raw("DELETE", "/api/attachments/\(id)")
    }
}
