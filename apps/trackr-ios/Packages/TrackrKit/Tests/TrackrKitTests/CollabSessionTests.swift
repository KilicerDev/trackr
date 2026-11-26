import Foundation
import Testing
@testable import TrackrKit

private func p(_ text: String) -> DocumentNode { DocumentNode(type: "paragraph", content: [.text(text)]) }
private func doc(_ blocks: DocumentNode...) -> DocumentNode { DocumentNode(type: "doc", content: blocks) }

/// An in-memory Hocuspocus server for one document, backed by its own engine
/// handle — behaves like @hocuspocus/server for auth, sync and updates.
private actor FakeServer {
    let engine: CollabEngine
    let handle: CollabEngine.Handle
    let name = "doc-1"
    var scope = "read-write"
    var deny: String?
    /// Like Hocuspocus 4: every update goes back to all connections, its sender too.
    var echo = false
    private(set) var receivedTokens: [String] = []
    private var client: FakeTransport?

    init() async throws {
        engine = try CollabEngine()
        handle = try await engine.open()
    }

    func configure(scope: String = "read-write", deny: String? = nil, echo: Bool = false) {
        self.scope = scope
        self.deny = deny
        self.echo = echo
    }

    func seed(_ document: DocumentNode) async throws { _ = try await engine.write(handle, document: document) }
    func content() async throws -> DocumentNode { try await engine.read(handle) }

    func accept() -> FakeTransport {
        let t = FakeTransport(server: self)
        client = t
        return t
    }

    /// Simulates the network dropping.
    func dropClient() async { await client?.fail() }

    /// Another user edits on the web while we're connected.
    func remoteEdit(_ document: DocumentNode) async throws {
        guard let update = try await engine.write(handle, document: document) else { return }
        await client?.push(HocuspocusMessage.update(document: name, update: update))
    }

    func handle(_ frame: Data, from t: FakeTransport) async throws {
        var d = Lib0Decoder(frame)
        _ = try d.readVarString()
        switch try d.readVarUint() {
        case 2: // auth
            _ = try d.readVarUint()
            receivedTokens.append(try d.readVarString())
            if let deny {
                await t.push(reply(type: 2) { $0.writeVarUint(1); $0.writeVarString(deny) })
                return
            }
            await t.push(reply(type: 2) { $0.writeVarUint(2); $0.writeVarString(self.scope) })
            let sv = try await engine.stateVector(handle)
            await t.push(HocuspocusMessage.syncStep1(document: name, stateVector: sv))
        case 0: // sync
            let syncType = try d.readVarUint()
            let payload = try d.readVarUint8Array()
            switch syncType {
            case 0:
                let missing = try await engine.diff(handle, against: payload)
                await t.push(HocuspocusMessage.syncStep2(document: name, update: missing))
            default:
                guard scope != "readonly" else { return }
                try await engine.applyRemote(handle, update: payload)
                if syncType == 2 {
                    if echo { await t.push(HocuspocusMessage.update(document: name, update: payload)) }
                    await t.push(reply(type: 8) { $0.writeVarUint(1) })
                }
            }
        default: break
        }
    }

    private func reply(type: UInt, _ body: (inout Lib0Encoder) -> Void) -> Data {
        var e = Lib0Encoder()
        e.writeVarString(name)
        e.writeVarUint(type)
        body(&e)
        return e.data
    }
}

private actor FakeTransport: CollabTransport {
    private let server: FakeServer
    private var inbox: [Data] = []
    private var waiter: CheckedContinuation<Data, Error>?
    private var closed = false

    init(server: FakeServer) { self.server = server }

    func send(_ data: Data) async throws {
        guard !closed else { throw URLError(.networkConnectionLost) }
        try await server.handle(data, from: self)
    }

    func receive() async throws -> Data {
        if closed { throw URLError(.networkConnectionLost) }
        if !inbox.isEmpty { return inbox.removeFirst() }
        return try await withCheckedThrowingContinuation { waiter = $0 }
    }

    func close() async { fail() }

    func push(_ data: Data) {
        guard !closed else { return }
        if let waiter { self.waiter = nil; waiter.resume(returning: data) } else { inbox.append(data) }
    }

    func fail() {
        closed = true
        waiter?.resume(throwing: URLError(.networkConnectionLost))
        waiter = nil
    }
}

private func session(_ server: FakeServer, engine: CollabEngine) -> CollabSession {
    CollabSession(
        engine: engine,
        documentName: "doc-1",
        token: { "token-\(UUID().uuidString.prefix(4))" },
        connect: { await server.accept() },
        retryDelays: [.milliseconds(10)]
    )
}

private func next(_ it: inout AsyncStream<CollabSession.Event>.Iterator) async -> CollabSession.Event? {
    await it.next()
}

struct CollabSessionTests {
    @Test func handshakeDeliversServerContent() async throws {
        let server = try await FakeServer()
        try await server.seed(doc(p("vom Server")))
        let s = session(server, engine: try CollabEngine())
        var events = try await s.start().makeAsyncIterator()

        guard case .synced(let content, let readOnly, _) = await next(&events) else { Issue.record("not synced"); return }
        #expect(content.plainText == "vom Server")
        #expect(!readOnly)
        #expect(await server.receivedTokens.count == 1)
        await s.stop()
    }

