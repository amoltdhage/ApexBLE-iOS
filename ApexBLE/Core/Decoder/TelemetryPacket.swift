import Foundation

/// Semantic role for byte-range highlighting inside the Hex Stream Inspector.
public enum SchemaFieldRole: String, Sendable {
    case syncHeader
    case sequence
    case statusFlags
    case sensorData
    case environment
    case checksum
}

public struct SchemaFieldHighlight: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let byteRange: Range<Int>
    public let role: SchemaFieldRole

    public init(name: String, byteRange: Range<Int>, role: SchemaFieldRole) {
        self.id = "\(name):\(byteRange.lowerBound)-\(byteRange.upperBound)"
        self.name = name
        self.byteRange = byteRange
        self.role = role
    }
}

public enum HardwarePowerMode: UInt8, Sendable, CaseIterable {
    case standby = 0
    case lowPower = 1
    case nominal = 2
    case highPerformance = 3

    public var label: String {
        switch self {
        case .standby: return "STANDBY"
        case .lowPower: return "LOW-PWR"
        case .nominal: return "NOMINAL"
        case .highPerformance: return "HI-PERF"
        }
    }
}

/// Decoded 16-byte industrial BLE sensor telemetry frame (`ApexWire v1`).
public struct TelemetryPacket: Identifiable, Sendable, Equatable {
    public static let syncPreamble: UInt16 = 0x55AA
    public static let wireByteCount: Int = 16

    public static let schemaFields: [SchemaFieldHighlight] = [
        SchemaFieldHighlight(name: "Sync Preamble (0x55AA)", byteRange: 0..<2, role: .syncHeader),
        SchemaFieldHighlight(name: "Sequence Counter", byteRange: 2..<3, role: .sequence),
        SchemaFieldHighlight(name: "Status Bitmask", byteRange: 3..<4, role: .statusFlags),
        SchemaFieldHighlight(name: "IMU Accel XYZ (Int16 LE)", byteRange: 4..<10, role: .sensorData),
        SchemaFieldHighlight(name: "Temp / Batt / Rate", byteRange: 10..<14, role: .environment),
        SchemaFieldHighlight(name: "CRC-16/CCITT-FALSE", byteRange: 14..<16, role: .checksum)
    ]

    public let id: UUID
    public let timestamp: Date
    public let sequence: UInt8
    public let isL2CAPActive: Bool
    public let isIMUCalibrated: Bool
    public let powerMode: HardwarePowerMode
    public let accelX_g: Double
    public let accelY_g: Double
    public let accelZ_g: Double
    public let temperatureCelsius: Double
    public let batteryPercent: Int
    public let sampleRateHz: Int
    public let crcExpected: UInt16
    public let crcActual: UInt16
    public let isCRCValid: Bool
    public let rawBytes: Data

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        sequence: UInt8,
        isL2CAPActive: Bool,
        isIMUCalibrated: Bool,
        powerMode: HardwarePowerMode,
        accelX_g: Double,
        accelY_g: Double,
        accelZ_g: Double,
        temperatureCelsius: Double,
        batteryPercent: Int,
        sampleRateHz: Int,
        crcExpected: UInt16,
        crcActual: UInt16,
        isCRCValid: Bool,
        rawBytes: Data
    ) {
        self.id = id
        self.timestamp = timestamp
        self.sequence = sequence
        self.isL2CAPActive = isL2CAPActive
        self.isIMUCalibrated = isIMUCalibrated
        self.powerMode = powerMode
        self.accelX_g = accelX_g
        self.accelY_g = accelY_g
        self.accelZ_g = accelZ_g
        self.temperatureCelsius = temperatureCelsius
        self.batteryPercent = batteryPercent
        self.sampleRateHz = sampleRateHz
        self.crcExpected = crcExpected
        self.crcActual = crcActual
        self.isCRCValid = isCRCValid
        self.rawBytes = rawBytes
    }

    public var vectorMagnitudeG: Double {
        (accelX_g * accelX_g + accelY_g * accelY_g + accelZ_g * accelZ_g).squareRoot()
    }
}

