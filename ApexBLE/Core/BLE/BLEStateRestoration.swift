import Foundation

/// Snapshot persisted across iOS background termination and CoreBluetooth state restoration.
public struct BLERestorationSnapshot: Codable, Sendable, Equatable {
    public let restoreIdentifier: String
    public let lastPeripheralID: UUID?
    public let lastPeripheralName: String?
    public let subscribedCharacteristics: [String]
    public let lastRestoredAt: Date?
    public let restorationCount: Int
    public let notes: String

    public init(
        restoreIdentifier: String = BLEStateRestorationStore.defaultRestoreIdentifier,
        lastPeripheralID: UUID? = nil,
        lastPeripheralName: String? = nil,
        subscribedCharacteristics: [String] = [],
        lastRestoredAt: Date? = nil,
        restorationCount: Int = 0,
        notes: String = "Awaiting CBCentralManagerOptionRestoreIdentifierKey lifecycle event"
    ) {
        self.restoreIdentifier = restoreIdentifier
        self.lastPeripheralID = lastPeripheralID
        self.lastPeripheralName = lastPeripheralName
        self.subscribedCharacteristics = subscribedCharacteristics
        self.lastRestoredAt = lastRestoredAt
        self.restorationCount = restorationCount
        self.notes = notes
    }
}

/// Manages CoreBluetooth state restoration metadata and rehydration audit trails.
public actor BLEStateRestorationStore {
    public static let defaultRestoreIdentifier = "com.apexble.central.restore-id"

    private let defaultsKey = "com.apexble.restoration.snapshot.v1"
    private let userDefaults: UserDefaults
    private var snapshot: BLERestorationSnapshot

    public init(suiteName: String? = nil) {
        if let suiteName, let suiteDefaults = UserDefaults(suiteName: suiteName) {
            self.userDefaults = suiteDefaults
        } else {
            self.userDefaults = .standard
        }
        if let data = self.userDefaults.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(BLERestorationSnapshot.self, from: data) {
            self.snapshot = decoded
        } else {
            self.snapshot = BLERestorationSnapshot()
        }
    }

    public func currentSnapshot() -> BLERestorationSnapshot {
        snapshot
    }

    public func recordActivePeripheral(id: UUID, name: String) {
        snapshot = BLERestorationSnapshot(
            restoreIdentifier: snapshot.restoreIdentifier,
            lastPeripheralID: id,
            lastPeripheralName: name,
            subscribedCharacteristics: snapshot.subscribedCharacteristics,
            lastRestoredAt: snapshot.lastRestoredAt,
            restorationCount: snapshot.restorationCount,
            notes: "Active link tracked for background state restoration"
        )
        persist()
    }

    public func recordSubscribedCharacteristic(_ uuid: String, enabled: Bool) {
        var set = Set(snapshot.subscribedCharacteristics)
        if enabled {
            set.insert(uuid.uppercased())
        } else {
            set.remove(uuid.uppercased())
        }
        snapshot = BLERestorationSnapshot(
            restoreIdentifier: snapshot.restoreIdentifier,
            lastPeripheralID: snapshot.lastPeripheralID,
            lastPeripheralName: snapshot.lastPeripheralName,
            subscribedCharacteristics: Array(set).sorted(),
            lastRestoredAt: snapshot.lastRestoredAt,
            restorationCount: snapshot.restorationCount,
            notes: snapshot.notes
        )
        persist()
    }

    public func recordWillRestoreState(
        restoredPeripheralIDs: [UUID],
        restoredScanServices: [String],
        simulated: Bool = false
    ) -> BLERestorationSnapshot {
        let primaryID = restoredPeripheralIDs.first ?? snapshot.lastPeripheralID
        let origin = simulated ? "Simulated" : "CoreBluetooth willRestoreState"
        let summary = "\(origin): recovered \(restoredPeripheralIDs.count) peripheral(s), \(restoredScanServices.count) scan service(s), \(snapshot.subscribedCharacteristics.count) notify subscription(s)."
        snapshot = BLERestorationSnapshot(
            restoreIdentifier: snapshot.restoreIdentifier,
            lastPeripheralID: primaryID,
            lastPeripheralName: snapshot.lastPeripheralName,
            subscribedCharacteristics: snapshot.subscribedCharacteristics,
            lastRestoredAt: Date(),
            restorationCount: snapshot.restorationCount + 1,
            notes: summary
        )
        persist()
        return snapshot
    }

    public func clear() {
        snapshot = BLERestorationSnapshot()
        userDefaults.removeObject(forKey: defaultsKey)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(snapshot) {
            userDefaults.set(data, forKey: defaultsKey)
        }
    }
}
