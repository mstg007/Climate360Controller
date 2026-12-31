import Foundation

enum FuzionCodecError: LocalizedError {
    case malformedHex, invalidFrame, invalidCRC, invalidCommand
    var errorDescription: String? { String(describing: self) }
}

enum FuzionProtocolCodec {
    // A session UUID is read from Auth after BLE bonding. It is not a fixed password.
    static func validSession(_ value: Data) -> Bool {
        guard value.count == 16 else { return false }
        return value.contains(where: { $0 != 0 }) && value != Data(repeating: 0, count: 15) + Data([1])
    }
    static func hex(_ data: Data) -> String { data.map { String(format: "%02X", $0) }.joined(separator: " ") }
    static func data(hex: String) throws -> Data {
        let compact = hex.filter { !$0.isWhitespace }
        guard compact.count.isMultiple(of: 2), compact.allSatisfy({ $0.isHexDigit }) else { throw FuzionCodecError.malformedHex }
        return Data(stride(from: 0, to: compact.count, by: 2).map { index in
            let start = compact.index(compact.startIndex, offsetBy: index)
            return UInt8(compact[start..<compact.index(start, offsetBy: 2)], radix: 16)!
        })
    }
    static func crc32(_ bytes: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ ((crc & 1) == 1 ? 0xEDB8_8320 : 0) }
        }
        return crc ^ 0xFFFF_FFFF
    }
    static func frame(_ command: String) -> Data {
        var data = Data("fUzIoN".utf8)
        let payload = Data(command.utf8)
        appendLE(UInt32(payload.count + 14), to: &data)
        data.append(payload)
        appendLE(crc32(data), to: &data)
        return data
    }
    static func decode(_ frame: Data) throws -> String {
        guard frame.count >= 14, frame.prefix(6) == Data("fUzIoN".utf8),
              UInt32(frame.count) == readLE(frame, at: 6),
              let expected = readLE(frame, at: frame.count - 4) else { throw FuzionCodecError.invalidFrame }
        guard crc32(Data(frame.dropLast(4))) == expected else { throw FuzionCodecError.invalidCRC }
        return String(decoding: frame[10..<(frame.count - 4)], as: UTF8.self)
    }
    static func readLE(_ data: Data, at offset: Int) -> UInt32? {
        guard offset >= 0, data.count >= offset + 4 else { return nil }
        return (0..<4).reduce(UInt32(0)) { $0 | (UInt32(data[data.startIndex + offset + $1]) << (8 * $1)) }
    }
    private static func appendLE(_ value: UInt32, to data: inout Data) {
        for shift in stride(from: 0, to: 32, by: 8) { data.append(UInt8((value >> shift) & 0xFF)) }
    }
    static func command(_ key: String, _ args: [String]) throws -> String {
        guard key.count == 4, key.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }),
              args.allSatisfy({ !$0.contains("\n") && !$0.contains("\r") }) else { throw FuzionCodecError.invalidCommand }
        return key + " " + args.joined(separator: " ")
    }
}