/// Zero-copy decoder and encoder for `ApexWire v1` 16-byte industrial telemetry frames.
public enum TelemetryPacketCodec: Sendable {
    /// Decodes a raw 16-byte `ApexWire v1` frame, validating sync preamble `0x55AA` and CRC-16.
    public static func decode(
        _ data: Data,
        timestamp: Date = Date(),
        requireValidCRC: Bool = false
    ) throws -> TelemetryPacket {
        var reader = BinaryByteReader(data: data)

        let preamble = try reader.readUInt16(endianness: .big)
        guard preamble == TelemetryPacket.syncPreamble else {
            throw BinaryByteReader.ByteReaderError.invalidSyncPreamble(
                expected: TelemetryPacket.syncPreamble,
                actual: preamble
            )
        }

        let sequence = try reader.readUInt8()
        _ = try reader.readUInt8() // advance past status flags, inspected via bitmask extraction below

        let l2capBit = try reader.extractBits(byteOffset: 3, bitOffset: 0, bitWidth: 1) == 1
        let calibratedBit = try reader.extractBits(byteOffset: 3, bitOffset: 1, bitWidth: 1) == 1
        let powerModeRaw = try reader.extractBits(byteOffset: 3, bitOffset: 2, bitWidth: 2)
        let powerMode = HardwarePowerMode(rawValue: powerModeRaw) ?? .nominal

        let rawX = try reader.readInt16(endianness: .little)
        let rawY = try reader.readInt16(endianness: .little)
        let rawZ = try reader.readInt16(endianness: .little)
        let rawTemp = try reader.readInt16(endianness: .little)
        let battery = Int(min(100, try reader.readUInt8()))
        let rateCode = try reader.readUInt8()
        let actualCRC = try reader.readUInt16(endianness: .little)

        let crcResult = CRC16.verifyCCITTFrame(data.prefix(TelemetryPacket.wireByteCount), endianness: .little)
        if requireValidCRC && !crcResult.isValid {
            throw BinaryByteReader.ByteReaderError.invalidChecksum(
                expected: crcResult.expected,
                actual: actualCRC
            )
        }

        let hz: Int
        switch rateCode {
        case 1: hz = 50
        case 2: hz = 100
        case 3: hz = 200
        default: hz = 100
        }

        return TelemetryPacket(
            timestamp: timestamp,
            sequence: sequence,
            isL2CAPActive: l2capBit,
            isIMUCalibrated: calibratedBit,
            powerMode: powerMode,
            accelX_g: Double(rawX) / 1000.0,
            accelY_g: Double(rawY) / 1000.0,
            accelZ_g: Double(rawZ) / 1000.0,
            temperatureCelsius: Double(rawTemp) / 100.0,
            batteryPercent: battery,
            sampleRateHz: hz,
            crcExpected: crcResult.expected,
            crcActual: actualCRC,
            isCRCValid: crcResult.isValid,
            rawBytes: Data(data.prefix(TelemetryPacket.wireByteCount))
        )
    }

    /// Encodes a deterministic 16-byte `ApexWire v1` packet with valid CRC-16/CCITT-FALSE.
    public static func encode(
        sequence: UInt8,
        isL2CAPActive: Bool = true,
        isIMUCalibrated: Bool = true,
        powerMode: HardwarePowerMode = .highPerformance,
        accelX_g: Double,
        accelY_g: Double,
        accelZ_g: Double,
        temperatureCelsius: Double,
        batteryPercent: Int,
        sampleRateHz: Int = 100
    ) -> Data {
        var buffer = Data(capacity: TelemetryPacket.wireByteCount)

        // 0..1: Sync 0x55AA (Big Endian)
        buffer.append(0x55)
        buffer.append(0xAA)

        // 2: Sequence
        buffer.append(sequence)

        // 3: Status Bitmask
        var flags: UInt8 = 0
        if isL2CAPActive { flags |= (1 << 0) }
        if isIMUCalibrated { flags |= (1 << 1) }
        flags |= (powerMode.rawValue & 0b11) << 2
        buffer.append(flags)

        // 4..9: Accel X/Y/Z Int16 LE (milli-g)
        appendInt16LE(Int16(clamping: Int((accelX_g * 1000.0).rounded())), to: &buffer)
        appendInt16LE(Int16(clamping: Int((accelY_g * 1000.0).rounded())), to: &buffer)
        appendInt16LE(Int16(clamping: Int((accelZ_g * 1000.0).rounded())), to: &buffer)

        // 10..11: Temperature Int16 LE (centi-Celsius)
        appendInt16LE(Int16(clamping: Int((temperatureCelsius * 100.0).rounded())), to: &buffer)

        // 12: Battery %
        buffer.append(UInt8(clamping: batteryPercent))

        // 13: Sample Rate Code
        let rateCode: UInt8 = sampleRateHz >= 200 ? 3 : (sampleRateHz <= 50 ? 1 : 2)
        buffer.append(rateCode)

        // 14..15: CRC-16/CCITT-FALSE (Little Endian)
        let crc = CRC16.ccittFalse(buffer)
        appendUInt16LE(crc, to: &buffer)

        return buffer
    }

    /// Computes exact packet loss statistics across a sequence of `UInt8` wrapping counters.
    public static func calculateSequenceLoss(sequences: [UInt8]) -> (expected: Int, received: Int, dropped: Int, dropRatePercent: Double) {
        guard let first = sequences.first, sequences.count > 1 else {
            return (sequences.count, sequences.count, 0, 0.0)
        }
        var expected = 1
        var previous = first
        for current in sequences.dropFirst() {
            let delta = Int((current &- previous))
            expected += max(1, delta)
            previous = current
        }
        let received = sequences.count
        let dropped = max(0, expected - received)
        let rate = expected > 0 ? (Double(dropped) / Double(expected)) * 100.0 : 0.0
        return (expected, received, dropped, rate)
    }

    private static func appendInt16LE(_ value: Int16, to data: inout Data) {
        appendUInt16LE(UInt16(bitPattern: value), to: &data)
    }

    private static func appendUInt16LE(_ value: UInt16, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}
