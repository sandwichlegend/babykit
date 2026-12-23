import Compression
import Foundation

public enum ZipError: Error, Equatable {
    case notAZip
    case unsupported(String)
    case corrupt(String)
}

/// The files in a zip archive, read through its central directory. Stored and deflated files only. ZIP64 sizes and
/// offsets are read from each entry's extra field.
public struct ZipArchive {
    public private(set) var files: [String: Data] = [:]

    public init(_ data: Data) throws {
        let bytes = [UInt8](data)
        guard let end = Self.endOfCentralDirectory(in: bytes) else { throw ZipError.notAZip }
        let count = Int(bytes.uint16(at: end + 10))
        guard var offset = Int(exactly: bytes.uint32(at: end + 16)) else { throw ZipError.corrupt("central directory") }
        for _ in 0..<count {
            guard offset + 46 <= bytes.count, bytes.uint32(at: offset) == 0x0201_4B50 else { throw ZipError.corrupt("central directory") }
            let method = bytes.uint16(at: offset + 10)
            let crc = bytes.uint32(at: offset + 16)
            let storedCompressedSize = bytes.uint32(at: offset + 20)
            let storedSize = bytes.uint32(at: offset + 24)
            let nameLength = Int(bytes.uint16(at: offset + 28))
            let extraLength = Int(bytes.uint16(at: offset + 30))
            let commentLength = Int(bytes.uint16(at: offset + 32))
            let storedLocalOffset = bytes.uint32(at: offset + 42)
            guard offset + 46 + nameLength + extraLength <= bytes.count else { throw ZipError.corrupt("file name") }
            let name = String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)
            let extra = (offset + 46 + nameLength)..<(offset + 46 + nameLength + extraLength)
            offset += 46 + nameLength + extraLength + commentLength

            if name.hasSuffix("/") { continue }
            // A 32-bit field of all ones defers to the ZIP64 extra field. Values are checked against `Int` because it is
            // 32 bits wide on some Apple Watch models.
            var zip64 = [UInt64]().makeIterator()
            if [storedSize, storedCompressedSize, storedLocalOffset].contains(.max) {
                zip64 = try Self.zip64Values(in: bytes, extra: extra, name: name).makeIterator()
            }
            func value(_ stored: UInt32) throws -> Int {
                let wide = stored == .max ? zip64.next() : UInt64(stored)
                guard let wide, let value = Int(exactly: wide) else { throw ZipError.corrupt(name) }
                return value
            }
            let size = try value(storedSize)
            let compressedSize = try value(storedCompressedSize)
            let localOffset = try value(storedLocalOffset)
            guard localOffset + 30 <= bytes.count, bytes.uint32(at: localOffset) == 0x0403_4B50 else { throw ZipError.corrupt(name) }
            let start = localOffset + 30 + Int(bytes.uint16(at: localOffset + 26)) + Int(bytes.uint16(at: localOffset + 28))
            guard start + compressedSize <= bytes.count else { throw ZipError.corrupt(name) }
            let stored = Array(bytes[start..<(start + compressedSize)])

            let contents: [UInt8] = switch method {
            case 0: stored
            case 8: try Deflate.inflate(stored, size: size)
            default: throw ZipError.unsupported("compression method \(method)")
            }
            guard contents.count == size, CRC32.checksum(contents) == crc else { throw ZipError.corrupt(name) }
            files[name] = Data(contents)
        }
    }

    /// The 8-byte values of the ZIP64 extra field (header ID 1), in the order the format lists them.
    private static func zip64Values(in bytes: [UInt8], extra: Range<Int>, name: String) throws -> [UInt64] {
        var at = extra.lowerBound
        while at + 4 <= extra.upperBound {
            let id = bytes.uint16(at: at), length = Int(bytes.uint16(at: at + 2))
            guard at + 4 + length <= extra.upperBound else { break }
            if id == 1 {
                return stride(from: at + 4, to: at + 4 + length - 7, by: 8).map {
                    UInt64(bytes.uint32(at: $0)) | UInt64(bytes.uint32(at: $0 + 4)) << 32
                }
            }
            at += 4 + length
        }
        throw ZipError.corrupt(name)
    }

    private static func endOfCentralDirectory(in bytes: [UInt8]) -> Int? {
        guard bytes.count >= 22 else { return nil }
        let lowest = max(0, bytes.count - 22 - 0xFFFF)
        return stride(from: bytes.count - 22, through: lowest, by: -1).first { bytes.uint32(at: $0) == 0x0605_4B50 }
    }

    /// A zip of `files`, deflated where that makes them smaller.
    public static func make(_ files: [(name: String, data: Data)], modified: Date = Date()) -> Data {
        var archive: [UInt8] = []
        var directory: [UInt8] = []
        let (time, date) = dosTimestamp(modified)
        for file in files {
            let contents = [UInt8](file.data)
            let (method, stored): (UInt16, [UInt8]) = if let deflated = Deflate.deflate(contents), deflated.count < contents.count {
                (8, deflated)
            } else {
                (0, contents)
            }
            let name = [UInt8](file.name.utf8)
            let crc = CRC32.checksum(contents)
            let offset = UInt32(archive.count)

            var shared: [UInt8] = []
            shared.append(uint16: 20)
            shared.append(uint16: 0x0800)
            shared.append(uint16: method)
            shared.append(uint16: time)
            shared.append(uint16: date)
            shared.append(uint32: crc)
            shared.append(uint32: UInt32(stored.count))
            shared.append(uint32: UInt32(contents.count))
            shared.append(uint16: UInt16(name.count))
            shared.append(uint16: 0)

            archive.append(uint32: 0x0403_4B50)
            archive += shared + name + stored

            directory.append(uint32: 0x0201_4B50)
            directory.append(uint16: 20)
            directory += shared
            directory.append(uint16: 0)
            directory.append(uint16: 0)
            directory.append(uint16: 0)
            directory.append(uint32: 0)
            directory.append(uint32: offset)
            directory += name
        }
        let directoryOffset = UInt32(archive.count)
        archive += directory
        archive.append(uint32: 0x0605_4B50)
        archive.append(uint16: 0)
        archive.append(uint16: 0)
        archive.append(uint16: UInt16(files.count))
        archive.append(uint16: UInt16(files.count))
        archive.append(uint32: UInt32(directory.count))
        archive.append(uint32: directoryOffset)
        archive.append(uint16: 0)
        return Data(archive)
    }

    private static func dosTimestamp(_ date: Date) -> (time: UInt16, date: UInt16) {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let time = (parts.hour ?? 0) << 11 | (parts.minute ?? 0) << 5 | (parts.second ?? 0) / 2
        let day = max(0, (parts.year ?? 1980) - 1980) << 9 | (parts.month ?? 1) << 5 | (parts.day ?? 1)
        return (UInt16(time), UInt16(day))
    }
}

