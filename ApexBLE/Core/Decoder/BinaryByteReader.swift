import Foundation

/// Zero-copy, alignment-safe cursor over raw binary BLE payload buffers.
///
/// Uses `UnsafeRawBufferPointer.loadUnaligned(as:)` so packed multi-byte integers
/// and IEEE-754 floats at arbitrary byte offsets never trap on ARM64 alignment faults.
public struct BinaryByteReader: Sendable {
    public enum Endianness: Sendable {
        case big
        case little
    }

    public enum ByteReaderError: Error, Sendable, Equatable {
        case outOfBounds(requested: Int, remaining: Int)
        case invalidBitRange(bitOffset: Int, bitWidth: Int)
        case invalidSyncPreamble(expected: UInt16, actual: UInt16)
        case invalidChecksum(expected: UInt16, actual: UInt16)
    }

    private let data: Data
    public private(set) var offset: Int = 0

    public init(data: Data) {
        self.data = data
    }

    public var totalBytes: Int {
        data.count
    }

    public var bytesRemaining: Int {
        max(0, data.count - offset)
    }

    public mutating func seek(to newOffset: Int) throws {
        guard newOffset >= 0 && newOffset <= data.count else {
            throw ByteReaderError.outOfBounds(requested: newOffset, remaining: data.count)
        }
        offset = newOffset
    }

    public mutating func skip(_ count: Int) throws {
        guard count >= 0, offset + count <= data.count else {
            throw ByteReaderError.outOfBounds(requested: count, remaining: bytesRemaining)
        }
        offset += count
    }

    public mutating func readUInt8() throws -> UInt8 {
        guard offset + 1 <= data.count else {
            throw ByteReaderError.outOfBounds(requested: 1, remaining: bytesRemaining)
        }
        let value = data[data.startIndex + offset]
        offset += 1
        return value
    }

    public mutating func readInt8() throws -> Int8 {
        Int8(bitPattern: try readUInt8())
    }

    public mutating func readUInt16(endianness: Endianness = .little) throws -> UInt16 {
        let raw = try loadUnaligned(UInt16.self, byteCount: 2)
        return endianness == .little ? UInt16(littleEndian: raw) : UInt16(bigEndian: raw)
    }

    public mutating func readInt16(endianness: Endianness = .little) throws -> Int16 {
        Int16(bitPattern: try readUInt16(endianness: endianness))
    }

    public mutating func readUInt32(endianness: Endianness = .little) throws -> UInt32 {
        let raw = try loadUnaligned(UInt32.self, byteCount: 4)
        return endianness == .little ? UInt32(littleEndian: raw) : UInt32(bigEndian: raw)
    }

    public mutating func readInt32(endianness: Endianness = .little) throws -> Int32 {
        Int32(bitPattern: try readUInt32(endianness: endianness))
    }

    public mutating func readFloat32(endianness: Endianness = .little) throws -> Float32 {
        let orderedBits = try readUInt32(endianness: endianness)
        return Float32(bitPattern: orderedBits)
    }

    public mutating func readFloat64(endianness: Endianness = .little) throws -> Float64 {
        let raw = try loadUnaligned(UInt64.self, byteCount: 8)
        let orderedBits = endianness == .little ? UInt64(littleEndian: raw) : UInt64(bigEndian: raw)
        return Float64(bitPattern: orderedBits)
    }

    public mutating func readBytes(_ count: Int) throws -> Data {
        guard count >= 0, offset + count <= data.count else {
            throw ByteReaderError.outOfBounds(requested: count, remaining: bytesRemaining)
        }
        let start = data.startIndex + offset
        let slice = data[start..<(start + count)]
        offset += count
        return slice
    }

    /// Extracts an arbitrary bitfield (`1...8` bits) from a byte at `byteOffset` without mutating the read cursor.
    public func extractBits(byteOffset: Int, bitOffset: Int, bitWidth: Int) throws -> UInt8 {
        guard byteOffset >= 0, byteOffset < data.count else {
            throw ByteReaderError.outOfBounds(requested: 1, remaining: max(0, data.count - byteOffset))
        }
        guard bitOffset >= 0, bitWidth >= 1, bitOffset + bitWidth <= 8 else {
            throw ByteReaderError.invalidBitRange(bitOffset: bitOffset, bitWidth: bitWidth)
        }
        let byte = data[data.startIndex + byteOffset]
        let mask: UInt8 = bitWidth == 8 ? 0xFF : UInt8((1 << bitWidth) - 1)
        return (byte >> bitOffset) & mask
    }

    private mutating func loadUnaligned<T>(_ type: T.Type, byteCount: Int) throws -> T {
        guard offset + byteCount <= data.count else {
            throw ByteReaderError.outOfBounds(requested: byteCount, remaining: bytesRemaining)
        }
        let start = data.startIndex + offset
        let value = data[start..<(start + byteCount)].withUnsafeBytes { rawBuffer in
            rawBuffer.loadUnaligned(as: T.self)
        }
        offset += byteCount
        return value
    }
}
