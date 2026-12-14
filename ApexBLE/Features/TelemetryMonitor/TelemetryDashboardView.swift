import ApexBLECore
import SwiftData
import SwiftUI

/// Screen 4: High-Frequency IMU Telemetry Monitor, Link-Layer Health, Live Activity Projection,
/// and Persisted Session Logs.
public struct TelemetryDashboardView: View {
    let scannerVM: ScannerViewModel
    let telemetryVM: TelemetryPipelineViewModel
    let liveActivityManager: LiveActivityManager

    @Query(sort: \SessionLog.startedAt, order: .reverse) private var sessionLogs: [SessionLog]

    public init(
        scannerVM: ScannerViewModel,
        telemetryVM: TelemetryPipelineViewModel,
        liveActivityManager: LiveActivityManager
    ) {
        self.scannerVM = scannerVM
        self.telemetryVM = telemetryVM
        self.liveActivityManager = liveActivityManager
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    kpiGrid
                    imuOscilloscopePanel
                    throughputChartPanel
                    liveActivityCard
                    sessionHistorySection
                }
                .padding(14)
            }
        }
        .background(AvionicsColors.obsidianVoid.ignoresSafeArea())
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("TELEMETRY MONITOR // 60FPS PIPELINE")
                    .font(AvionicsTypography.microTag(11))
                    .foregroundStyle(AvionicsColors.readoutPrimary)
                    .tracking(1.0)
                Text("CRC-16 VALID: \(telemetryVM.crcValidCount)  •  ERR: \(telemetryVM.crcErrorCount)")
                    .font(AvionicsTypography.hexMono(10))
                    .foregroundStyle(telemetryVM.crcErrorCount > 0 ? AvionicsColors.criticalRed : AvionicsColors.phosphorGreen)
            }
            Spacer()
            TelemetryPillTag("\(telemetryVM.packetFrequencyHz) HZ", color: AvionicsColors.aviationAmber)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AvionicsColors.instrumentPanel)
        .overlay(alignment: .bottom) {
            Rectangle().fill(AvionicsColors.bezelLine).frame(height: 1)
        }
    }

    private var kpiGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            AvionicsMetricTile(
                label: "THROUGHPUT",
                value: String(format: "%.2f KB/s", telemetryVM.currentThroughputKBps),
                accent: AvionicsColors.phosphorGreen
            )
            AvionicsMetricTile(
                label: "PACKET DROP RATE",
                value: String(format: "%.2f%% (%d)", telemetryVM.packetLossPercent, telemetryVM.droppedPacketsCount),
                accent: telemetryVM.packetLossPercent > 2.0 ? AvionicsColors.criticalRed : AvionicsColors.readoutPrimary
            )
            AvionicsMetricTile(
                label: "BOARD TEMPERATURE",
                value: String(format: "%.2f °C", telemetryVM.latestPacket?.temperatureCelsius ?? 0.0),
                accent: AvionicsColors.aviationAmber
            )
            AvionicsMetricTile(
                label: "VECTOR MAGNITUDE",
                value: String(format: "%.3f g", telemetryVM.latestPacket?.vectorMagnitudeG ?? 0.0),
                accent: AvionicsColors.cryoCyan
            )
        }
    }

    private var imuOscilloscopePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("3-AXIS IMU ACCELEROMETER (X: GREEN / Y: CYAN)")
                    .font(AvionicsTypography.microTag(10))
                    .foregroundStyle(AvionicsColors.readoutMuted)
                Spacer()
                if let p = telemetryVM.latestPacket {
                    Text(String(format: "Z: %+.2fg", p.accelZ_g))
                        .font(AvionicsTypography.hexMono(10))
                        .foregroundStyle(AvionicsColors.aviationAmber)
                }
            }

            RealtimeTelemetryChart(
                samples: telemetryVM.accelXSeries,
                secondarySamples: telemetryVM.accelYSeries,
                lineColor: AvionicsColors.phosphorGreen,
                secondaryColor: AvionicsColors.cryoCyan,
                valueRange: -1.8...1.8,
                unitSuffix: "g",
                height: 185
            )
        }
        .padding(12)
        .avionicsPanel()
    }

    private var throughputChartPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("BANDWIDTH ENVELOPE (KB/s)")
                .font(AvionicsTypography.microTag(10))
                .foregroundStyle(AvionicsColors.readoutMuted)

            RealtimeTelemetryChart(
                samples: telemetryVM.throughputSeries,
                lineColor: AvionicsColors.aviationAmber,
                valueRange: 0...max(5.0, telemetryVM.peakThroughputKBps * 1.25),
                unitSuffix: "KB/s",
                height: 120
            )
        }
        .padding(12)
        .avionicsPanel()
    }

    private var liveActivityCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("LOCK SCREEN & DYNAMIC ISLAND (ACTIVITYKIT)")
                        .font(AvionicsTypography.microTag(10))
                        .foregroundStyle(AvionicsColors.readoutMuted)
                    Text(liveActivityManager.lastStatusMessage)
                        .font(AvionicsTypography.hexMono(11))
                        .foregroundStyle(liveActivityManager.isActivityActive ? AvionicsColors.phosphorGreen : AvionicsColors.readoutPrimary)
                }
                Spacer()
                Button {
                    scannerVM.toggleLiveActivity()
                } label: {
                    Text(liveActivityManager.isActivityActive ? "STOP" : "START")
                        .font(AvionicsTypography.microTag(10))
                        .foregroundStyle(liveActivityManager.isActivityActive ? AvionicsColors.criticalRed : AvionicsColors.obsidianVoid)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(liveActivityManager.isActivityActive ? AvionicsColors.criticalRed.opacity(0.15) : AvionicsColors.phosphorGreen)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .avionicsPanel()
    }

    private var sessionHistorySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("RECORDED TELEMETRY SESSIONS (\(sessionLogs.count))")
                .font(AvionicsTypography.microTag(10))
                .foregroundStyle(AvionicsColors.readoutMuted)

            if sessionLogs.isEmpty {
                Text("Disconnect an active peripheral stream to archive session telemetry into SwiftData.")
                    .font(AvionicsTypography.hexMono(11))
                    .foregroundStyle(AvionicsColors.readoutMuted)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .avionicsPanel()
            } else {
                ForEach(sessionLogs.prefix(5)) { log in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(log.peripheralName)
                                .font(AvionicsTypography.cockpitHeader(13))
                                .foregroundStyle(AvionicsColors.readoutPrimary)
                            Text("\(log.totalPackets) pkts • RSSI \(log.averageRSSI) dBm • Loss \(String(format: "%.2f%%", log.packetLossPercent))")
                                .font(AvionicsTypography.hexMono(10))
                                .foregroundStyle(AvionicsColors.readoutMuted)
                        }
                        Spacer()
                        Text(String(format: "%.1f KB/s", log.peakThroughputKBps))
                            .font(AvionicsTypography.hexMono(12))
                            .foregroundStyle(AvionicsColors.phosphorGreen)
                    }
                    .padding(10)
                    .avionicsPanel()
                }
            }
        }
    }
}
