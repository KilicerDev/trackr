//
//  The Hocuspocus v4 wire protocol, as far as a document client needs it.
//  Every frame starts with the document name (one socket can multiplex docs),
//  then a message type; Sync frames wrap the y-protocols sync messages.
//  Mirrors @hocuspocus/provider's OutgoingMessages + MessageReceiver.
//

import Foundation

enum HocuspocusMessage {
    private enum MessageType: UInt {
        case sync = 0, awareness = 1, auth = 2, queryAwareness = 3, syncReply = 4
        case stateless = 5, broadcastStateless = 6, close = 7, syncStatus = 8
    }

    private enum SyncType: UInt { case step1 = 0, step2 = 1, update = 2 }
    private enum AuthType: UInt { case token = 0, permissionDenied = 1, authenticated = 2 }

    /// Sent along with the token, like the JS provider's version string.
    static let clientVersion = "trackr-ios/1"

    enum Incoming: Equatable {
        /// The server asks for what we have that it doesn't (reply with step 2).
        case syncStep1(stateVector: Data)
        /// The server's answer to our step 1 — after applying it we're synced.
        case syncStep2(update: Data)
        /// A live change from another client.
        case update(Data)
        case authenticated(scope: String)
        case permissionDenied(reason: String)
        /// The server wants the token (again) — answer with `authenticate`.
        case tokenRequested
        /// The server acknowledged (or refused) one of our updates.
        case syncStatus(applied: Bool)
        case close(reason: String)
        /// Awareness, stateless and the like — not used by the app yet.
        case ignored(type: UInt)
    }

    enum DecodeError: Error, Equatable { case unknownSyncType(UInt), unknownAuthType(UInt) }

    // MARK: Outgoing

    static func authenticate(document: String, token: String) -> Data {
        var e = header(document, .auth)
        e.writeVarUint(AuthType.token.rawValue)
        e.writeVarString(token)
        e.writeVarString(clientVersion)
        return e.data
    }

    static func syncStep1(document: String, stateVector: Data) -> Data {
        sync(document, .step1, stateVector)
    }

    static func syncStep2(document: String, update: Data) -> Data {
        sync(document, .step2, update)
    }

    static func update(document: String, update: Data) -> Data {
        sync(document, .update, update)
    }

    private static func header(_ document: String, _ type: MessageType) -> Lib0Encoder {
        var e = Lib0Encoder()
        e.writeVarString(document)
        e.writeVarUint(type.rawValue)
        return e
    }

    private static func sync(_ document: String, _ type: SyncType, _ payload: Data) -> Data {
        var e = header(document, .sync)
        e.writeVarUint(type.rawValue)
        e.writeVarUint8Array(payload)
        return e.data
    }

    // MARK: Incoming

    static func decode(_ data: Data) throws -> (document: String, message: Incoming) {
        var d = Lib0Decoder(data)
        let document = try d.readVarString()
        let rawType = try d.readVarUint()
        switch MessageType(rawValue: rawType) {
        case .sync, .syncReply:
            let syncType = try d.readVarUint()
            let payload = try d.readVarUint8Array()
            switch SyncType(rawValue: syncType) {
            case .step1: return (document, .syncStep1(stateVector: payload))
            case .step2: return (document, .syncStep2(update: payload))
            case .update: return (document, .update(payload))
            case nil: throw DecodeError.unknownSyncType(syncType)
            }
        case .auth:
            let authType = try d.readVarUint()
            switch AuthType(rawValue: authType) {
            case .authenticated: return (document, .authenticated(scope: try d.readVarString()))
            case .permissionDenied: return (document, .permissionDenied(reason: try d.readVarString()))
            case .token: return (document, .tokenRequested)
            case nil: throw DecodeError.unknownAuthType(authType)
            }
        case .syncStatus:
            return (document, .syncStatus(applied: try d.readVarInt() == 1))
        case .close:
            return (document, .close(reason: (try? d.readVarString()) ?? ""))
        default:
            return (document, .ignored(type: rawType))
        }
    }
}
