import Foundation
import Testing
@testable import ApexBLECore

@Suite("CRC16 Checksum Verification")
struct CRC16Tests {
    @Test("Matches canonical CCITT-FALSE check vector 0x29B1 for ASCII 123456789")
    func canonicalCCITTVector() {
        let payload = Data("123456789".utf8)
        let crc = CRC16.ccittFalse(payload)
        #expect(crc == 0x29B1)
    }

    @Test("Matches canonical MODBUS check vector 0x4B37 for ASCII 123456789")
    func canonicalModbusVector() {
        let payload = Data("123456789".utf8)
        let crc = CRC16.modbus(payload)
        #expect(crc == 0x4B37)
    }

    @Test("Detects single-bit corruption in verified telemetry frames")
    func frameVerificationDetectsCorruption() {
        var frame = TelemetryPacketCodec.encode(
            sequence: 42,
            accelX_g: 1.024,
            accelY_g: -0.012,
            accelZ_g: 0.981,
            temperatureCelsius: 36.4,
            batteryPercent: 94,
            sampleRateHz: 100
        )

        let valid = CRC16.verifyCCITTFrame(frame, endianness: .little)
        #expect(valid.isValid == true)
        #expect(valid.expected == valid.actual)

        // Flip 1 bit in payload
        frame[5] ^= 0x01
        let corrupted = CRC16.verifyCCITTFrame(frame, endianness: .little)
        #expect(corrupted.isValid == false)
        #expect(corrupted.expected != corrupted.actual)
    }
}
