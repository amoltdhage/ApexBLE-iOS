import ApexBLECore
import Foundation
import Observation

/// ViewModel backing the Hex Stream & Raw Payload Inspector screen.
@Observable
@MainActor
public final class HexStreamViewModel {
    public struct HexRow: Identifiable, Sendable {
        public let id: UUID
        public let offsetLabel: String
        public let timestamp: Date
        public let characteristicUUID: String
        public let direction: PacketDirection
        public let bytes: [UInt8]
        public let asciiPreview: String
        public let decoded: TelemetryPacket?

        public init(packet: CapturedPacket, indexOffset: Int) {
            self.id = packet.id
            self.offsetLabel = String(format: "0x%04X", (indexOffset * 16) & 0xFFFF)
            self.timestamp = packet.timestamp
            self.characteristicUUID = packet.characteristicUUID
            self.direction = packet.direction
            self.bytes = Array(packet.payload)
            self.asciiPreview = packet.payload.map { byte in
                (32...126).contains(byte) ? String(UnicodeScalar(byte)) : "."
            }.joined()
            self.decoded = try? TelemetryPacketCodec.decode(packet.payload, timestamp: packet.timestamp)
        }
    }

    public private(set) var rows: [HexRow] = []
    public private(set) var selectedRow: HexRow?
    public private(set) var isFrozen: Bool = false
    public private(set) var exportedPCAPURL: URL?
    public private(set) var exportStatusMessage: String?

    private let bleActor: BLECentralActor
    private var streamTask: Task<Void, Never>?
    private var capturedPackets: [CapturedPacket] = []
    private var sequenceIndex: Int = 0
    private var pendingPackets: [CapturedPacket] = []
    private var flushTask: Task<Void, Never>?

    public init(bleActor: BLECentralActor) {
        self.bleActor = bleActor
    }

    public func startObserving() {
        guard streamTask == nil else { return }

        // Hydrate initial ring buffer snapshot immediately
        let initial = bleActor.packetRingBuffer.latest(40)
        for packet in initial {
            appendPacket(packet)
        }

        streamTask = Task { [weak self] in
            guard let self else { return }
            let stream = await bleActor.packetStream()
            for await packet in stream {
                guard !Task.isCancelled else { break }
                if !self.isFrozen {
                    self.pendingPackets.append(packet)
                }
            }
        }

        flushTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard let self else { break }
                self.flushPending()
            }
        }
    }

    public func toggleFreeze() {
        isFrozen.toggle()
        if !isFrozen {
            let latest = bleActor.packetRingBuffer.latest(40)
            rows.removeAll()
            capturedPackets.removeAll()
            sequenceIndex = 0
            for packet in latest {
                appendPacket(packet)
            }
        }
    }

    public func selectRow(_ row: HexRow) {
        selectedRow = row
    }

    public func exportPCAP() {
        let source = capturedPackets.isEmpty ? bleActor.packetRingBuffer.snapshot() : capturedPackets
        do {
            let url = try PCAPExporter.writeTemporaryCapture(packets: source)
            exportedPCAPURL = url
            exportStatusMessage = "Exported \(source.count) frames -> \(url.lastPathComponent)"
        } catch {
            exportStatusMessage = "PCAP export failed: \(error.localizedDescription)"
        }
    }

    public func injectWrite(hexString: String, characteristicUUID: String = ApexGATTUUID.configRegisterChar) {
        guard let data = Self.parseHexBytes(hexString), !data.isEmpty else {
            exportStatusMessage = "Invalid hex bytes (example: 02 01)"
            return
        }
        Task {
            await bleActor.writeCharacteristic(uuid: characteristicUUID, data: data, withResponse: true)
            self.exportStatusMessage = "Injected \(data.count) byte(s) to 0x\(characteristicUUID)"
        }
    }

    public static func parseHexBytes(_ input: String) -> Data? {
        let cleaned = input
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined()

        guard !cleaned.isEmpty, cleaned.count.isMultiple(of: 2) else { return nil }
        var data = Data(capacity: cleaned.count / 2)
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let next = cleaned.index(idx, offsetBy: 2)
            guard let byte = UInt8(cleaned[idx..<next], radix: 16) else { return nil }
            data.append(byte)
            idx = next
        }
        return data
    }

    private func flushPending() {
        guard !pendingPackets.isEmpty, !isFrozen else { return }
        let batch = pendingPackets
        pendingPackets.removeAll(keepingCapacity: true)
        for packet in batch.suffix(20) {
            appendPacket(packet)
        }
    }

    private func appendPacket(_ packet: CapturedPacket) {
        capturedPackets.append(packet)
        if capturedPackets.count > 256 {
            capturedPackets.removeFirst(capturedPackets.count - 256)
        }

        let row = HexRow(packet: packet, indexOffset: sequenceIndex)
        sequenceIndex += 1
        rows.insert(row, at: 0)
        if rows.count > 60 {
            rows.removeLast(rows.count - 60)
        }
        if selectedRow == nil || !isFrozen {
            selectedRow = rows.first
        }
    }
}
