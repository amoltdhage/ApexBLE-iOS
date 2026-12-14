import Foundation

/// High-level state of the BLE engine and active peripheral link.
public enum BLEConnectionState: Sendable, Equatable {
    case idle
    case poweredOff
    case unauthorized
    case disconnected
    case scanning
    case connecting(String)
    case connected(peripheralID: UUID, name: String)
    case restoring(String)
    case failure(String)

    public var statusLabel: String {
        switch self {
        case .idle: return "IDLE"
        case .poweredOff: return "RADIO OFF"
        case .unauthorized: return "UNAUTHORIZED"
        case .disconnected: return "DISCONNECTED"
        case .scanning: return "SCANNING"
        case .connecting(let name): return "LINKING \(name.uppercased())"
        case .connected(_, let name): return "CONNECTED // \(name.uppercased())"
        case .restoring(let id): return "RESTORING \(id)"
        case .failure(let reason): return "FAULT // \(reason.uppercased())"
        }
    }

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

/// Operating transport mode for the BLE cockpit.
public enum BLETransportMode: String, Sendable, CaseIterable, Identifiable {
    case simulator = "Hardware Emulator"
    case liveRadio = "Live CoreBluetooth"

    public var id: String { rawValue }
}

/// Discovered BLE peripheral snapshot.
public struct DiscoveredPeripheral: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let name: String
    public let rssi: Int
    public let serviceUUIDs: [String]
    public let isConnectable: Bool
    public let mtuEstimate: Int
    public let l2capSupported: Bool
    public let hardwareProfile: String
    public let timestamp: Date

    public init(
        id: UUID,
        name: String,
        rssi: Int,
        serviceUUIDs: [String] = [],
        isConnectable: Bool = true,
        mtuEstimate: Int = 247,
        l2capSupported: Bool = false,
        hardwareProfile: String = "Generic GATT",
        timestamp: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.serviceUUIDs = serviceUUIDs
        self.isConnectable = isConnectable
        self.mtuEstimate = mtuEstimate
        self.l2capSupported = l2capSupported
        self.hardwareProfile = hardwareProfile
        self.timestamp = timestamp
    }
}

/// Characteristic properties mapped cleanly to Sendable flags.
public struct GATTCharacteristicProperties: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let read = GATTCharacteristicProperties(rawValue: 1 << 0)
    public static let write = GATTCharacteristicProperties(rawValue: 1 << 1)
    public static let writeWithoutResponse = GATTCharacteristicProperties(rawValue: 1 << 2)
    public static let notify = GATTCharacteristicProperties(rawValue: 1 << 3)
    public static let indicate = GATTCharacteristicProperties(rawValue: 1 << 4)
    public static let broadcast = GATTCharacteristicProperties(rawValue: 1 << 5)

    public var badges: [String] {
        var result: [String] = []
        if contains(.read) { result.append("Read") }
        if contains(.write) { result.append("Write") }
        if contains(.writeWithoutResponse) { result.append("WriteNoResp") }
        if contains(.notify) { result.append("Notify") }
        if contains(.indicate) { result.append("Indicate") }
        if contains(.broadcast) { result.append("Broadcast") }
        return result
    }
}

public struct GATTDescriptorModel: Identifiable, Sendable, Hashable {
    public let id: String
    public let uuid: String
    public let name: String
    public var valueDescription: String

    public init(uuid: String, name: String, valueDescription: String = "--") {
        self.id = uuid
        self.uuid = uuid
        self.name = name
        self.valueDescription = valueDescription
    }
}

public struct GATTCharacteristicModel: Identifiable, Sendable, Hashable {
    public let id: String
    public let uuid: String
    public let serviceUUID: String
    public let name: String
    public let properties: GATTCharacteristicProperties
    public var isNotifying: Bool
    public var lastValue: Data?
    public var lastUpdated: Date?
    public var descriptors: [GATTDescriptorModel]

    public init(
        uuid: String,
        serviceUUID: String,
        name: String,
        properties: GATTCharacteristicProperties,
        isNotifying: Bool = false,
        lastValue: Data? = nil,
        lastUpdated: Date? = nil,
        descriptors: [GATTDescriptorModel] = []
    ) {
        self.id = "\(serviceUUID)::\(uuid)"
        self.uuid = uuid
        self.serviceUUID = serviceUUID
        self.name = name
        self.properties = properties
        self.isNotifying = isNotifying
        self.lastValue = lastValue
        self.lastUpdated = lastUpdated
        self.descriptors = descriptors
    }
}

