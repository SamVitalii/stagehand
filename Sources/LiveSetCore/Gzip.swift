import Foundation

/// Minimal gzip (RFC 1952) on top of Foundation's raw-deflate support. `.als` files are gzip-compressed XML.
public enum Gzip {
    public enum Error: Swift.Error, CustomStringConvertible {
        case notGzip, truncated, unsupportedMethod, checksumMismatch

        public var description: String {
            switch self {
            case .notGzip: return "not a gzip file (is this an .als file?)"
            case .truncated: return "gzip data is truncated"
            case .unsupportedMethod: return "gzip data uses an unsupported compression method"
            case .checksumMismatch: return "gzip checksum does not match; the file may be damaged"
            }
        }
    }

    public static func isGzip(_ data: Data) -> Bool {
        data.count >= 2 && data[data.startIndex] == 0x1f && data[data.startIndex + 1] == 0x8b
    }

    public static func decompress(_ data: Data) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count >= 18, bytes[0] == 0x1f, bytes[1] == 0x8b else { throw Error.notGzip }
        guard bytes[2] == 8 else { throw Error.unsupportedMethod }
        let flags = bytes[3]
        var offset = 10
        if flags & 0x04 != 0 {  // FEXTRA
            guard offset + 2 <= bytes.count else { throw Error.truncated }
            offset += 2 + Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
        }
        for flag in [UInt8(0x08), 0x10] where flags & flag != 0 {  // FNAME, FCOMMENT: zero-terminated
            while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x02 != 0 { offset += 2 }  // FHCRC
        guard offset < bytes.count - 8 else { throw Error.truncated }

        let deflated = Data(bytes[offset..<(bytes.count - 8)])
        let inflated = try (deflated as NSData).decompressed(using: .zlib) as Data
        let expectedCRC = readUInt32LE(bytes, bytes.count - 8)
        guard CRC32.checksum(inflated) == expectedCRC else { throw Error.checksumMismatch }
        return inflated
    }

    public static func compress(_ data: Data) throws -> Data {
        var out = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3])  // no flags, no mtime, OS = Unix
        out.append(try (data as NSData).compressed(using: .zlib) as Data)
        appendUInt32LE(&out, CRC32.checksum(data))
        appendUInt32LE(&out, UInt32(truncatingIfNeeded: data.count))
        return out
    }

    private static func readUInt32LE(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }

    private static func appendUInt32LE(_ data: inout Data, _ v: UInt32) {
        data.append(contentsOf: [UInt8(v & 0xff), UInt8(v >> 8 & 0xff), UInt8(v >> 16 & 0xff), UInt8(v >> 24 & 0xff)])
    }
}

enum CRC32 {
    static let table: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            for byte in buf { crc = table[Int((crc ^ UInt32(byte)) & 0xff)] ^ (crc >> 8) }
        }
        return crc ^ 0xFFFF_FFFF
    }
}
