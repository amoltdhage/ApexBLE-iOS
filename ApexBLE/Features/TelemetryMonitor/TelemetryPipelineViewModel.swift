import ApexBLECore
import Combine
import Foundation
import Observation
import SwiftData

/// Bridges actor-isolated `AsyncStream<CapturedPacket>` hardware ingestion into a
/// Combine backpressure pipeline (60fps UI throttling + 1s windowed throughput & loss telemetry).
@Observable
@MainActor
public final class TelemetryPipelineViewModel {
    // MARK: - Live Telemetry State
    public private(set) var currentThroughputKBps: Double = 0.0
    public private(set) var peakThroughputKBps: Double = 0.0
    public private(set) var packetFrequencyHz: Int = 0
    public private(set) var packetLossPercent: Double = 0.0
    public private(set) var totalPacketsReceived: Int = 0
    public private(set) var droppedPacketsCount: Int = 0
    public private(set) var crcValidCount: Int = 0
    public private(set) var crcErrorCount: Int = 0
    public private(set) var latestPacket: TelemetryPacket?

    // MARK: - Oscilloscope Waveform Buffers (Downsampled for 60fps Canvas)
    public private(set) var accelXSeries: [Double] = []
    public private(set) var accelYSeries: [Double] = []
    public private(set) var accelZSeries: [Double] = []
    public private(set) var throughputSeries: [Double] = []

    // MARK: - Dependencies
    private let bleActor: BLECentralActor
    private let liveActivityManager: LiveActivityManager
    private var modelContext: ModelContext?

    private let packetSubject = PassthroughSubject<(packet: CapturedPacket, decoded: TelemetryPacket?), Never>()
    private var cancellables = Set<AnyCancellable>()
    private var ingestionTask: Task<Void, Never>?
    private var lastSequence: UInt8?
    private var activeSessionStartedAt: Date?
    private var activeSessionPeripheralID: UUID?
    private var activeSessionPeripheralName: String = ""
    private var rssiSamples: [Int] = []

    public init(bleActor: BLECentralActor, liveActivityManager: LiveActivityManager) {
        self.bleActor = bleActor
        self.liveActivityManager = liveActivityManager
        configureCombinePipelines()
    }

    public func attachModelContext(_ context: ModelContext) {
        self.modelContext = context
    }

    public func beginIngestion(peripheralID: UUID, peripheralName: String) {
        stopIngestion(saveSession: false)
        resetCounters()
        activeSessionStartedAt = Date()
        activeSessionPeripheralID = peripheralID
        activeSessionPeripheralName = peripheralName

        ingestionTask = Task { [weak self] in
            guard let self else { return }
            let stream = await bleActor.packetStream()
            for await rawPacket in stream {
                guard !Task.isCancelled else { break }
                let decoded = try? TelemetryPacketCodec.decode(rawPacket.payload, timestamp: rawPacket.timestamp)
                self.packetSubject.send((rawPacket, decoded))
            }
        }
    }

    public func stopIngestion(saveSession: Bool = true) {
        ingestionTask?.cancel()
        ingestionTask = nil

        if saveSession, let peripheralID = activeSessionPeripheralID, let startedAt = activeSessionStartedAt {
            persistSessionLog(
                peripheralID: peripheralID,
                peripheralName: activeSessionPeripheralName,
                startedAt: startedAt
            )
        }
        activeSessionStartedAt = nil
        activeSessionPeripheralID = nil
    }

    public func recordRSSI(_ rssi: Int) {
        rssiSamples.append(rssi)
        if rssiSamples.count > 120 {
            rssiSamples.removeFirst()
        }
    }

    public func resetCounters() {
        currentThroughputKBps = 0
        peakThroughputKBps = 0
        packetFrequencyHz = 0
        packetLossPercent = 0
        totalPacketsReceived = 0
        droppedPacketsCount = 0
        crcValidCount = 0
        crcErrorCount = 0
        latestPacket = nil
        accelXSeries.removeAll(keepingCapacity: true)
        accelYSeries.removeAll(keepingCapacity: true)
        accelZSeries.removeAll(keepingCapacity: true)
        throughputSeries.removeAll(keepingCapacity: true)
        lastSequence = nil
        rssiSamples.removeAll(keepingCapacity: true)
    }