public struct GATTServiceModel: Identifiable, Sendable, Hashable {
    public let id: String
    public let uuid: String
    public let name: String
    public let isPrimary: Bool
    public var characteristics: [GATTCharacteristicModel]

    public init(
        uuid: String,
        name: String,
        isPrimary: Bool = true,
        characteristics: [GATTCharacteristicModel] = []
    ) {
        self.id = uuid
        self.uuid = uuid
        self.name = name
        self.isPrimary = isPrimary
        self.characteristics = characteristics
    }
}

public enum PacketDirection: String, Sendable, Codable {
    case inboundNotify = "RX NOTIFY"
    case inboundRead = "RX READ"
    case inboundL2CAP = "RX L2CAP"
    case outboundWrite = "TX WRITE"
}

/// Raw captured BLE payload frame tagged with source metadata.
public struct CapturedPacket: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let peripheralID: UUID
    public let characteristicUUID: String
    public let direction: PacketDirection
    public let payload: Data

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        peripheralID: UUID,
        characteristicUUID: String,
        direction: PacketDirection,
        payload: Data
    ) {
        self.id = id
        self.timestamp = timestamp
        self.peripheralID = peripheralID
        self.characteristicUUID = characteristicUUID
        self.direction = direction
        self.payload = payload
    }
}

/// Active link-layer diagnostic metrics.
public struct BLELinkMetrics: Sendable, Equatable {
    public var peripheralID: UUID?
    public var peripheralName: String
    public var rssi: Int
    public var negotiatedMTU: Int
    public var l2capPSM: UInt16?
    public var l2capActive: Bool
    public var connectionIntervalMs: Double
    public var targetSampleRateHz: Int

    public init(
        peripheralID: UUID? = nil,
        peripheralName: String = "NO LINK",
        rssi: Int = -127,
        negotiatedMTU: Int = 23,
        l2capPSM: UInt16? = nil,
        l2capActive: Bool = false,
        connectionIntervalMs: Double = 15.0,
        targetSampleRateHz: Int = 100
    ) {
        self.peripheralID = peripheralID
        self.peripheralName = peripheralName
        self.rssi = rssi
        self.negotiatedMTU = negotiatedMTU
        self.l2capPSM = l2capPSM
        self.l2capActive = l2capActive
        self.connectionIntervalMs = connectionIntervalMs
        self.targetSampleRateHz = targetSampleRateHz
    }
}

/// Well-known industrial & standard Bluetooth SIG UUID constants.
public enum ApexGATTUUID {
    public static let heartAndMotionService = "180D"
    public static let heartAndMotionChar = "2A37"
    public static let batteryService = "180F"
    public static let batteryLevelChar = "2A19"
    public static let telemetryService = "FFE0"
    public static let sensorStreamChar = "FFE1"
    public static let configRegisterChar = "FFE2"
    public static let l2capControlChar = "FFE3"
    public static let cccdDescriptor = "2902"

    public static func friendlyServiceName(for uuid: String) -> String {
        switch uuid.uppercased() {
        case "180D": return "Heart & Motion Service"
        case "180F": return "Battery Service"
        case "180A": return "Device Information"
        case "FFE0": return "Custom Industrial Telemetry"
        case "6E400001-B5A3-F393-E0A9-E50E24DCCA9E": return "Nordic UART Service (NUS)"
        default: return "GATT Service"
        }
    }

    public static func friendlyCharacteristicName(for uuid: String) -> String {
        switch uuid.uppercased() {
        case "2A37": return "Heart & Motion Raw Byte Stream"
        case "2A19": return "Battery Level"
        case "2A29": return "Manufacturer Name"
        case "FFE1": return "Sensor Stream FIFO"
        case "FFE2": return "Configuration Registers"
        case "FFE3": return "L2CAP CoC PSM Control"
        case "6E400002-B5A3-F393-E0A9-E50E24DCCA9E": return "NUS RX Write"
        case "6E400003-B5A3-F393-E0A9-E50E24DCCA9E": return "NUS TX Notify"
        default: return "GATT Characteristic"
        }
    }
}