    @Test func localEditsReachTheServer() async throws {
        let server = try await FakeServer()
        try await server.seed(doc(p("eins")))
        let s = session(server, engine: try CollabEngine())
        var events = try await s.start().makeAsyncIterator()
        _ = await next(&events)

        try await s.write(doc(p("eins"), p("zwei aus iOS")))
        #expect(try await server.content().plainText == "eins" + "zwei aus iOS")
        #expect(await s.unacknowledged == 0)
        await s.stop()
    }

    @Test func remoteEditsArriveAsChanges() async throws {
        let server = try await FakeServer()
        try await server.seed(doc(p("eins")))
        let s = session(server, engine: try CollabEngine())
        var events = try await s.start().makeAsyncIterator()
        _ = await next(&events)

        try await server.remoteEdit(doc(p("eins vom Web")))
        guard case .changed(let content, _) = await next(&events) else { Issue.record("no change"); return }
        #expect(content.plainText == "eins vom Web")
        await s.stop()
    }

    @Test func offlineEditsMergeAfterReconnect() async throws {
        let server = try await FakeServer()
        try await server.seed(doc(p("Basis"), p("Web-Absatz")))
        let s = session(server, engine: try CollabEngine())
        var events = try await s.start().makeAsyncIterator()
        _ = await next(&events)

        // Connection drops; both sides keep editing different paragraphs.
        await server.dropClient()
        #expect(await next(&events) == .disconnected)
        try await s.write(doc(p("Basis (offline in iOS)"), p("Web-Absatz")))
        try await server.seed(doc(p("Basis"), p("Web-Absatz (inzwischen im Web)")))

        guard case .synced(let merged, _, _) = await next(&events) else { Issue.record("no resync"); return }
        let expected = "Basis (offline in iOS)" + "Web-Absatz (inzwischen im Web)"
        #expect(merged.plainText == expected)
        #expect(try await server.content().plainText == expected)
        // A fresh token per connection (they're short-lived).
        #expect(await server.receivedTokens.count == 2)
        await s.stop()
    }

    @Test func deniedAccessFailsWithoutRetrying() async throws {
        let server = try await FakeServer()
        await server.configure(deny: "forbidden")
        let s = session(server, engine: try CollabEngine())
        var events = try await s.start().makeAsyncIterator()
        #expect(await next(&events) == .failed("forbidden"))
        #expect(await next(&events) == nil)
        #expect(await server.receivedTokens.count == 1)
    }

    @Test func readOnlyScopeBlocksWrites() async throws {
        let server = try await FakeServer()
        try await server.seed(doc(p("nur lesen")))
        await server.configure(scope: "readonly")
        let s = session(server, engine: try CollabEngine())
        var events = try await s.start().makeAsyncIterator()
        guard case .synced(_, let readOnly, _) = await next(&events) else { Issue.record("not synced"); return }
        #expect(readOnly)
        await #expect(throws: CollabEngine.Failure.self) { try await s.write(doc(p("geändert"))) }
        #expect(try await server.content().plainText == "nur lesen")
        await s.stop()
    }

    @Test func staleWritesAreRefusedInsteadOfOverwriting() async throws {
        let server = try await FakeServer()
        try await server.seed(doc(p("eins")))
        let s = session(server, engine: try CollabEngine())
        var events = try await s.start().makeAsyncIterator()
        guard case .synced(let base, _, let version) = await next(&events) else { Issue.record("not synced"); return }

        // Someone else edits; our next write still sits on the old version.
        try await server.remoteEdit(doc(p("eins"), p("vom Web")))
        _ = await next(&events)
        var mine = base
        mine.content?.append(p("aus iOS"))
        do {
            try await s.write(mine, basedOn: version)
            Issue.record("stale write went through")
        } catch let stale as CollabSession.Stale {
            #expect(stale.latest.plainText == "eins" + "vom Web")
            // Rebased on the latest, it goes through and keeps both.
            var rebased = stale.latest
            rebased.content?.append(p("aus iOS"))
            try await s.write(rebased, basedOn: stale.version)
        }
        #expect(try await server.content().plainText == "eins" + "vom Web" + "aus iOS")
        await s.stop()
    }

    @Test func undoRevertsOwnChangesAndReachesTheServer() async throws {
        let server = try await FakeServer()
        try await server.seed(doc(p("eins")))
        let s = session(server, engine: try CollabEngine())
        var events = try await s.start().makeAsyncIterator()
        _ = await next(&events)
        await s.endUndoStep()
        try await s.write(doc(p("eins"), p("zwei")))
        let undone = try await s.undo()
        #expect(undone?.plainText == "eins")
        #expect(try await server.content().plainText == "eins")
        let redone = try await s.redo()
        #expect(redone?.plainText == "eins" + "zwei")
        await s.stop()
    }

    @Test func echoesOfOwnWritesDontMakeTheNextWriteStale() async throws {
        let server = try await FakeServer()
        try await server.seed(doc(p("a")))
        await server.configure(echo: true)
        let s = session(server, engine: try CollabEngine())
        var events = try await s.start().makeAsyncIterator()
        guard case .synced(_, _, let version) = await next(&events) else { Issue.record("not synced"); return }
        try await s.write(doc(p("ab")), basedOn: version)
        try await Task.sleep(for: .milliseconds(50))
        // The echo came back; it changed nothing, so the version holds.
        #expect(await s.version == version)
        try await s.write(doc(p("abc")), basedOn: version)
        #expect(try await server.content().plainText == "abc")
        await s.stop()
    }
}
