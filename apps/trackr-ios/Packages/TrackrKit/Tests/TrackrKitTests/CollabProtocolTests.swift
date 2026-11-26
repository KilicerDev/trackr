import Foundation
import Testing
@testable import TrackrKit

/// Reference bytes come from lib0 / the JS provider's own encoders.
struct CollabProtocolTests {
    private func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
    private func bytes(_ hex: String) -> Data {
        Data(stride(from: 0, to: hex.count, by: 2).map {
            UInt8(hex[hex.index(hex.startIndex, offsetBy: $0)..<hex.index(hex.startIndex, offsetBy: $0 + 2)], radix: 16)!
        })
    }

    @Test func authFrameMatchesProvider() {
        let frame = HocuspocusMessage.authenticate(document: "doc-1", token: "tök")
        #expect(hex(frame) == "05646f632d3102000474c3b66b0c747261636b722d696f732f31")
    }

    @Test func multiByteLengthPrefix() {
        let frame = HocuspocusMessage.syncStep1(document: "doc-1", stateVector: Data(repeating: 7, count: 300))
        #expect(hex(frame).hasPrefix("05646f632d310000ac0207070707070707070707"))
        #expect(frame.count == 6 + 2 + 2 + 300)
    }

    @Test func signedVarInts() throws {
        for (value, encoded) in [(-1, "41"), (63, "3f"), (64, "8001"), (-1000, "e80f"), (123456, "80890f")] {
            var d = Lib0Decoder(bytes(encoded))
            #expect(try d.readVarInt() == value)
            #expect(d.isAtEnd)
        }
    }

    @Test func decodesServerFrames() throws {
        #expect(try HocuspocusMessage.decode(bytes("05646f632d310801")) == ("doc-1", .syncStatus(applied: true)))

        var e = Lib0Encoder()
        e.writeVarString("doc-1"); e.writeVarUint(2); e.writeVarUint(2); e.writeVarString("readonly")
        #expect(try HocuspocusMessage.decode(e.data) == ("doc-1", .authenticated(scope: "readonly")))

        e = Lib0Encoder()
        e.writeVarString("doc-1"); e.writeVarUint(2); e.writeVarUint(1); e.writeVarString("forbidden")
        #expect(try HocuspocusMessage.decode(e.data) == ("doc-1", .permissionDenied(reason: "forbidden")))

        // SyncReply (4) is read like Sync.
        e = Lib0Encoder()
        e.writeVarString("doc-1"); e.writeVarUint(4); e.writeVarUint(1); e.writeVarUint8Array(Data([1, 2, 3]))
        #expect(try HocuspocusMessage.decode(e.data) == ("doc-1", .syncStep2(update: Data([1, 2, 3]))))

        e = Lib0Encoder()
        e.writeVarString("doc-1"); e.writeVarUint(1); e.writeVarUint8Array(Data([9]))
        #expect(try HocuspocusMessage.decode(e.data) == ("doc-1", .ignored(type: 1)))
    }

    @Test func truncatedFrameThrows() {
        #expect(throws: Lib0Decoder.Failure.unexpectedEnd) {
            try HocuspocusMessage.decode(bytes("05646f632d310000ac02"))
        }
    }

    @Test func socketURLFollowsServerScheme() async {
        let secure = APIClient(baseURL: URL(string: "https://trackr.example.com")!, token: nil)
        #expect(await secure.collabSocketURL()?.absoluteString == "wss://trackr.example.com/collab")
        let local = APIClient(baseURL: URL(string: "http://127.0.0.1:5173")!, token: nil)
        #expect(await local.collabSocketURL()?.absoluteString == "ws://127.0.0.1:5173/collab")
    }
}
