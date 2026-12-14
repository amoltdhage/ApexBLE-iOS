import Foundation
import SwiftData

@Model
public final class SessionLog {
    public var id: UUID
    public var peripheralID: UUID
    public var peripheralName: String
    public var startedAt: Date
    public var endedAt: Date?
    public var peakThroughputKBps: Double
    public var averageRSSI: Int
    public var totalPackets: Int
    public var droppedPackets: Int
    public var crcErrorCount: Int
    public var negotiatedMTU: Int

    public init(
        id: UUID = UUID(),
        peripheralID: UUID,
        peripheralName: String,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        peakThroughputKBps: Double = 0,
        averageRSSI: Int = -50,
        totalPackets: Int = 0,
        droppedPackets: Int = 0,
        crcErrorCount: Int = 0,
        negotiatedMTU: Int = 247
    ) {
        self.id = id
        self.peripheralID = peripheralID
        self.peripheralName = peripheralName
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.peakThroughputKBps = peakThroughputKBps
        self.averageRSSI = averageRSSI
        self.totalPackets = totalPackets
        self.droppedPackets = droppedPackets
        self.crcErrorCount = crcErrorCount
        self.negotiatedMTU = negotiatedMTU
    }

    public var packetLossPercent: Double {
        let expected = totalPackets + droppedPackets
        guard expected > 0 else { return 0 }
        return (Double(droppedPackets) / Double(expected)) * 100.0
    }
}
