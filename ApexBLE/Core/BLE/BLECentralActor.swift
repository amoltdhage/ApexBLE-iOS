@preconcurrency import CoreBluetooth
import Foundation

/// Swift 6 actor-isolated CoreBluetooth engine wrapping `CBCentralManager`, `CBPeripheral`,
/// background state restoration (`CBCentralManagerOptionRestoreIdentifierKey`), L2CAP CoC streaming,
/// and a deterministic hardware emulator for Simulator / CI workflows.
public actor BLECentralActor {
    /// Dedicated CoreBluetooth driver executing strictly on a serial `DispatchQueue`.
    /// Only pure `Sendable` value snapshots cross the boundary into `BLECentralActor`.
    private final class CoreBluetoothDriver: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
        private let queue = DispatchQueue(label: "com.apexble.corebluetooth.serial", qos: .userInitiated)
        private var centralManager: CBCentralManager?
        private var discoveredPeripherals: [UUID: CBPeripheral] = [:]
        private var connectedPeripheral: CBPeripheral?
        private var characteristicsByUUID: [String: CBCharacteristic] = [:]
        private var serviceModels: [GATTServiceModel] = []
        weak var owner: BLECentralActor?

        func ensureInitialized() {
            queue.async { [weak self] in
                guard let self else { return }
                if let cm = self.centralManager {
                    let state = cm.state
                    Task { await self.owner?.handleCentralStateChange(state) }
                    return
                }
                #if os(iOS)
                let options: [String: Any] = [
                    CBCentralManagerOptionRestoreIdentifierKey: BLEStateRestorationStore.defaultRestoreIdentifier,
                    CBCentralManagerOptionShowPowerAlertKey: true
                ]
                #else
                let options: [String: Any] = [
                    CBCentralManagerOptionShowPowerAlertKey: true
                ]
                #endif
                self.centralManager = CBCentralManager(delegate: self, queue: self.queue, options: options)
            }
        }

        func startScan() {
            queue.async { [weak self] in
                guard let self else { return }
                if self.centralManager == nil {
                    self.ensureInitializedLocked()
                }
                guard let cm = self.centralManager, cm.state == .poweredOn else { return }
                cm.scanForPeripherals(withServices: nil, options: [
                    CBCentralManagerScanOptionAllowDuplicatesKey: true
                ])
            }
        }

        func stopScan() {
            queue.async { [weak self] in
                self?.centralManager?.stopScan()
            }
        }

        func connect(to peripheralID: UUID) {
            queue.async { [weak self] in
                guard let self,
                      let cm = self.centralManager,
                      let peripheral = self.discoveredPeripherals[peripheralID] else {
                    Task { await self?.owner?.handleConnectionUnavailable() }
                    return
                }
                self.connectedPeripheral = peripheral
                peripheral.delegate = self
                cm.connect(peripheral, options: [
                    CBConnectPeripheralOptionNotifyOnConnectionKey: true,
                    CBConnectPeripheralOptionNotifyOnDisconnectionKey: true,
                    CBConnectPeripheralOptionNotifyOnNotificationKey: true
                ])
            }
        }

        func disconnect() {
            queue.async { [weak self] in
                guard let self else { return }
                if let peripheral = self.connectedPeripheral {
                    self.centralManager?.cancelPeripheralConnection(peripheral)
                }
                self.connectedPeripheral = nil
                self.characteristicsByUUID.removeAll()
                self.serviceModels.removeAll()
            }
        }

        func readCharacteristic(uuid: String) {
            queue.async { [weak self] in
                guard let self,
                      let peripheral = self.connectedPeripheral,
                      let characteristic = self.characteristicsByUUID[uuid] else { return }
                peripheral.readValue(for: characteristic)
            }
        }

        func writeCharacteristic(uuid: String, data: Data, withResponse: Bool) {
            queue.async { [weak self] in
                guard let self,
                      let peripheral = self.connectedPeripheral,
                      let characteristic = self.characteristicsByUUID[uuid] else { return }
                let type: CBCharacteristicWriteType = withResponse ? .withResponse : .withoutResponse
                peripheral.writeValue(data, for: characteristic, type: type)
            }
        }

        func setNotify(uuid: String, enabled: Bool) {
            queue.async { [weak self] in
                guard let self,
                      let peripheral = self.connectedPeripheral,
                      let characteristic = self.characteristicsByUUID[uuid] else { return }
                peripheral.setNotifyValue(enabled, for: characteristic)
            }
        }

        func openL2CAPChannel(psm: UInt16) {
            queue.async { [weak self] in
                self?.connectedPeripheral?.openL2CAPChannel(psm)
            }
        }

        func readRSSI() {
            queue.async { [weak self] in
                guard let self,
                      let peripheral = self.connectedPeripheral,
                      peripheral.state == .connected else { return }
                peripheral.readRSSI()
            }
        }

        private func ensureInitializedLocked() {
            guard centralManager == nil else { return }
            #if os(iOS)
            let options: [String: Any] = [
                CBCentralManagerOptionRestoreIdentifierKey: BLEStateRestorationStore.defaultRestoreIdentifier,
                CBCentralManagerOptionShowPowerAlertKey: true
            ]
            #else
            let options: [String: Any] = [
                CBCentralManagerOptionShowPowerAlertKey: true
            ]
            #endif
            centralManager = CBCentralManager(delegate: self, queue: queue, options: options)
        }

        // MARK: - CBCentralManagerDelegate (runs on `queue`)
        func centralManagerDidUpdateState(_ central: CBCentralManager) {
            let state = central.state
            Task { await owner?.handleCentralStateChange(state) }
        }

        func centralManager(
            _ central: CBCentralManager,
            didDiscover peripheral: CBPeripheral,
            advertisementData: [String: Any],
            rssi RSSI: NSNumber
        ) {
            discoveredPeripherals[peripheral.identifier] = peripheral
            let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
            let name = peripheral.name ?? advName ?? "Unnamed Node (\(peripheral.identifier.uuidString.prefix(4)))"
            let isConnectable = (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue ?? true
            let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map(\.uuidString) ?? []
            let mtu = max(23, peripheral.maximumWriteValueLength(for: .withoutResponse) + 3)

            let model = DiscoveredPeripheral(
                id: peripheral.identifier,
                name: name,
                rssi: RSSI.intValue,
                serviceUUIDs: serviceUUIDs,
                isConnectable: isConnectable,
                mtuEstimate: mtu,
                l2capSupported: false,
                hardwareProfile: "CoreBluetooth Peripheral",
                timestamp: Date()
            )
            Task { await owner?.handleDidDiscover(model) }
        }

        func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
            connectedPeripheral = peripheral
            peripheral.delegate = self
            let id = peripheral.identifier
            let name = peripheral.name ?? id.uuidString
            let mtu = max(23, peripheral.maximumWriteValueLength(for: .withoutResponse) + 3)
            peripheral.discoverServices(nil)
            Task { await owner?.handleDidConnect(peripheralID: id, name: name, negotiatedMTU: mtu) }
        }

        func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
            let reason = error?.localizedDescription ?? "Connection handshake failed"
            Task { await owner?.handleDidFailToConnect(reason: reason) }
        }

        func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
            connectedPeripheral = nil
            characteristicsByUUID.removeAll()
            serviceModels.removeAll()
            let reason = error?.localizedDescription
            Task { await owner?.handleDidDisconnect(reason: reason) }
        }

        func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
            let peripherals = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
            let scanServices = (dict[CBCentralManagerRestoredStateScanServicesKey] as? [CBUUID])?.map(\.uuidString) ?? []
            for p in peripherals {
                discoveredPeripherals[p.identifier] = p
                p.delegate = self
            }
            let restoredIDs = peripherals.map(\.identifier)
            let activeConnected = peripherals.first(where: { $0.state == .connected })
            let activeID = activeConnected?.identifier
            let activeName = activeConnected.map { $0.name ?? $0.identifier.uuidString }
            let activeMTU = activeConnected.map { max(23, $0.maximumWriteValueLength(for: .withoutResponse) + 3) } ?? 23
            if let activeConnected {
                connectedPeripheral = activeConnected
                activeConnected.discoverServices(nil)
            }
            Task {
                await owner?.handleWillRestoreState(
                    restoredIDs: restoredIDs,
                    scanServices: scanServices,
                    activeID: activeID,
                    activeName: activeName,
                    activeMTU: activeMTU
                )
            }
        }

        // MARK: - CBPeripheralDelegate (runs on `queue`)
        func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
            let services = peripheral.services ?? []
            serviceModels = services.map { svc in
                GATTServiceModel(
                    uuid: svc.uuid.uuidString,
                    name: ApexGATTUUID.friendlyServiceName(for: svc.uuid.uuidString),
                    isPrimary: svc.isPrimary,
                    characteristics: []
                )
            }
            let snapshot = serviceModels
            Task { await owner?.handleUpdatedServices(snapshot) }
            for svc in services {
                peripheral.discoverCharacteristics(nil, for: svc)
            }
        }

        func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
            let chars = service.characteristics ?? []
            let mapped = chars.map { ch -> GATTCharacteristicModel in
                let uuid = ch.uuid.uuidString.uppercased()
                characteristicsByUUID[uuid] = ch
                peripheral.discoverDescriptors(for: ch)
                return GATTCharacteristicModel(
                    uuid: uuid,
                    serviceUUID: service.uuid.uuidString,
                    name: ApexGATTUUID.friendlyCharacteristicName(for: uuid),
                    properties: Self.mapProperties(ch.properties),
                    isNotifying: ch.isNotifying,
                    lastValue: ch.value,
                    lastUpdated: Date(),
                    descriptors: []
                )
            }
            if let idx = serviceModels.firstIndex(where: { $0.uuid.uppercased() == service.uuid.uuidString.uppercased() }) {
                serviceModels[idx].characteristics = mapped
            }
            let snapshot = serviceModels
            Task { await owner?.handleUpdatedServices(snapshot) }
        }

        func peripheral(_ peripheral: CBPeripheral, didDiscoverDescriptorsFor characteristic: CBCharacteristic, error: Error?) {
            let descriptors = (characteristic.descriptors ?? []).map { desc in
                GATTDescriptorModel(
                    uuid: desc.uuid.uuidString,
                    name: desc.uuid.uuidString == ApexGATTUUID.cccdDescriptor ? "Client Characteristic Configuration" : "Descriptor",
                    valueDescription: String(describing: desc.value ?? "--")
                )
            }
            let targetUUID = characteristic.uuid.uuidString.uppercased()
            for sIdx in serviceModels.indices {
                for cIdx in serviceModels[sIdx].characteristics.indices {
                    if serviceModels[sIdx].characteristics[cIdx].uuid.uppercased() == targetUUID {
                        serviceModels[sIdx].characteristics[cIdx].descriptors = descriptors
                    }
                }
            }
            let snapshot = serviceModels
            Task { await owner?.handleUpdatedServices(snapshot) }
        }

        func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
            guard error == nil, let value = characteristic.value else { return }
            let uuid = characteristic.uuid.uuidString.uppercased()
            let direction: PacketDirection = characteristic.isNotifying ? .inboundNotify : .inboundRead
            let packet = CapturedPacket(
                peripheralID: peripheral.identifier,
                characteristicUUID: uuid,
                direction: direction,
                payload: value
            )
            Task { await owner?.handleInboundRadioPacket(packet) }
        }

        func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
            let uuid = characteristic.uuid.uuidString.uppercased()
            let notifying = characteristic.isNotifying
            for sIdx in serviceModels.indices {
                for cIdx in serviceModels[sIdx].characteristics.indices {
                    if serviceModels[sIdx].characteristics[cIdx].uuid.uppercased() == uuid {
                        serviceModels[sIdx].characteristics[cIdx].isNotifying = notifying
                    }
                }
            }
            let snapshot = serviceModels
            Task { await owner?.handleUpdatedServices(snapshot) }
        }

        func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
            guard error == nil else { return }
            let value = RSSI.intValue
            Task { await owner?.handleRSSIUpdate(value) }
        }

        func peripheral(_ peripheral: CBPeripheral, didOpen channel: CBL2CAPChannel?, error: Error?) {
            let box = channel.map { L2CAPChannelBox($0) }
            let psm = channel?.psm
            let errMsg = error?.localizedDescription
            Task { await owner?.handleL2CAPOpened(channelBox: box, psm: psm, error: errMsg) }
        }

        private static func mapProperties(_ props: CBCharacteristicProperties) -> GATTCharacteristicProperties {
            var result = GATTCharacteristicProperties()
            if props.contains(.read) { result.insert(.read) }
            if props.contains(.write) { result.insert(.write) }
            if props.contains(.writeWithoutResponse) { result.insert(.writeWithoutResponse) }
            if props.contains(.notify) { result.insert(.notify) }
            if props.contains(.indicate) { result.insert(.indicate) }
            if props.contains(.broadcast) { result.insert(.broadcast) }
            return result
        }
    }

    // MARK: - Subsystems
    private let driver = CoreBluetoothDriver()
    private var rssiPollingTask: Task<Void, Never>?
    private var l2capForwardTask: Task<Void, Never>?

    nonisolated public let simulator = BLESimulatorTransport()
    nonisolated public let restorationStore: BLEStateRestorationStore
    nonisolated public let l2capManager = L2CAPChannelManager()
    nonisolated public let packetRingBuffer: CircularBuffer<CapturedPacket>

    // MARK: - Multi-Subscriber Hubs
    private let stateHub = AsyncStreamHub<BLEConnectionState>(bufferingPolicy: .bufferingNewest(32))
    private let discoveryHub = AsyncStreamHub<DiscoveredPeripheral>(bufferingPolicy: .bufferingNewest(128))
    private let packetHub = AsyncStreamHub<CapturedPacket>(bufferingPolicy: .bufferingNewest(512))
    private let servicesHub = AsyncStreamHub<[GATTServiceModel]>(bufferingPolicy: .bufferingNewest(16))
    private let metricsHub = AsyncStreamHub<BLELinkMetrics>(bufferingPolicy: .bufferingNewest(32))

    // MARK: - State
    private var transportMode: BLETransportMode
    private var currentState: BLEConnectionState = .idle
    private var currentServices: [GATTServiceModel] = []
    private var currentMetrics = BLELinkMetrics()
    private var isEngineStarted = false

    public init(
        defaultMode: BLETransportMode? = nil,
        ringBufferCapacity: Int = 2048,
        restorationStore: BLEStateRestorationStore = BLEStateRestorationStore()
    ) {
        #if targetEnvironment(simulator)
        self.transportMode = defaultMode ?? .simulator
        #else
        self.transportMode = defaultMode ?? .liveRadio
        #endif
        self.packetRingBuffer = CircularBuffer<CapturedPacket>(capacity: ringBufferCapacity)
        self.restorationStore = restorationStore
        self.driver.owner = self
    }

    // MARK: - Stream Subscriptions
    public func stateStream() async -> AsyncStream<BLEConnectionState> {
        let stream = await stateHub.subscribe()
        await stateHub.yield(currentState)
        return stream
    }

    public func discoveryStream() async -> AsyncStream<DiscoveredPeripheral> {
        await discoveryHub.subscribe()
    }

    public func packetStream() async -> AsyncStream<CapturedPacket> {
        await packetHub.subscribe()
    }

    public func servicesStream() async -> AsyncStream<[GATTServiceModel]> {
        let stream = await servicesHub.subscribe()
        await servicesHub.yield(currentServices)
        return stream
    }

    public func metricsStream() async -> AsyncStream<BLELinkMetrics> {
        let stream = await metricsHub.subscribe()
        await metricsHub.yield(currentMetrics)
        return stream
    }

    // MARK: - Lifecycle & Mode Control
    public func currentTransportMode() -> BLETransportMode {
        transportMode
    }

    public func startEngine() async {
        guard !isEngineStarted else { return }
        isEngineStarted = true

        l2capForwardTask = Task { [weak self] in
            guard let self else { return }
            let stream = await self.l2capManager.dataStream()
            for await chunk in stream {
                await self.forwardL2CAPData(chunk)
            }
        }

        if transportMode == .liveRadio {
            driver.ensureInitialized()
        } else {
            await setState(.disconnected)
        }
    }

    public func switchTransportMode(_ mode: BLETransportMode) async {
        guard mode != transportMode else { return }
        await disconnect()
        await stopScan()
        transportMode = mode
        if mode == .liveRadio {
            driver.ensureInitialized()
        } else {
            await setState(.disconnected)
        }
    }

    // MARK: - Scanning & Connection
    public func startScan() async {
        await startEngine()
        await setState(.scanning)

        if transportMode == .simulator {
            await simulator.startScan { [weak self] item in
                await self?.discoveryHub.yield(item)
            }
            return
        }

        driver.startScan()
    }

    public func stopScan() async {
        if transportMode == .simulator {
            await simulator.stopScan()
        } else {
            driver.stopScan()
        }
        if !currentState.isConnected {
            await setState(.disconnected)
        }
    }

    public func connect(to peripheralID: UUID, fallbackName: String = "Hardware Node") async {
        await stopScan()
        await setState(.connecting(fallbackName))

        if transportMode == .simulator {
            guard let result = await simulator.connect(to: peripheralID) else {
                await setState(.failure("Simulated peripheral not found"))
                return
            }
            currentServices = result.services
            currentMetrics = result.metrics
            await restorationStore.recordActivePeripheral(id: result.peripheral.id, name: result.peripheral.name)
            await setState(.connected(peripheralID: result.peripheral.id, name: result.peripheral.name))
            await servicesHub.yield(currentServices)
            await metricsHub.yield(currentMetrics)

            if result.metrics.l2capActive, let psm = result.metrics.l2capPSM {
                await l2capManager.activateSimulated(psm: psm)
            }

            await simulator.startTelemetryStream { [weak self] packet, rssi in
                await self?.ingestSimulatedPacket(packet, rssi: rssi)
            }
            return
        }

        driver.connect(to: peripheralID)
    }

    public func disconnect() async {
        rssiPollingTask?.cancel()
        rssiPollingTask = nil
        await l2capManager.close()

        if transportMode == .simulator {
            await simulator.disconnect()
        } else {
            driver.disconnect()
        }

        currentServices = []
        currentMetrics = BLELinkMetrics()
        await servicesHub.yield([])
        await metricsHub.yield(currentMetrics)
        await setState(.disconnected)
    }

    // MARK: - GATT Operations & Register Writes
    public func readCharacteristic(uuid: String) async {
        let normalized = uuid.uppercased()
        if transportMode == .simulator {
            guard let data = await simulator.readCharacteristic(uuid: normalized),
                  let peripheralID = currentMetrics.peripheralID else { return }
            let packet = CapturedPacket(
                peripheralID: peripheralID,
                characteristicUUID: normalized,
                direction: .inboundRead,
                payload: data
            )
            updateCharacteristicLocalValue(uuid: normalized, data: data)
            await publishPacket(packet)
            return
        }
        driver.readCharacteristic(uuid: normalized)
    }

    public func writeCharacteristic(uuid: String, data: Data, withResponse: Bool = true) async {
        let normalized = uuid.uppercased()
        if let peripheralID = currentMetrics.peripheralID {
            let outbound = CapturedPacket(
                peripheralID: peripheralID,
                characteristicUUID: normalized,
                direction: .outboundWrite,
                payload: data
            )
            await publishPacket(outbound)
        }

        if transportMode == .simulator {
            let result = await simulator.writeCharacteristic(uuid: normalized, data: data)
            currentServices = result.updatedServices
            if let rate = result.newSampleRateHz {
                currentMetrics.targetSampleRateHz = rate
            }
            if let l2cap = result.l2capEnabled {
                currentMetrics.l2capActive = l2cap
            }
            await servicesHub.yield(currentServices)
            await metricsHub.yield(currentMetrics)
            return
        }

        driver.writeCharacteristic(uuid: normalized, data: data, withResponse: withResponse)
    }

    public func setNotify(uuid: String, enabled: Bool) async {
        let normalized = uuid.uppercased()
        await restorationStore.recordSubscribedCharacteristic(normalized, enabled: enabled)

        if transportMode == .simulator {
            currentServices = await simulator.setNotify(uuid: normalized, enabled: enabled)
            await servicesHub.yield(currentServices)
            return
        }

        driver.setNotify(uuid: normalized, enabled: enabled)
    }

    public func openL2CAPChannel(psm: UInt16 = 0x0084) async {
        if transportMode == .simulator {
            await l2capManager.activateSimulated(psm: psm)
            currentMetrics.l2capPSM = psm
            currentMetrics.l2capActive = true
            await metricsHub.yield(currentMetrics)
            return
        }
        driver.openL2CAPChannel(psm: psm)
    }

    public func setSimulatedFaultInjection(dropRate: Double, corruptCRCRate: Double) async {
        await simulator.setFaultInjection(.init(
            packetDropProbability: dropRate,
            corruptCRCProbability: corruptCRCRate
        ))
    }

    /// Triggers or simulates CoreBluetooth background state restoration audit flow.
    public func triggerStateRestorationCheck() async -> BLERestorationSnapshot {
        if transportMode == .simulator {
            let restoredIDs = currentMetrics.peripheralID.map { [$0] } ?? [
                UUID(uuidString: "A1000001-0001-4000-8000-000000000001")!
            ]
            return await restorationStore.recordWillRestoreState(
                restoredPeripheralIDs: restoredIDs,
                restoredScanServices: [ApexGATTUUID.heartAndMotionService, ApexGATTUUID.telemetryService],
                simulated: true
            )
        }
        return await restorationStore.currentSnapshot()
    }

    public func currentSnapshotMetrics() -> BLELinkMetrics {
        currentMetrics
    }

    // MARK: - Actor-Isolated Event Receivers
    private func handleCentralStateChange(_ state: CBManagerState) async {
        guard transportMode == .liveRadio else { return }
        switch state {
        case .poweredOn:
            if case .idle = currentState { await setState(.disconnected) }
            if case .poweredOff = currentState { await setState(.disconnected) }
        case .poweredOff:
            await setState(.poweredOff)
        case .unauthorized:
            await setState(.unauthorized)
        case .unsupported:
            await setState(.failure("BLE Hardware Unsupported"))
        default:
            break
        }
    }

    private func handleDidDiscover(_ item: DiscoveredPeripheral) async {
        await discoveryHub.yield(item)
    }

    private func handleConnectionUnavailable() async {
        await setState(.failure("Peripheral out of range"))
    }

    private func handleDidConnect(peripheralID: UUID, name: String, negotiatedMTU: Int) async {
        currentMetrics = BLELinkMetrics(
            peripheralID: peripheralID,
            peripheralName: name,
            rssi: currentMetrics.rssi,
            negotiatedMTU: negotiatedMTU,
            l2capPSM: nil,
            l2capActive: false,
            connectionIntervalMs: 15.0,
            targetSampleRateHz: 100
        )

        await restorationStore.recordActivePeripheral(id: peripheralID, name: name)
        await setState(.connected(peripheralID: peripheralID, name: name))
        await metricsHub.yield(currentMetrics)
        startRSSIPolling()
    }

    private func handleDidFailToConnect(reason: String) async {
        await setState(.failure(reason))
    }

    private func handleDidDisconnect(reason: String?) async {
        rssiPollingTask?.cancel()
        rssiPollingTask = nil
        await l2capManager.close()
        currentServices = []
        await servicesHub.yield([])
        if let reason {
            await setState(.failure("Disconnected: \(reason)"))
        } else {
            await setState(.disconnected)
        }
    }

    private func handleWillRestoreState(
        restoredIDs: [UUID],
        scanServices: [String],
        activeID: UUID?,
        activeName: String?,
        activeMTU: Int
    ) async {
        _ = await restorationStore.recordWillRestoreState(
            restoredPeripheralIDs: restoredIDs,
            restoredScanServices: scanServices,
            simulated: false
        )
        if let activeID, let activeName {
            await setState(.restoring(activeName))
            await handleDidConnect(peripheralID: activeID, name: activeName, negotiatedMTU: activeMTU)
        }
    }

    private func handleUpdatedServices(_ services: [GATTServiceModel]) async {
        currentServices = services
        await servicesHub.yield(services)
    }

    private func handleInboundRadioPacket(_ packet: CapturedPacket) async {
        updateCharacteristicLocalValue(uuid: packet.characteristicUUID, data: packet.payload)
        await publishPacket(packet)
    }

    private func handleRSSIUpdate(_ rssi: Int) async {
        currentMetrics.rssi = rssi
        await metricsHub.yield(currentMetrics)
    }

    private func handleL2CAPOpened(channelBox: L2CAPChannelBox?, psm: UInt16?, error: String?) async {
        if let channelBox, let psm {
            await l2capManager.attach(channelBox: channelBox)
            currentMetrics.l2capPSM = psm
            currentMetrics.l2capActive = true
            await metricsHub.yield(currentMetrics)
        } else if let error {
            await setState(.failure("L2CAP: \(error)"))
        }
    }

    private func startRSSIPolling() {
        rssiPollingTask?.cancel()
        rssiPollingTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.driver.readRSSI()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    private func ingestSimulatedPacket(_ packet: CapturedPacket, rssi: Int) async {
        currentMetrics.rssi = rssi
        await metricsHub.yield(currentMetrics)
        updateCharacteristicLocalValue(uuid: packet.characteristicUUID, data: packet.payload)
        await publishPacket(packet)
    }

    private func forwardL2CAPData(_ data: Data) async {
        guard let peripheralID = currentMetrics.peripheralID else { return }
        let packet = CapturedPacket(
            peripheralID: peripheralID,
            characteristicUUID: "L2CAP-0x0084",
            direction: .inboundL2CAP,
            payload: data
        )
        await publishPacket(packet)
    }

    private func publishPacket(_ packet: CapturedPacket) async {
        packetRingBuffer.append(packet)
        await packetHub.yield(packet)
    }

    private func updateCharacteristicLocalValue(uuid: String, data: Data) {
        let normalized = uuid.uppercased()
        let now = Date()
        for sIdx in currentServices.indices {
            for cIdx in currentServices[sIdx].characteristics.indices {
                if currentServices[sIdx].characteristics[cIdx].uuid.uppercased() == normalized {
                    currentServices[sIdx].characteristics[cIdx].lastValue = data
                    currentServices[sIdx].characteristics[cIdx].lastUpdated = now
                }
            }
        }
    }

    private func setState(_ state: BLEConnectionState) async {
        currentState = state
        await stateHub.yield(state)
    }
}
