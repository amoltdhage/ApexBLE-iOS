import Foundation
import Testing
@testable import ApexBLECore

@Suite("BinaryByteReader Zero-Copy Unpacker")
struct BinaryByteReaderTests {
    @Test("Reads UInt8, Int8, UInt16, Int16, UInt32, and Float32 across little and big endian")
    func multiWidthAndEndiannessReads() throws {
        var bytes = Data()
        bytes.append(0xAB)                                  // UInt8
        bytes.append(0xFE)                                  // Int8 (-2)
        bytes.append(contentsOf: [0x34, 0x12])              // UInt16 LE = 0x1234
        bytes.append(contentsOf: [0x56, 0x78])              // UInt16 BE = 0x5678
        bytes.append(contentsOf: [0x18, 0xFC])              // Int16 LE = -1000
        bytes.append(contentsOf: [0x01, 0x02, 0x03, 0x04])  // UInt32 BE = 0x01020304

        var floatBits = Float32(3.5).bitPattern.littleEndian
        withUnsafeBytes(of: &floatBits) { bytes.append(contentsOf: $0) }

        var reader = BinaryByteReader(data: bytes)
        #expect(reader.totalBytes == 16)
        #expect(try reader.readUInt8() == 0xAB)
        #expect(try reader.readInt8() == -2)
        #expect(try reader.readUInt16(endianness: .little) == 0x1234)
        #expect(try reader.readUInt16(endianness: .big) == 0x5678)
        #expect(try reader.readInt16(endianness: .little) == -1000)
        #expect(try reader.readUInt32(endianness: .big) == 0x01020304)
        #expect(try reader.readFloat32(endianness: .little) == 3.5)
        #expect(reader.bytesRemaining == 0)
    }

    @Test("Extracts arbitrary bitmasks without mutating cursor")
    func bitfieldExtraction() throws {
        // 0b1101_0110 = 0xD6:
        // bit 0 = 0, bit 1 = 1, bits 2..3 = 0b01 (1), bits 4..7 = 0b1101 (13)
        let data = Data([0xD6, 0xAA])
        let reader = BinaryByteReader(data: data)

        #expect(try reader.extractBits(byteOffset: 0, bitOffset: 0, bitWidth: 1) == 0)
        #expect(try reader.extractBits(byteOffset: 0, bitOffset: 1, bitWidth: 1) == 1)
        #expect(try reader.extractBits(byteOffset: 0, bitOffset: 2, bitWidth: 2) == 1)
        #expect(try reader.extractBits(byteOffset: 0, bitOffset: 4, bitWidth: 4) == 0b1101)
        #expect(reader.offset == 0)
    }

    @Test("Throws outOfBounds when reading past buffer end")
    func outOfBoundsError() throws {
        var reader = BinaryByteReader(data: Data([0x01, 0x02]))
        _ = try reader.readUInt16(endianness: .little)
        #expect(throws: BinaryByteReader.ByteReaderError.outOfBounds(requested: 1, remaining: 0)) {
            _ = try reader.readUInt8()
        }
    }
}