    // MARK: - Combine Reactive Pipelines
    private func configureCombinePipelines() {
        // Pipeline A: Throttle high-frequency sensor stream to 60Hz for smooth SwiftUI Canvas drawing
        packetSubject
            .compactMap(\.decoded)
            .throttle(for: .milliseconds(16), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] decoded in
                guard let self else { return }
                self.latestPacket = decoded
                self.appendWaveformSample(decoded)
            }
            .store(in: &cancellables)

        // Pipeline B: 1-second windowed aggregation for KB/s, Hz, CRC integrity, and sequence loss
        packetSubject
            .collect(.byTime(RunLoop.main, .seconds(1)))
            .sink { [weak self] window in
                guard let self else { return }
                self.processOneSecondWindow(window)
            }
            .store(in: &cancellables)
    }

    private func appendWaveformSample(_ packet: TelemetryPacket) {
        let maxWindow = 160
        accelXSeries.append(packet.accelX_g)
        accelYSeries.append(packet.accelY_g)
        accelZSeries.append(packet.accelZ_g)

        if accelXSeries.count > maxWindow { accelXSeries.removeFirst() }
        if accelYSeries.count > maxWindow { accelYSeries.removeFirst() }
        if accelZSeries.count > maxWindow { accelZSeries.removeFirst() }
    }

    private func processOneSecondWindow(_ window: [(packet: CapturedPacket, decoded: TelemetryPacket?)]) {
        guard !window.isEmpty else {
            currentThroughputKBps = 0
            packetFrequencyHz = 0
            return
        }

        let totalBytes = window.reduce(0) { $0 + $1.packet.payload.count }
        let kbps = Double(totalBytes) / 1024.0
        currentThroughputKBps = kbps
        peakThroughputKBps = max(peakThroughputKBps, kbps)
        packetFrequencyHz = window.count

        throughputSeries.append(kbps)
        if throughputSeries.count > 90 {
            throughputSeries.removeFirst()
        }

        for entry in window {
            totalPacketsReceived += 1
            if let decoded = entry.decoded {
                if decoded.isCRCValid {
                    crcValidCount += 1
                } else {
                    crcErrorCount += 1
                }
                if let prev = lastSequence {
                    let delta = Int(decoded.sequence &- prev)
                    if delta > 1 {
                        droppedPacketsCount += (delta - 1)
                    }
                }
                lastSequence = decoded.sequence
            }
        }

        let expectedTotal = totalPacketsReceived + droppedPacketsCount
        packetLossPercent = expectedTotal > 0 ? (Double(droppedPacketsCount) / Double(expectedTotal)) * 100.0 : 0.0

        let latestBattery = latestPacket?.batteryPercent ?? 94
        let avgRSSI = rssiSamples.last ?? -52
        if liveActivityManager.isActivityActive {
            Task {
                await liveActivityManager.updateIfNeeded(
                    peripheralName: activeSessionPeripheralName,
                    throughputKBps: kbps,
                    packetRateHz: packetFrequencyHz,
                    rssi: avgRSSI,
                    batteryLevel: latestBattery,
                    packetLossPercent: packetLossPercent,
                    isStreaming: true
                )
            }
        }
    }

    private func persistSessionLog(peripheralID: UUID, peripheralName: String, startedAt: Date) {
        guard let modelContext else { return }
        let avgRSSI = rssiSamples.isEmpty ? -52 : (rssiSamples.reduce(0, +) / rssiSamples.count)
        let log = SessionLog(
            peripheralID: peripheralID,
            peripheralName: peripheralName,
            startedAt: startedAt,
            endedAt: Date(),
            peakThroughputKBps: peakThroughputKBps,
            averageRSSI: avgRSSI,
            totalPackets: totalPacketsReceived,
            droppedPackets: droppedPacketsCount,
            crcErrorCount: crcErrorCount,
            negotiatedMTU: 247
        )
        modelContext.insert(log)
        try? modelContext.save()
    }
}