/// Raw DEFLATE, which is what Compression's zlib algorithm reads and writes.
private enum Deflate {
    static func inflate(_ input: [UInt8], size: Int) throws -> [UInt8] {
        guard size > 0 else { return [] }
        var output = [UInt8](repeating: 0, count: size)
        let written = input.withUnsafeBufferPointer { source in
            compression_decode_buffer(&output, size, source.baseAddress!, input.count, nil, COMPRESSION_ZLIB)
        }
        guard written == size else { throw ZipError.corrupt("deflate stream") }
        return output
    }

    static func deflate(_ input: [UInt8]) -> [UInt8]? {
        guard !input.isEmpty else { return nil }
        let capacity = input.count + 1024
        var output = [UInt8](repeating: 0, count: capacity)
        let written = input.withUnsafeBufferPointer { source in
            compression_encode_buffer(&output, capacity, source.baseAddress!, input.count, nil, COMPRESSION_ZLIB)
        }
        return written == 0 ? nil : Array(output.prefix(written))
    }
}

private enum CRC32 {
    static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { crc, _ in crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 }
    }

    static func checksum(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(~UInt32(0)) { crc, byte in table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
    }
}

extension [UInt8] {
    fileprivate func uint16(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
    }

    fileprivate func uint32(at offset: Int) -> UInt32 {
        UInt32(uint16(at: offset)) | UInt32(uint16(at: offset + 2)) << 16
    }

    fileprivate mutating func append(uint16 value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    fileprivate mutating func append(uint32 value: UInt32) {
        append(uint16: UInt16(value & 0xFFFF))
        append(uint16: UInt16(value >> 16))
    }
}
