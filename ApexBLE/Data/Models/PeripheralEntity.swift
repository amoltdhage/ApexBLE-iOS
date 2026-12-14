import Foundation
import SwiftData

@Model
public final class PeripheralEntity {
    @Attribute(.unique) public var peripheralID: UUID
    public var name: String
    public var hardwareProfile: String
    public var lastRSSI: Int
    public var negotiatedMTU: Int
    public var l2capSupported: Bool
    public var lastConnectedAt: Date
    public var totalSessions: Int

    public init(
        peripheralID: UUID,
        name: String,
        hardwareProfile: String,
        lastRSSI: Int,
        negotiatedMTU: Int,
        l2capSupported: Bool,
        lastConnectedAt: Date = Date(),
        totalSessions: Int = 1
    ) {
        self.peripheralID = peripheralID
        self.name = name
        self.hardwareProfile = hardwareProfile
        self.lastRSSI = lastRSSI
        self.negotiatedMTU = negotiatedMTU
        self.l2capSupported = l2capSupported
        self.lastConnectedAt = lastConnectedAt
        self.totalSessions = totalSessions
    }
}
