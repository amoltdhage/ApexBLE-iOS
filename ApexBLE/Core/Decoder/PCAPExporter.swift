import Foundation

/// Exports captured BLE GATT and L2CAP telemetry frames to standard libpcap (`.pcap`) format
/// inspectable in Wireshark (`DLT_USER0`, link-layer type `147`).
public enum PCAPExporter: Sendable {
    public static let magicNumber: UInt32 = 0xA1B2C3D4
    public static let versionMajor: UInt16 = 2
    public static let versionMinor: UInt16 = 4
    public static let linkTypeUser0: UInt32 = 147

    /// Serializes an array of `CapturedPacket` records into a valid `.pcap` binary blob.
    public static func serialize(packets: [CapturedPacket]) -> Data {
        var output = Data(capacity: 24 + packets.count * 48)

        // 24-byte libpcap Global Header (little-endian host order)
        appendUInt32LE(magicNumber, to: &output)
        appendUInt16LE(versionMajor, to: &output)
        appendUInt16LE(versionMinor, to: &output)
        appendInt32LE(0, to: &output)          // thiszone (UTC)
        appendUInt32LE(0, to: &output)         // sigfigs
        appendUInt32LE(65535, to: &output)     // snaplen
        appendUInt32LE(linkTypeUser0, to: &output)

        for packet in packets {
            let epoch = packet.timestamp.timeIntervalSince1970
            let seconds = UInt32(max(0, floor(epoch)))
            let microseconds = UInt32(max(0, min(999_999, (epoch - floor(epoch)) * 1_000_000.0)))

            // Encapsulate a compact 4-byte ApexBLE metadata tag + raw BLE payload
            var frame = Data(capacity: 4 + packet.payload.count)
            let directionTag: UInt8 = packet.direction == .outboundWrite ? 0x01 : 0x00
            let channelTag: UInt8 = packet.direction == .inboundL2CAP ? 0x02 : 0x01
            frame.append(directionTag)
            frame.append(channelTag)
            appendUInt16LE(UInt16(clamping: packet.payload.count), to: &frame)
            frame.append(packet.payload)

            let length = UInt32(frame.count)
            appendUInt32LE(seconds, to: &output)
            appendUInt32LE(microseconds, to: &output)
            appendUInt32LE(length, to: &output) // incl_len
            appendUInt32LE(length, to: &output) // orig_len
            output.append(frame)
        }

        return output
    }

    /// Writes a `.pcap` capture file to the temporary directory and returns its URL for sharing.
    public static func writeTemporaryCapture(
        packets: [CapturedPacket],
        filenamePrefix: String = "ApexBLE_Capture"
    ) throws -> URL {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withYear, .withMonth, .withDay, .withTime]
        let stamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(filenamePrefix)_\(stamp).pcap")
        let data = serialize(packets: packets)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func appendUInt16LE(_ value: UInt16, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32LE(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendInt32LE(_ value: Int32, to data: inout Data) {
        appendUInt32LE(UInt32(bitPattern: value), to: &data)
    }
}
