import ActivityKit
import Foundation
import Observation

/// Coordinates iOS Lock Screen Live Activities and Dynamic Island telemetry projections.
@Observable
@MainActor
public final class LiveActivityManager {
    private final class ActivityHandle: @unchecked Sendable {
        let activity: Activity<BLEActivityAttributes>

        init(_ activity: Activity<BLEActivityAttributes>) {
            self.activity = activity
        }
    }

    public private(set) var isActivityActive: Bool = false
    public private(set) var lastStatusMessage: String = "Live Activity idle"

    private var currentHandle: ActivityHandle?
    private var lastUpdateTimestamp: Date = .distantPast

    public init() {}

    public func start(
        peripheralUUID: UUID,
        peripheralName: String,
        throughputKBps: Double,
        packetRateHz: Int,
        rssi: Int,
        batteryLevel: Int,
        packetLossPercent: Double
    ) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            lastStatusMessage = "Live Activities disabled in iOS Settings"
            return
        }

        let attributes = BLEActivityAttributes(peripheralUUID: peripheralUUID.uuidString)
        let state = BLEActivityAttributes.ContentState(
            peripheralName: peripheralName,
            throughputKBps: throughputKBps,
            packetRateHz: packetRateHz,
            rssi: rssi,
            batteryLevel: batteryLevel,
            packetLossPercent: packetLossPercent,
            isStreaming: true
        )

        do {
            let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30))
            let activity = try Activity.request(attributes: attributes, content: content, pushType: nil)
            currentHandle = ActivityHandle(activity)
            isActivityActive = true
            lastUpdateTimestamp = Date()
            lastStatusMessage = "Dynamic Island telemetry active"
        } catch {
            isActivityActive = false
            lastStatusMessage = "Live Activity unavailable: \(error.localizedDescription)"
        }
    }

    /// Throttles ActivityKit IPC updates to 1 Hz to respect iOS background energy budgets.
    public func updateIfNeeded(
        peripheralName: String,
        throughputKBps: Double,
        packetRateHz: Int,
        rssi: Int,
        batteryLevel: Int,
        packetLossPercent: Double,
        isStreaming: Bool
    ) async {
        guard let handle = currentHandle else { return }
        let now = Date()
        guard now.timeIntervalSince(lastUpdateTimestamp) >= 1.0 else { return }
        lastUpdateTimestamp = now

        let state = BLEActivityAttributes.ContentState(
            peripheralName: peripheralName,
            throughputKBps: throughputKBps,
            packetRateHz: packetRateHz,
            rssi: rssi,
            batteryLevel: batteryLevel,
            packetLossPercent: packetLossPercent,
            isStreaming: isStreaming
        )
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(20))
        await handle.activity.update(content)
    }

    public func stop() async {
        guard let handle = currentHandle else {
            isActivityActive = false
            return
        }
        currentHandle = nil
        isActivityActive = false
        let existing = handle.activity.content.state
        let finalState = BLEActivityAttributes.ContentState(
            peripheralName: existing.peripheralName,
            throughputKBps: 0,
            packetRateHz: 0,
            rssi: existing.rssi,
            batteryLevel: existing.batteryLevel,
            packetLossPercent: existing.packetLossPercent,
            isStreaming: false
        )
        await handle.activity.end(ActivityContent(state: finalState, staleDate: nil), dismissalPolicy: .immediate)
        lastStatusMessage = "Live Activity terminated"
    }
}
