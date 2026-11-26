//
//  The CRDT side of the native document editor.
//
//  Wiki pages and notes are Yjs documents in the exact shape y-prosemirror
//  writes for the web's Tiptap editor. Instead of re-implementing that mapping
//  in Swift (one mismatch and the web can't open the page any more), the app
//  runs the web's own yjs + y-prosemirror + schema in JavaScriptCore — no
//  WebView, no DOM. See web/src/lib/editor/native/engine.ts for the contract.
//
//  The editor speaks ProseMirror JSON (`DocumentNode`); Yjs binaries stay
//  opaque `Data` that only the engine and the socket look at.
//
//  One engine hosts many documents (handles). It's an actor: JavaScriptCore
//  serializes on its VM anyway, and callers on the main actor never block on a
//  diff of a large page.
//

import Foundation
import JavaScriptCore
import Security

public actor CollabEngine {
    public struct Failure: Error, CustomStringConvertible, Equatable {
        public let description: String
    }

    /// An open document inside the engine.
    public struct Handle: Hashable, Sendable {
        fileprivate let raw: Int32
    }

    private let context: JSContext
    private let api: JSValue

    public init() throws {
        guard let context = JSContext() else { throw Failure(description: "JavaScriptCore unavailable") }
        context.name = "trackr-collab"

        // Yjs needs random client ids; JavaScriptCore has no `crypto`.
        let random: @convention(block) (Int) -> [UInt32] = { count in
            var values = [UInt32](repeating: 0, count: max(0, count))
            values.withUnsafeMutableBytes { buffer in
                guard let base = buffer.baseAddress else { return }
                _ = SecRandomCopyBytes(kSecRandomDefault, buffer.count, base)
            }
            return values
        }
        let native = JSValue(newObjectIn: context)
        native?.setObject(unsafeBitCast(random, to: AnyObject.self), forKeyedSubscript: "random" as NSString)
        context.setObject(native, forKeyedSubscript: "__trackrNative" as NSString)

        guard let url = Bundle.module.url(forResource: "collab-engine", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8)
        else { throw Failure(description: "collab-engine.js missing from TrackrKit resources") }
        context.evaluateScript(source, withSourceURL: url)
        if let exception = context.exception {
            throw Failure(description: "collab engine failed to load: \(exception)")
        }
        guard let api = context.objectForKeyedSubscript("TrackrCollab"), api.isObject else {
            throw Failure(description: "collab engine did not register TrackrCollab")
        }
        self.context = context
        self.api = api
    }

    // MARK: Documents

    public func open() throws -> Handle {
        Handle(raw: try call("open").toInt32())
    }

    public func close(_ handle: Handle) {
        _ = try? call("close", handle.raw)
    }

    /// Apply an update that came from the server. Never produces an outgoing
    /// update. Returns whether it changed anything (the server echoes our own).
    @discardableResult
    public func applyRemote(_ handle: Handle, update: Data) throws -> Bool {
        try call("applyRemote", handle.raw, update.base64EncodedString()).toBool()
    }

    public func stateVector(_ handle: Handle) throws -> Data {
        try decode(call("stateVector", handle.raw))
    }

    /// Everything the peer with `stateVector` is missing (all of it when nil).
    public func diff(_ handle: Handle, against stateVector: Data?) throws -> Data {
        try decode(call("diff", handle.raw, stateVector?.base64EncodedString() ?? ""))
    }

    public func read(_ handle: Handle) throws -> DocumentNode {
        let json = try call("read", handle.raw).toString() ?? ""
        return try JSONDecoder().decode(DocumentNode.self, from: Data(json.utf8))
    }

    /// Diff `document` into the shared state. Returns the update to send, or
    /// nil when nothing changed. Throws — leaving the document untouched — if
    /// the content doesn't fit the schema.
    public func write(_ handle: Handle, document: DocumentNode) throws -> Data? {
        let json = String(decoding: try JSONEncoder().encode(document), as: UTF8.self)
        let update = try decode(call("write", handle.raw, json))
        return update.isEmpty ? nil : update
    }

    public struct UndoResult: Sendable {
        /// The update to send, nil when there was nothing to undo/redo.
        public let update: Data?
        public let canUndo: Bool
        public let canRedo: Bool
    }

    /// Revert this client's last change (typing within half a second is one step).
    public func undo(_ handle: Handle) throws -> UndoResult { try history("undo", handle) }
    public func redo(_ handle: Handle) throws -> UndoResult { try history("redo", handle) }

    /// End the current undo step (toolbar actions are steps of their own).
    public func stopCapturing(_ handle: Handle) {
        _ = try? call("stopCapturing", handle.raw)
    }

    private func history(_ name: String, _ handle: Handle) throws -> UndoResult {
        struct Raw: Decodable { let update: String; let canUndo: Bool; let canRedo: Bool }
        let json = try call(name, handle.raw).toString() ?? "{}"
        let raw = try JSONDecoder().decode(Raw.self, from: Data(json.utf8))
        let update = raw.update.isEmpty ? nil : Data(base64Encoded: raw.update)
        return UndoResult(update: update, canUndo: raw.canUndo, canRedo: raw.canRedo)
    }

    public func schemaInfo() throws -> (nodes: [String], marks: [String]) {
        struct Info: Decodable { let nodes: [String]; let marks: [String] }
        let json = try call("schemaInfo").toString() ?? "{}"
        let info = try JSONDecoder().decode(Info.self, from: Data(json.utf8))
        return (info.nodes, info.marks)
    }

    // MARK: Bridge

    @discardableResult
    private func call(_ name: String, _ arguments: Any...) throws -> JSValue {
        context.exception = nil
        let result = api.invokeMethod(name, withArguments: arguments)
        if let exception = context.exception {
            context.exception = nil
            let message = exception.objectForKeyedSubscript("message")?.toString() ?? exception.toString() ?? "unknown"
            throw Failure(description: "\(name): \(message)")
        }
        guard let result else { throw Failure(description: "\(name): no result") }
        return result
    }

    private func decode(_ value: JSValue) throws -> Data {
        let string = value.toString() ?? ""
        if string.isEmpty { return Data() }
        guard let data = Data(base64Encoded: string) else { throw Failure(description: "engine returned invalid base64") }
        return data
    }
}
