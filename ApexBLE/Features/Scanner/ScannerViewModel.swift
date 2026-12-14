import ApexBLECore
import Foundation
import Observation

/// Manages BLE peripheral discovery, active link telemetry, transport switching,
/// and CoreBluetooth state restoration diagnostics.
@Observable
@MainActor
public final class ScannerViewModel {
    public private(set) var connectionState: BLEConnectionState = .idle
    public private(set) var transportMode: BLETransportMode = .simulator
    public private(set) var discoveredPeripherals: [DiscoveredPeripheral] = []
    public private(set) var services: [GATTServiceModel] = []
    public private(set) var linkMetrics = BLELinkMetrics()
    public private(set) var restorationSnapshot = BLERestorationSnapshot()

    public var packetDropInjectionPercent: Double = 0.0
    public var crcFaultInjectionPercent: Double = 0.0

    private let bleActor: BLECentralActor
    private let telemetryVM: TelemetryPipelineViewModel
    private let liveActivityManager: LiveActivityManager
    private var observerTasks: [Task<Void, Never>] = []

    public init(
        bleActor: BLECentralActor,
        telemetryVM: TelemetryPipelineViewModel,
        liveActivityManager: LiveActivityManager
    ) {
        self.bleActor = bleActor
        self.telemetryVM = telemetryVM
        self.liveActivityManager = liveActivityManager
    }

    public func start() {
        guard observerTasks.isEmpty else { return }

        observerTasks.append(Task { [weak self] in
            guard let self else { return }
            self.transportMode = await bleActor.currentTransportMode()
            await bleActor.startEngine()
            self.restorationSnapshot = await bleActor.restorationStore.currentSnapshot()
            await bleActor.startScan()
        })

        observerTasks.append(Task { [weak self] in
            guard let self else { return }
            let stream = await bleActor.stateStream()
            for await state in stream {
                guard !Task.isCancelled else { break }
                self.connectionState = state
                if case .connected(let id, let name) = state {
                    self.telemetryVM.beginIngestion(peripheralID: id, peripheralName: name)
                } else if case .disconnected = state {
                    self.telemetryVM.stopIngestion(saveSession: true)
                    await self.liveActivityManager.stop()
                }
            }
        })

        observerTasks.append(Task { [weak self] in
            guard let self else { return }
            let stream = await bleActor.discoveryStream()
            for await peripheral in stream {
                guard !Task.isCancelled else { break }
                self.upsertDiscovered(peripheral)
            }
        })

        observerTasks.append(Task { [weak self] in
            guard let self else { return }
            let stream = await bleActor.servicesStream()
            for await gatt in stream {
                guard !Task.isCancelled else { break }
                self.services = gatt
            }
        })

        observerTasks.append(Task { [weak self] in
            guard let self else { return }
            let stream = await bleActor.metricsStream()
            for await metrics in stream {
                guard !Task.isCancelled else { break }
                self.linkMetrics = metrics
                self.telemetryVM.recordRSSI(metrics.rssi)
            }
        })
    }

    public func toggleScan() {
        Task {
            if connectionState == .scanning {
                await bleActor.stopScan()
            } else {
                await bleActor.startScan()
            }
        }
    }

    public func connect(to peripheral: DiscoveredPeripheral) {
        Task {
            await bleActor.connect(to: peripheral.id, fallbackName: peripheral.name)
            self.restorationSnapshot = await bleActor.restorationStore.currentSnapshot()
        }
    }

    public func disconnect() {
        Task {
            await bleActor.disconnect()
        }
    }

    public func toggleTransportMode() {
        let nextMode: BLETransportMode = (transportMode == .simulator) ? .liveRadio : .simulator
        discoveredPeripherals.removeAll()
        transportMode = nextMode
        Task {
            await bleActor.switchTransportMode(nextMode)
            await bleActor.startScan()
        }
    }

    public func triggerStateRestorationAudit() {
        Task {
            self.restorationSnapshot = await bleActor.triggerStateRestorationCheck()
        }
    }

    public func applyFaultInjection() {
        let drop = packetDropInjectionPercent / 100.0
        let crc = crcFaultInjectionPercent / 100.0
        Task {
            await bleActor.setSimulatedFaultInjection(dropRate: drop, corruptCRCRate: crc)
        }
    }

    public func readCharacteristic(uuid: String) {
        Task { await bleActor.readCharacteristic(uuid: uuid) }
    }

    public func toggleNotify(for characteristic: GATTCharacteristicModel) {
        Task {
            await bleActor.setNotify(uuid: characteristic.uuid, enabled: !characteristic.isNotifying)
            self.restorationSnapshot = await bleActor.restorationStore.currentSnapshot()
        }
    }

    public func writeCharacteristic(uuid: String, data: Data, withResponse: Bool = true) {
        Task {
            await bleActor.writeCharacteristic(uuid: uuid, data: data, withResponse: withResponse)
        }
    }

    public func openL2CAPChannel() {
        Task {
            await bleActor.openL2CAPChannel(psm: 0x0084)
        }
    }

    public func toggleLiveActivity() {
        if liveActivityManager.isActivityActive {
            Task { await liveActivityManager.stop() }
        } else {
            let targetID = linkMetrics.peripheralID ?? UUID()
            let name = linkMetrics.peripheralName == "NO LINK" ? "APEX-SENSOR-X1" : linkMetrics.peripheralName
            liveActivityManager.start(
                peripheralUUID: targetID,
                peripheralName: name,
                throughputKBps: telemetryVM.currentThroughputKBps,
                packetRateHz: telemetryVM.packetFrequencyHz,
                rssi: linkMetrics.rssi,
                batteryLevel: telemetryVM.latestPacket?.batteryPercent ?? 94,
                packetLossPercent: telemetryVM.packetLossPercent
            )
        }
    }

    private func upsertDiscovered(_ item: DiscoveredPeripheral) {
        if let idx = discoveredPeripherals.firstIndex(where: { $0.id == item.id }) {
            discoveredPeripherals[idx] = item
        } else {
            discoveredPeripherals.append(item)
            discoveredPeripherals.sort { $0.rssi > $1.rssi }
        }
    }
}
