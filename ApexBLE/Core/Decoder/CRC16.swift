import Foundation

/// High-speed table-driven CRC-16 verifier supporting CCITT-FALSE and MODBUS polynomials.
public enum CRC16: Sendable {
    /// Precomputed 256-entry lookup table for CRC-16/CCITT-FALSE (Poly `0x1021`, Init `0xFFFF`).
    private static let ccittTable: [UInt16] = {
        var table = [UInt16](repeating: 0, count: 256)
        for index in 0..<256 {
            var crc = UInt16(index) << 8
            for _ in 0..<8 {
                if (crc & 0x8000) != 0 {
                    crc = (crc << 1) ^ 0x1021
                } else {
                    crc <<= 1
                }
            }
            table[index] = crc
        }
        return table
    }()

    /// Computes CRC-16/CCITT-FALSE (Poly `0x1021`, Init `0xFFFF`, RefIn=false, RefOut=false, XorOut=`0x0000`).
    /// Standard check value: `"123456789"` -> `0x29B1`.
    public static func ccittFalse(_ data: Data) -> UInt16 {
        data.withUnsafeBytes { raw in
            var crc: UInt16 = 0xFFFF
            for byte in raw {
                let tableIndex = Int((crc >> 8) ^ UInt16(byte)) & 0xFF
                crc = (crc << 8) ^ ccittTable[tableIndex]
            }
            return crc
        }
    }

    /// Computes CRC-16/MODBUS (Poly `0x8005` / reflected `0xA001`, Init `0xFFFF`).
    public static func modbus(_ data: Data) -> UInt16 {
        data.withUnsafeBytes { raw in
            var crc: UInt16 = 0xFFFF
            for byte in raw {
                crc ^= UInt16(byte)
                for _ in 0..<8 {
                    if (crc & 0x0001) != 0 {
                        crc = (crc >> 1) ^ 0xA001
                    } else {
                        crc >>= 1
                    }
                }
            }
            return crc
        }
    }

    /// Verifies a binary frame whose final two bytes carry a CRC-16/CCITT-FALSE checksum.
    public static func verifyCCITTFrame(
        _ frame: Data,
        endianness: BinaryByteReader.Endianness = .little
    ) -> (isValid: Bool, expected: UInt16, actual: UInt16) {
        guard frame.count >= 3 else {
            return (false, 0, 0)
        }
        let payloadEnd = frame.index(frame.endIndex, offsetBy: -2)
        let payload = frame[frame.startIndex..<payloadEnd]
        let computed = ccittFalse(Data(payload))

        let trailing = frame[payloadEnd..<frame.endIndex].withUnsafeBytes {
            $0.loadUnaligned(as: UInt16.self)
        }
        let actual = endianness == .little ? UInt16(littleEndian: trailing) : UInt16(bigEndian: trailing)
        return (computed == actual, computed, actual)
    }
}
