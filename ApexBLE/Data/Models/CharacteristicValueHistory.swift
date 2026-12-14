import Foundation
import SwiftData

@Model
public final class CharacteristicValueHistory {
    public var id: UUID
    public var peripheralID: UUID
    public var characteristicUUID: String
    public var directionLabel: String
    public var payload: Data
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        peripheralID: UUID,
        characteristicUUID: String,
        directionLabel: String,
        payload: Data,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.peripheralID = peripheralID
        self.characteristicUUID = characteristicUUID
        self.directionLabel = directionLabel
        self.payload = payload
        self.timestamp = timestamp
    }
}
