import Foundation

/// A file to upload: name, MIME type, bytes.
public struct UploadFile: Sendable, Hashable, Identifiable {
    public let id = UUID()
    public let name: String
    public let mimeType: String
    public let data: Data

    public init(name: String, mimeType: String, data: Data) {
        self.name = name
        self.mimeType = mimeType
        self.data = data
    }
}

/// multipart/form-data body builder.
public struct MultipartForm: Sendable {
    public let boundary = "trackr-\(UUID().uuidString)"
    private var parts = Data()

    public init() {}

    /// The parts plus the closing boundary.
    public var body: Data { parts + Data("--\(boundary)--\r\n".utf8) }

    public mutating func add(name: String, value: String) {
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
        append(value)
        append("\r\n")
    }

    public mutating func add(name: String, file: UploadFile) {
        let filename = file.name.replacingOccurrences(of: "\"", with: "'")
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
        append("Content-Type: \(file.mimeType)\r\n\r\n")
        parts.append(file.data)
        append("\r\n")
    }

    private mutating func append(_ string: String) {
        parts.append(Data(string.utf8))
    }
}
