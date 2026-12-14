import Foundation
import Testing
@testable import ApexBLECore

@Suite("BLECentralActor & Simulator Pipeline")
struct BLESimulatorAndActorTests {
    @Test("Scans, connects, discovers GATT tree, streams valid packets, and updates sample rate register")
    func endToEndActorSimulatorFlow() async throws {
        let suiteName = "com.apexble.tests.\(UUID().uuidString)"
        let store = BLEStateRestorationStore(suiteName: suiteName)
        let actor = BLECentralActor(defaultMode: .simulator, ringBufferCapacity: 128, restorationStore: store)

        await actor.startEngine()
        let discoveryStream = await actor.discoveryStream()
        await actor.startScan()

        var firstPeripheral: DiscoveredPeripheral?
        for await item in discoveryStream {
            firstPeripheral = item
            break
        }
        let target = try #require(firstPeripheral)

        let packetStream = await actor.packetStream()
        await actor.connect(to: target.id, fallbackName: target.name)

        // Write register 0xFFE2 to switch to 200Hz sampling (byte0 = 0x02, byte1 = 0x01 L2CAP on)
        await actor.writeCharacteristic(uuid: ApexGATTUUID.configRegisterChar, data: Data([0x02, 0x01]))
        let metrics = await actor.currentSnapshotMetrics()
        #expect(metrics.targetSampleRateHz == 200)
        #expect(metrics.l2capActive == true)

        var receivedTelemetryCount = 0
        for await packet in packetStream {
            if packet.payload.count == TelemetryPacket.wireByteCount {
                let decoded = try TelemetryPacketCodec.decode(packet.payload, requireValidCRC: true)
                #expect(decoded.isCRCValid == true)
                receivedTelemetryCount += 1
                if receivedTelemetryCount >= 5 {
                    break
                }
            }
        }

        #expect(receivedTelemetryCount == 5)
        #expect(actor.packetRingBuffer.currentCount >= 5)

        let restoration = await actor.triggerStateRestorationCheck()
        #expect(restoration.restorationCount == 1)
        #expect(restoration.lastPeripheralID == target.id)

        await actor.disconnect()
        await store.clear()
    }
}
