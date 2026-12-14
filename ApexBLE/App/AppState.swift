import ApexBLECore
import Foundation
import Observation
import SwiftData

/// Root application dependency container wiring the actor-isolated BLE engine,
/// Combine telemetry pipeline, Live Activity manager, and feature view models.
@Observable
@MainActor
public final class AppState {
    public enum CockpitTab: Hashable {
        case cockpit
        case hexStream
        case gattTree
        case telemetry
    }

    public var selectedTab: CockpitTab = .cockpit

    public let modelContainer: ModelContainer
    public let bleActor: BLECentralActor
    public let liveActivityManager: LiveActivityManager
    public let telemetryVM: TelemetryPipelineViewModel
    public let scannerVM: ScannerViewModel
    public let hexStreamVM: HexStreamViewModel

    public init(inMemoryPersistence: Bool = false) {
        let container = SwiftDataContainer.makeContainer(inMemory: inMemoryPersistence)
        let actor = BLECentralActor()
        let activityManager = LiveActivityManager()
        let telemetry = TelemetryPipelineViewModel(bleActor: actor, liveActivityManager: activityManager)
        telemetry.attachModelContext(container.mainContext)

        self.modelContainer = container
        self.bleActor = actor
        self.liveActivityManager = activityManager
        self.telemetryVM = telemetry
        self.scannerVM = ScannerViewModel(
            bleActor: actor,
            telemetryVM: telemetry,
            liveActivityManager: activityManager
        )
        self.hexStreamVM = HexStreamViewModel(bleActor: actor)
    }
}
