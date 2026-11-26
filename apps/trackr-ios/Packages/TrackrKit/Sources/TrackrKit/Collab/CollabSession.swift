//
//  One live document: a CollabEngine handle kept in sync with the server over
//  the Hocuspocus protocol.
//
//  Lifecycle per connection: authenticate → server confirms (scope) → both
//  sides exchange sync step 1/2 → `synced`. From then on local edits go out as
//  updates and remote updates arrive as `changed`. Local edits made while
//  offline stay in the engine and reach the server through the next
//  handshake (the server's step 1 asks for everything it's missing).
//

import Foundation

public actor CollabSession {
    public enum Event: Sendable, Equatable {
        /// First full state after (re)connecting.
        case synced(DocumentNode, readOnly: Bool)
        /// Someone else changed the document.
        case changed(DocumentNode)
        /// Lost the connection; retrying.
        case disconnected
        /// Access denied or the server closed the document — not retried.
        case failed(String)
    }

    private let engine: CollabEngine
    private let documentName: String
    private let token: @Sendable () async throws -> String
    private let connect: CollabTransportFactory
    private let retryDelays: [Duration]

    private var handle: CollabEngine.Handle?
    private var transport: (any CollabTransport)?
    private var loop: Task<Void, Never>?
    private var continuation: AsyncStream<Event>.Continuation?
    private var isSynced = false
    private var isReadOnly = false
    /// Updates sent but not yet acknowledged by the server.
    public private(set) var unacknowledged = 0

    /// - documentName: the `document.id` behind a wiki page or note.
    public init(
        engine: CollabEngine,
        documentName: String,
        token: @escaping @Sendable () async throws -> String,
        connect: @escaping CollabTransportFactory,
        retryDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(5), .seconds(10), .seconds(30)]
    ) {
        self.engine = engine
        self.documentName = documentName
        self.token = token
        self.connect = connect
        self.retryDelays = retryDelays
    }

    // MARK: Public

    public func start() async throws -> AsyncStream<Event> {
        precondition(loop == nil, "CollabSession.start() called twice")
        handle = try await engine.open()
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self, bufferingPolicy: .bufferingNewest(16))
        self.continuation = continuation
        loop = Task { await self.run() }
        return stream
    }

    public func stop() async {
        loop?.cancel()
        loop = nil
        await transport?.close()
        transport = nil
        continuation?.finish()
        continuation = nil
        if let handle { await engine.close(handle) }
        handle = nil
    }

    /// Replace the document with `document`. Throws if it violates the schema
    /// or the session is read-only; the shared state is untouched then.
    public func write(_ document: DocumentNode) async throws {
        guard let handle else { throw CollabEngine.Failure(description: "session not started") }
        guard !isReadOnly else { throw CollabEngine.Failure(description: "read-only") }
        guard let update = try await engine.write(handle, document: document) else { return }
        // Not synced yet: the next handshake carries it.
        guard isSynced, let transport else { return }
        unacknowledged += 1
        try? await transport.send(HocuspocusMessage.update(document: documentName, update: update))
    }

    public func current() async throws -> DocumentNode {
        guard let handle else { throw CollabEngine.Failure(description: "session not started") }
        return try await engine.read(handle)
    }

    // MARK: Connection loop

    private func run() async {
        var attempt = 0
        while !Task.isCancelled {
            let outcome = await connectOnce()
            isSynced = false
            transport = nil
            switch outcome {
            case .stopped: return
            case .fatal(let reason):
                continuation?.yield(.failed(reason))
                continuation?.finish()
                return
            case .dropped(let wasSynced):
                if wasSynced { attempt = 0 }
                continuation?.yield(.disconnected)
                let delay = retryDelays[min(attempt, retryDelays.count - 1)]
                attempt += 1
                try? await Task.sleep(for: delay)
            }
        }
    }

    private enum Outcome { case stopped, dropped(wasSynced: Bool), fatal(String) }

    private func connectOnce() async -> Outcome {
        guard let handle else { return .stopped }
        let transport: any CollabTransport
        do {
            let token = try await token()
            transport = try await connect()
            self.transport = transport
            try await transport.send(HocuspocusMessage.authenticate(document: documentName, token: token))
        } catch {
            return Task.isCancelled ? .stopped : .dropped(wasSynced: false)
        }

        while !Task.isCancelled {
            let frame: Data
            do { frame = try await transport.receive() } catch {
                return Task.isCancelled ? .stopped : .dropped(wasSynced: isSynced)
            }
            guard let (name, message) = try? HocuspocusMessage.decode(frame), name == documentName else { continue }
            do {
                switch message {
                case .tokenRequested:
                    try await transport.send(HocuspocusMessage.authenticate(document: documentName, token: try await token()))
                case .authenticated(let scope):
                    isReadOnly = scope == "readonly"
                    let sv = try await engine.stateVector(handle)
                    try await transport.send(HocuspocusMessage.syncStep1(document: documentName, stateVector: sv))
                case .permissionDenied(let reason):
                    await transport.close()
                    return .fatal(reason.isEmpty ? "permission denied" : reason)
                case .syncStep1(let stateVector):
                    let missing = try await engine.diff(handle, against: stateVector)
                    try await transport.send(HocuspocusMessage.syncStep2(document: documentName, update: missing))
                case .syncStep2(let update):
                    try await engine.applyRemote(handle, update: update)
                    if !isSynced {
                        isSynced = true
                        unacknowledged = 0
                        continuation?.yield(.synced(try await engine.read(handle), readOnly: isReadOnly))
                    } else {
                        continuation?.yield(.changed(try await engine.read(handle)))
                    }
                case .update(let update):
                    try await engine.applyRemote(handle, update: update)
                    if isSynced { continuation?.yield(.changed(try await engine.read(handle))) }
                case .syncStatus:
                    unacknowledged = max(0, unacknowledged - 1)
                case .close(let reason):
                    await transport.close()
                    return .fatal(reason.isEmpty ? "closed by server" : reason)
                case .ignored:
                    break
                }
            } catch {
                // A frame we couldn't apply means our state is suspect —
                // reconnect and let the handshake repair it.
                await transport.close()
                return Task.isCancelled ? .stopped : .dropped(wasSynced: isSynced)
            }
        }
        await transport.close()
        return .stopped
    }
}
