//
//  lib0 binary coding — the wire format of Yjs and Hocuspocus. Only the
//  primitives the collab protocol uses: unsigned/signed varints, length-
//  prefixed byte arrays and UTF-8 strings.
//

import Foundation

struct Lib0Encoder {
    private(set) var data = Data()

    mutating func writeVarUint(_ value: UInt) {
        var v = value
        while v > 0x7F {
            data.append(UInt8(0x80 | (v & 0x7F)))
            v >>= 7
        }
        data.append(UInt8(v))
    }

    mutating func writeVarUint8Array(_ bytes: Data) {
        writeVarUint(UInt(bytes.count))
        data.append(bytes)
    }

    mutating func writeVarString(_ string: String) {
        writeVarUint8Array(Data(string.utf8))
    }
}

struct Lib0Decoder {
    enum Failure: Error, Equatable { case unexpectedEnd, invalidString }

    private let data: Data
    private var offset: Data.Index

    init(_ data: Data) {
        self.data = data
        offset = data.startIndex
    }

    var isAtEnd: Bool { offset >= data.endIndex }

    mutating func readUInt8() throws -> UInt8 {
        guard offset < data.endIndex else { throw Failure.unexpectedEnd }
        defer { offset += 1 }
        return data[offset]
    }

    mutating func readVarUint() throws -> UInt {
        var result: UInt = 0
        var shift: UInt = 0
        while true {
            let byte = try readUInt8()
            result |= UInt(byte & 0x7F) << shift
            if byte < 0x80 { return result }
            shift += 7
        }
    }

    /// lib0 signed varint: first byte carries continuation (0x80), sign (0x40)
    /// and 6 data bits; following bytes 7 data bits each.
    mutating func readVarInt() throws -> Int {
        var byte = try readUInt8()
        var magnitude = Int(byte & 0x3F)
        let negative = byte & 0x40 != 0
        var shift = 6
        while byte & 0x80 != 0 {
            byte = try readUInt8()
            magnitude |= Int(byte & 0x7F) << shift
            shift += 7
        }
        return negative ? -magnitude : magnitude
    }

    mutating func readVarUint8Array() throws -> Data {
        let count = Int(try readVarUint())
        guard data.distance(from: offset, to: data.endIndex) >= count else { throw Failure.unexpectedEnd }
        defer { offset += count }
        return data.subdata(in: offset..<(offset + count))
    }

    mutating func readVarString() throws -> String {
        guard let s = String(data: try readVarUint8Array(), encoding: .utf8) else { throw Failure.invalidString }
        return s
    }
}
