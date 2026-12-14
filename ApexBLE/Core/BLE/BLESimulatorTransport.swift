import Foundation

/// Deterministic industrial BLE peripheral emulator enabling full-stack 50Hz–200Hz
/// telemetry, GATT exploration, register writes, L2CAP streaming, and packet-loss testing
/// on iOS Simulator or offline verification environments.
public actor BLESimulatorTransport {
    public struct FaultInjectionProfile: Sendable, Equatable {
        public var packetDropProbability: Double
        public var corruptCRCProbability: Double

        public init(packetDropProbability: Double = 0.0, corruptCRCProbability: Double = 0.0) {
            self.packetDropProbability = min(max(packetDropProbability, 0.0), 0.5)
            self.corruptCRCProbability = min(max(corruptCRCProbability, 0.0), 0.5)
        }
    }

    private let catalog: [DiscoveredPeripheral] = [
        DiscoveredPeripheral(
            id: UUID(uuidString: "A1000001-0001-4000-8000-000000000001")!,
            name: "APEX-SENSOR-X1",
            rssi: -48,
            serviceUUIDs: ["180D", "180F", "FFE0"],
            isConnectable: true,
            mtuEstimate: 247,
            l2capSupported: true,
            hardwareProfile: "STM32WB55 + Bosch BMI270 IMU"
        ),
        DiscoveredPeripheral(
            id: UUID(uuidString: "A1000001-0001-4000-8000-000000000002")!,
            name: "Nordic_UART_09A",
            rssi: -62,
            serviceUUIDs: ["6E400001-B5A3-F393-E0A9-E50E24DCCA9E", "180F"],
            isConnectable: true,
            mtuEstimate: 512,
            l2capSupported: true,
            hardwareProfile: "nRF5340 Dual-Core CoC"
        ),
        DiscoveredPeripheral(
            id: UUID(uuidString: "A1000001-0001-4000-8000-000000000003")!,
            name: "InvenSense_IMU_RAW",
            rssi: -74,
            serviceUUIDs: ["FFE0", "180D"],
            isConnectable: true,
            mtuEstimate: 185,
            l2capSupported: false,
            hardwareProfile: "ESP32-S3 + ICM-42688-P"
        ),
        DiscoveredPeripheral(
            id: UUID(uuidString: "A1000001-0001-4000-8000-000000000004")!,
            name: "Medical_Patch_BLE",
            rssi: -83,
            serviceUUIDs: ["180D", "180F"],
            isConnectable: true,
            mtuEstimate: 128,
            l2capSupported: false,
            hardwareProfile: "nRF52840 Clinical Biopotential"
        )
    ]

    private var activePeripheral: DiscoveredPeripheral?
    private var services: [GATTServiceModel] = []
    private var scanTask: Task<Void, Never>?
    private var streamTask: Task<Void, Never>?
    private var sampleRateHz: Int = 100
    private var batteryPercent: Int = 94
    private var sequenceCounter: UInt8 = 0
    private var phaseRadians: Double = 0.0
    private var l2capActive: Bool = true
    private var faultProfile = FaultInjectionProfile()

    public init() {}

    public func setFaultInjection(_ profile: FaultInjectionProfile) {
        self.faultProfile = profile
    }

    public func currentFaultInjection() -> FaultInjectionProfile {
        faultProfile
    }

    public func startScan(onDiscover: @escaping @Sendable (DiscoveredPeripheral) async -> Void) {
        scanTask?.cancel()
        scanTask = Task {
            for (idx, item) in catalog.enumerated() {
                guard !Task.isCancelled else { return }
                let jitter = (idx % 2 == 0) ? 1 : -1
                let refreshed = DiscoveredPeripheral(
                    id: item.id,
                    name: item.name,
                    rssi: item.rssi + jitter,
                    serviceUUIDs: item.serviceUUIDs,
                    isConnectable: item.isConnectable,
                    mtuEstimate: item.mtuEstimate,
                    l2capSupported: item.l2capSupported,
                    hardwareProfile: item.hardwareProfile,
                    timestamp: Date()
                )
                await onDiscover(refreshed)
                try? await Task.sleep(for: .milliseconds(90))
            }

            // Periodic RSSI beacon updates while scanning
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1200))
                guard !Task.isCancelled else { return }
                for item in catalog {
                    let delta = Int.random(in: -3...3)
                    let refreshed = DiscoveredPeripheral(
                        id: item.id,
                        name: item.name,
                        rssi: min(-35, max(-96, item.rssi + delta)),
                        serviceUUIDs: item.serviceUUIDs,
                        isConnectable: item.isConnectable,
                        mtuEstimate: item.mtuEstimate,
                        l2capSupported: item.l2capSupported,
                        hardwareProfile: item.hardwareProfile,
                        timestamp: Date()
                    )
                    await onDiscover(refreshed)
                }
            }
        }
    }

    public func stopScan() {
        scanTask?.cancel()
        scanTask = nil
    }

    public func connect(to peripheralID: UUID) -> (peripheral: DiscoveredPeripheral, services: [GATTServiceModel], metrics: BLELinkMetrics)? {
        guard let match = catalog.first(where: { $0.id == peripheralID }) ?? catalog.first else {
            return nil
        }
        activePeripheral = match
        l2capActive = match.l2capSupported
        services = buildGATTree(for: match)

        let metrics = BLELinkMetrics(
            peripheralID: match.id,
            peripheralName: match.name,
            rssi: match.rssi,
            negotiatedMTU: match.mtuEstimate,
            l2capPSM: match.l2capSupported ? 0x0084 : nil,
            l2capActive: match.l2capSupported,
            connectionIntervalMs: match.l2capSupported ? 7.5 : 15.0,
            targetSampleRateHz: sampleRateHz
        )
        return (match, services, metrics)
    }

    public func disconnect() {
        streamTask?.cancel()
        streamTask = nil
        activePeripheral = nil
        services = []
    }

    public func currentServices() -> [GATTServiceModel] {
        services
    }

    public func readCharacteristic(uuid: String) -> Data? {
        let normalized = uuid.uppercased()
        switch normalized {
        case ApexGATTUUID.batteryLevelChar:
            return Data([UInt8(clamping: batteryPercent)])
        case ApexGATTUUID.configRegisterChar:
            let code: UInt8 = sampleRateHz >= 200 ? 0x02 : (sampleRateHz <= 50 ? 0x00 : 0x01)
            return Data([code, l2capActive ? 0x01 : 0x00])
        case ApexGATTUUID.heartAndMotionChar, ApexGATTUUID.sensorStreamChar:
            return generateNextFrame(forceNoDrop: true)
        default:
            return Data([0x01, 0x00])
        }
    }

    public func writeCharacteristic(uuid: String, data: Data) -> (updatedServices: [GATTServiceModel], newSampleRateHz: Int?, l2capEnabled: Bool?) {
        let normalized = uuid.uppercased()
        var newRate: Int?
        var newL2CAP: Bool?

        if normalized == ApexGATTUUID.configRegisterChar, let firstByte = data.first {
            switch firstByte {
            case 0x00: sampleRateHz = 50
            case 0x02: sampleRateHz = 200
            default: sampleRateHz = 100
            }
            if data.count >= 2 {
                l2capActive = data[1] != 0
                newL2CAP = l2capActive
            }
            newRate = sampleRateHz
        }

        for sIdx in services.indices {
            for cIdx in services[sIdx].characteristics.indices {
                if services[sIdx].characteristics[cIdx].uuid.uppercased() == normalized {
                    services[sIdx].characteristics[cIdx].lastValue = data
                    services[sIdx].characteristics[cIdx].lastUpdated = Date()
                }
            }
        }
        return (services, newRate, newL2CAP)
    }

    public func setNotify(uuid: String, enabled: Bool) -> [GATTServiceModel] {
        let normalized = uuid.uppercased()
        for sIdx in services.indices {
            for cIdx in services[sIdx].characteristics.indices {
                if services[sIdx].characteristics[cIdx].uuid.uppercased() == normalized {
                    services[sIdx].characteristics[cIdx].isNotifying = enabled
                }
            }
        }
        return services
    }

    public func startTelemetryStream(
        onPacket: @escaping @Sendable (CapturedPacket, Int) async -> Void
    ) {
        streamTask?.cancel()
        guard let peripheral = activePeripheral else { return }
        let peripheralID = peripheral.id
        let baseRSSI = peripheral.rssi

        streamTask = Task {
            var tick = 0
            while !Task.isCancelled {
                let rate = sampleRateHz
                let intervalNs = UInt64(1_000_000_000 / max(10, rate))
                try? await Task.sleep(nanoseconds: intervalNs)
                guard !Task.isCancelled else { return }

                tick += 1
                // Periodically drain 1% battery on long runs for realism
                if tick % 2500 == 0 && batteryPercent > 15 {
                    batteryPercent -= 1
                }

                // Deterministic/configurable packet drop injection
                if faultProfile.packetDropProbability > 0,
                   Double.random(in: 0..<1) < faultProfile.packetDropProbability {
                    sequenceCounter &+= 1 // skip sequence number to simulate air-interface drop
                    continue
                }

                if let payload = generateNextFrame(forceNoDrop: false) {
                    let direction: PacketDirection = l2capActive && (tick % 4 == 0) ? .inboundL2CAP : .inboundNotify
                    let targetChar = (tick % 3 == 0) ? ApexGATTUUID.heartAndMotionChar : ApexGATTUUID.sensorStreamChar
                    let packet = CapturedPacket(
                        timestamp: Date(),
                        peripheralID: peripheralID,
                        characteristicUUID: targetChar,
                        direction: direction,
                        payload: payload
                    )
                    let rssiJitter = min(-35, max(-95, baseRSSI + Int.random(in: -2...2)))
                    await onPacket(packet, rssiJitter)
                }
            }
        }
    }

    public func stopTelemetryStream() {
        streamTask?.cancel()
        streamTask = nil
    }

    private func generateNextFrame(forceNoDrop: Bool) -> Data? {
        sequenceCounter &+= 1
        phaseRadians += 0.14

        // Synthetic 3-axis industrial vibration + gravity vector
        let ax = sin(phaseRadians) * 0.85 + cos(phaseRadians * 2.7) * 0.22
        let ay = cos(phaseRadians * 0.9) * 0.45 + sin(phaseRadians * 3.1) * 0.12
        let az = 0.98 + sin(phaseRadians * 0.4) * 0.08
        let temp = 36.2 + sin(phaseRadians * 0.05) * 0.45

        var frame = TelemetryPacketCodec.encode(
            sequence: sequenceCounter,
            isL2CAPActive: l2capActive,
            isIMUCalibrated: true,
            powerMode: sampleRateHz >= 200 ? .highPerformance : .nominal,
            accelX_g: ax,
            accelY_g: ay,
            accelZ_g: az,
            temperatureCelsius: temp,
            batteryPercent: batteryPercent,
            sampleRateHz: sampleRateHz
        )

        if !forceNoDrop && faultProfile.corruptCRCProbability > 0,
           Double.random(in: 0..<1) < faultProfile.corruptCRCProbability,
           frame.count >= 16 {
            frame[14] ^= 0xFF
        }

        return frame
    }

    private func buildGATTree(for peripheral: DiscoveredPeripheral) -> [GATTServiceModel] {
        let batteryChar = GATTCharacteristicModel(
            uuid: ApexGATTUUID.batteryLevelChar,
            serviceUUID: ApexGATTUUID.batteryService,
            name: ApexGATTUUID.friendlyCharacteristicName(for: ApexGATTUUID.batteryLevelChar),
            properties: [.read, .notify],
            isNotifying: true,
            lastValue: Data([UInt8(clamping: batteryPercent)]),
            lastUpdated: Date(),
            descriptors: [
                GATTDescriptorModel(uuid: ApexGATTUUID.cccdDescriptor, name: "Client Characteristic Configuration", valueDescription: "0x0001 (Notify Enabled)")
            ]
        )

        let hrmChar = GATTCharacteristicModel(
            uuid: ApexGATTUUID.heartAndMotionChar,
            serviceUUID: ApexGATTUUID.heartAndMotionService,
            name: ApexGATTUUID.friendlyCharacteristicName(for: ApexGATTUUID.heartAndMotionChar),
            properties: [.notify],
            isNotifying: true,
            lastValue: nil,
            lastUpdated: Date(),
            descriptors: [
                GATTDescriptorModel(uuid: ApexGATTUUID.cccdDescriptor, name: "Client Characteristic Configuration", valueDescription: "0x0001 (Notify Enabled)")
            ]
        )

        let fifoChar = GATTCharacteristicModel(
            uuid: ApexGATTUUID.sensorStreamChar,
            serviceUUID: ApexGATTUUID.telemetryService,
            name: ApexGATTUUID.friendlyCharacteristicName(for: ApexGATTUUID.sensorStreamChar),
            properties: [.notify, .writeWithoutResponse],
            isNotifying: true,
            lastValue: nil,
            lastUpdated: Date(),
            descriptors: [
                GATTDescriptorModel(uuid: ApexGATTUUID.cccdDescriptor, name: "Client Characteristic Configuration", valueDescription: "0x0001 (Notify Enabled)")
            ]
        )

        let configChar = GATTCharacteristicModel(
            uuid: ApexGATTUUID.configRegisterChar,
            serviceUUID: ApexGATTUUID.telemetryService,
            name: ApexGATTUUID.friendlyCharacteristicName(for: ApexGATTUUID.configRegisterChar),
            properties: [.read, .write],
            isNotifying: false,
            lastValue: Data([0x01, peripheral.l2capSupported ? 0x01 : 0x00]),
            lastUpdated: Date(),
            descriptors: []
        )

        let l2capChar = GATTCharacteristicModel(
            uuid: ApexGATTUUID.l2capControlChar,
            serviceUUID: ApexGATTUUID.telemetryService,
            name: ApexGATTUUID.friendlyCharacteristicName(for: ApexGATTUUID.l2capControlChar),
            properties: [.read, .write],
            isNotifying: false,
            lastValue: peripheral.l2capSupported ? Data([0x84, 0x00]) : Data([0x00, 0x00]),
            lastUpdated: Date(),
            descriptors: []
        )

        return [
            GATTServiceModel(
                uuid: ApexGATTUUID.batteryService,
                name: ApexGATTUUID.friendlyServiceName(for: ApexGATTUUID.batteryService),
                characteristics: [batteryChar]
            ),
            GATTServiceModel(
                uuid: ApexGATTUUID.heartAndMotionService,
                name: ApexGATTUUID.friendlyServiceName(for: ApexGATTUUID.heartAndMotionService),
                characteristics: [hrmChar]
            ),
            GATTServiceModel(
                uuid: ApexGATTUUID.telemetryService,
                name: ApexGATTUUID.friendlyServiceName(for: ApexGATTUUID.telemetryService),
                characteristics: [fifoChar, configChar, l2capChar]
            )
        ]
    }
}
