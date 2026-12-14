import Foundation
import Testing
@testable import ApexBLECore

@Suite("TelemetryPacket Codec & PCAP Export")
struct TelemetryPacketAndPCAPTests {
    @Test("Round-trips 16-byte ApexWire v1 industrial telemetry frame")
    func telemetryRoundTrip() throws {
        let raw = TelemetryPacketCodec.encode(
            sequence: 199,
            isL2CAPActive: true,
            isIMUCalibrated: true,
            powerMode: .highPerformance,
            accelX_g: 1.024,
            accelY_g: -0.512,
            accelZ_g: 0.981,
            temperatureCelsius: 36.45,
            batteryPercent: 94,
            sampleRateHz: 200
        )

        #expect(raw.count == TelemetryPacket.wireByteCount)

        let decoded = try TelemetryPacketCodec.decode(raw, requireValidCRC: true)
        #expect(decoded.sequence == 199)
        #expect(decoded.isL2CAPActive == true)
        #expect(decoded.isIMUCalibrated == true)
        #expect(decoded.powerMode == .highPerformance)
        #expect(abs(decoded.accelX_g - 1.024) < 0.002)
        #expect(abs(decoded.accelY_g - (-0.512)) < 0.002)
        #expect(abs(decoded.accelZ_g - 0.981) < 0.002)
        #expect(abs(decoded.temperatureCelsius - 36.45) < 0.02)
        #expect(decoded.batteryPercent == 94)
        #expect(decoded.sampleRateHz == 200)
        #expect(decoded.isCRCValid == true)
    }

    @Test("Computes exact wrapping sequence packet-drop percentage")
    func sequenceDropCalculation() {
        // 253, 254, 255, 0, (1 dropped), 2, 3 -> expected 7, received 6, dropped 1
        let stats = TelemetryPacketCodec.calculateSequenceLoss(sequences: [253, 254, 255, 0, 2, 3])
        #expect(stats.expected == 7)
        #expect(stats.received == 6)
        #expect(stats.dropped == 1)
        #expect(stats.dropRatePercent > 14.0 && stats.dropRatePercent < 14.5)
    }

    @Test("Serializes valid libpcap global header and packet records")
    func pcapSerialization() throws {
        let payload = TelemetryPacketCodec.encode(
            sequence: 1,
            accelX_g: 0.1,
            accelY_g: 0.2,
            accelZ_g: 0.98,
            temperatureCelsius: 35.0,
            batteryPercent: 90
        )
        let packet = CapturedPacket(
            timestamp: Date(timeIntervalSince1970: 1_700_000_000.25),
            peripheralID: UUID(),
            characteristicUUID: ApexGATTUUID.sensorStreamChar,
            direction: .inboundNotify,
            payload: payload
        )

        let pcap = PCAPExporter.serialize(packets: [packet])
        var reader = BinaryByteReader(data: pcap)
        let magic = try reader.readUInt32(endianness: .little)
        let major = try reader.readUInt16(endianness: .little)
        let minor = try reader.readUInt16(endianness: .little)
        _ = try reader.readInt32(endianness: .little)
        _ = try reader.readUInt32(endianness: .little)
        let snaplen = try reader.readUInt32(endianness: .little)
        let linkType = try reader.readUInt32(endianness: .little)

        #expect(magic == PCAPExporter.magicNumber)
        #expect(major == 2)
        #expect(minor == 4)
        #expect(snaplen == 65535)
        #expect(linkType == PCAPExporter.linkTypeUser0)
        // 24B global header + 16B packet header + 4B Apex tag + 16B payload = 60B
        #expect(pcap.count == 60)
    }
}
