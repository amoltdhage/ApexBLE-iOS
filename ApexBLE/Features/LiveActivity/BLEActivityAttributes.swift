import ActivityKit
import Foundation

/// Shared ActivityKit model used by both the `ApexBLE` app target and `ApexBLEWidgets` extension.
public struct BLEActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var peripheralName: String
        public var throughputKBps: Double
        public var packetRateHz: Int
        public var rssi: Int
        public var batteryLevel: Int
        public var packetLossPercent: Double
        public var isStreaming: Bool

        public init(
            peripheralName: String,
            throughputKBps: Double,
            packetRateHz: Int,
            rssi: Int,
            batteryLevel: Int,
            packetLossPercent: Double,
            isStreaming: Bool
        ) {
            self.peripheralName = peripheralName
            self.throughputKBps = throughputKBps
            self.packetRateHz = packetRateHz
            self.rssi = rssi
            self.batteryLevel = batteryLevel
            self.packetLossPercent = packetLossPercent
            self.isStreaming = isStreaming
        }

        public var hasLinkWarning: Bool {
            packetLossPercent > 2.0 || rssi < -85
        }
    }

    public var peripheralUUID: String

    public init(peripheralUUID: String) {
        self.peripheralUUID = peripheralUUID
    }
}
