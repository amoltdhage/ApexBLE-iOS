import ApexBLECore
import SwiftUI

/// Screen 1: Telemetry Cockpit & Scanner Console.
public struct ScannerCockpitView: View {
    @Bindable var scannerVM: ScannerViewModel
    let telemetryVM: TelemetryPipelineViewModel
    let liveActivityManager: LiveActivityManager
    let onOpenGraph: () -> Void

    @State private var showRestorationSheet = false
    @State private var showFaultSheet = false

    public init(
        scannerVM: ScannerViewModel,
        telemetryVM: TelemetryPipelineViewModel,
        liveActivityManager: LiveActivityManager,
        onOpenGraph: @escaping () -> Void
    ) {
        self.scannerVM = scannerVM
        self.telemetryVM = telemetryVM
        self.liveActivityManager = liveActivityManager
        self.onOpenGraph = onOpenGraph
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                CockpitHeaderBar(
                    connectionState: scannerVM.connectionState,
                    transportMode: scannerVM.transportMode,
                    onToggleMode: { scannerVM.toggleTransportMode() },
                    onOpenSettings: { showFaultSheet = true }
                )

                VStack(spacing: 14) {
                    connectedHardwarePanel
                    throughputOscilloscopePanel
                    discoveredSignalsPanel
                    bottomControlsRow
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
        }
        .background(AvionicsColors.obsidianVoid.ignoresSafeArea())
        .sheet(isPresented: $showRestorationSheet) {
            stateRestorationSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showFaultSheet) {
            faultInjectionSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    private var connectedHardwarePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("CONNECTED HARDWARE")
                    .font(AvionicsTypography.microTag(10))
                    .foregroundStyle(AvionicsColors.readoutMuted)
                    .tracking(1.0)
                Spacer()
                if scannerVM.connectionState.isConnected {
                    Button("DISCONNECT") {
                        scannerVM.disconnect()
                    }
                    .font(AvionicsTypography.microTag(10))
                    .foregroundStyle(AvionicsColors.criticalRed)
                }
            }

            if scannerVM.connectionState.isConnected {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        StatusLEDIndicator(isActive: true, color: AvionicsColors.phosphorGreen)
                        Text(scannerVM.linkMetrics.peripheralName)
                            .font(AvionicsTypography.cockpitHeader(16))
                            .foregroundStyle(AvionicsColors.readoutPrimary)
                        Spacer()
                        RSSISignalMeter(rssi: scannerVM.linkMetrics.rssi)
                    }

                    HStack(spacing: 8) {
                        TelemetryPillTag("MTU: \(scannerVM.linkMetrics.negotiatedMTU)B", color: AvionicsColors.cryoCyan)
                        if let psm = scannerVM.linkMetrics.l2capPSM, scannerVM.linkMetrics.l2capActive {
                            TelemetryPillTag(String(format: "L2CAP: 0x%04X", psm), color: AvionicsColors.cryoCyan)
                        }
                        TelemetryPillTag("SYNC: \(scannerVM.linkMetrics.targetSampleRateHz) HZ", color: AvionicsColors.aviationAmber)
                    }

                    HStack {
                        Text("UUID: \(scannerVM.linkMetrics.peripheralID?.uuidString.prefix(18) ?? "--")")
                            .font(AvionicsTypography.hexMono(11))
                            .foregroundStyle(AvionicsColors.readoutMuted)
                        Spacer()
                        Button(action: { scannerVM.toggleLiveActivity() }) {
                            Label(
                                liveActivityManager.isActivityActive ? "LIVE ISLAND ON" : "PIN TO ISLAND",
                                systemImage: "iphone.radiowaves.left.and.right"
                            )
                            .font(AvionicsTypography.microTag(10))
                            .foregroundStyle(liveActivityManager.isActivityActive ? AvionicsColors.phosphorGreen : AvionicsColors.aviationAmber)
                        }
                    }
                }
                .padding(14)
                .avionicsPanel(borderColor: AvionicsColors.phosphorGreen.opacity(0.45))
            } else {
                HStack(spacing: 10) {
                    StatusLEDIndicator(isActive: false)
                    Text("No active peripheral link. Select a node below to initiate GATT & L2CAP streaming.")
                        .font(AvionicsTypography.cockpitHeader(13))
                        .foregroundStyle(AvionicsColors.readoutMuted)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .avionicsPanel()
            }
        }
    }

    private var throughputOscilloscopePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("REAL-TIME THROUGHPUT OSCILLOSCOPE (\(telemetryVM.packetFrequencyHz) HZ)")
                    .font(AvionicsTypography.microTag(10))
                    .foregroundStyle(AvionicsColors.readoutMuted)
                    .tracking(0.8)
                Spacer()
                Button("DETAIL >", action: onOpenGraph)
                    .font(AvionicsTypography.microTag(10))
                    .foregroundStyle(AvionicsColors.cryoCyan)
            }

            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "%.2f KB/s", telemetryVM.currentThroughputKBps))
                            .font(AvionicsTypography.gaugeHero(24))
                            .foregroundStyle(AvionicsColors.phosphorGreen)
                        Text(String(format: "Peak: %.2f KB/s", telemetryVM.peakThroughputKBps))
                            .font(AvionicsTypography.hexMono(11))
                            .foregroundStyle(AvionicsColors.readoutMuted)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(String(format: "DROP: %.2f%%", telemetryVM.packetLossPercent))
                            .font(AvionicsTypography.metricReadout(14))
                            .foregroundStyle(telemetryVM.packetLossPercent > 2.0 ? AvionicsColors.criticalRed : AvionicsColors.readoutPrimary)
                        Text("CRC ERR: \(telemetryVM.crcErrorCount)")
                            .font(AvionicsTypography.hexMono(11))
                            .foregroundStyle(telemetryVM.crcErrorCount > 0 ? AvionicsColors.criticalRed : AvionicsColors.readoutMuted)
                    }
                }

                RealtimeTelemetryChart(
                    samples: telemetryVM.accelXSeries,
                    secondarySamples: telemetryVM.accelYSeries,
                    lineColor: AvionicsColors.phosphorGreen,
                    secondaryColor: AvionicsColors.cryoCyan,
                    valueRange: -1.8...1.8,
                    unitSuffix: "g",
                    height: 155
                )
            }
            .padding(12)
            .avionicsPanel()
        }
    }

    private var discoveredSignalsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("DISCOVERED SIGNALS (\(scannerVM.discoveredPeripherals.count))")
                    .font(AvionicsTypography.microTag(10))
                    .foregroundStyle(AvionicsColors.readoutMuted)
                    .tracking(0.8)
                Spacer()
                if scannerVM.connectionState == .scanning {
                    Text("ACTIVE SWEEP")
                        .font(AvionicsTypography.microTag(10))
                        .foregroundStyle(AvionicsColors.aviationAmber)
                }
            }

            if scannerVM.discoveredPeripherals.isEmpty {
                Text("Scanning RF spectrum for BLE peripherals...")
                    .font(AvionicsTypography.hexMono(12))
                    .foregroundStyle(AvionicsColors.readoutMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .avionicsPanel()
            } else {
                VStack(spacing: 8) {
                    ForEach(scannerVM.discoveredPeripherals) { device in
                        let isLinked = scannerVM.linkMetrics.peripheralID == device.id && scannerVM.connectionState.isConnected
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(device.name)
                                        .font(AvionicsTypography.cockpitHeader(14))
                                        .foregroundStyle(AvionicsColors.readoutPrimary)
                                    if device.l2capSupported {
                                        TelemetryPillTag("L2CAP", color: AvionicsColors.cryoCyan)
                                    }
                                }
                                Text("\(device.hardwareProfile) • MTU \(device.mtuEstimate)B")
                                    .font(AvionicsTypography.hexMono(11))
                                    .foregroundStyle(AvionicsColors.readoutMuted)
                                    .lineLimit(1)
                            }

                            Spacer()

                            RSSISignalMeter(rssi: device.rssi)

                            Button {
                                if isLinked {
                                    scannerVM.disconnect()
                                } else {
                                    scannerVM.connect(to: device)
                                }
                            } label: {
                                Text(isLinked ? "LINKED" : "CONNECT")
                                    .font(AvionicsTypography.microTag(10))
                                    .foregroundStyle(isLinked ? AvionicsColors.obsidianVoid : AvionicsColors.aviationAmber)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(isLinked ? AvionicsColors.phosphorGreen : AvionicsColors.aviationAmber.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(isLinked ? AvionicsColors.phosphorGreen : AvionicsColors.aviationAmber.opacity(0.6), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .avionicsPanel(borderColor: isLinked ? AvionicsColors.phosphorGreen.opacity(0.5) : AvionicsColors.bezelLine)
                    }
                }
            }
        }
    }

    private var bottomControlsRow: some View {
        HStack(spacing: 10) {
            Button {
                scannerVM.toggleScan()
            } label: {
                Text(scannerVM.connectionState == .scanning ? "PAUSE SCAN" : "RESUME SCAN")
                    .font(AvionicsTypography.microTag(11))
                    .foregroundStyle(AvionicsColors.readoutPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .avionicsPanel()
            }
            .buttonStyle(.plain)

            Button {
                scannerVM.triggerStateRestorationAudit()
                showRestorationSheet = true
            } label: {
                Text("RESTORE STATE ID")
                    .font(AvionicsTypography.microTag(11))
                    .foregroundStyle(AvionicsColors.cryoCyan)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .avionicsPanel(borderColor: AvionicsColors.cryoCyan.opacity(0.4))
            }
            .buttonStyle(.plain)
        }
    }

    private var stateRestorationSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("CBCentralManager State Restoration")
                    .font(AvionicsTypography.cockpitHeader(18))
                    .foregroundStyle(AvionicsColors.readoutPrimary)

                VStack(alignment: .leading, spacing: 8) {
                    labeledSpec("RESTORE ID", scannerVM.restorationSnapshot.restoreIdentifier)
                    labeledSpec("LAST NODE", scannerVM.restorationSnapshot.lastPeripheralName ?? "None")
                    labeledSpec("RESTORE COUNT", "\(scannerVM.restorationSnapshot.restorationCount)")
                    labeledSpec("SUBSCRIBED CHARS", scannerVM.restorationSnapshot.subscribedCharacteristics.joined(separator: ", ").isEmpty ? "None" : scannerVM.restorationSnapshot.subscribedCharacteristics.joined(separator: ", "))
                    labeledSpec("AUDIT LOG", scannerVM.restorationSnapshot.notes)
                }
                .padding(14)
                .avionicsPanel()

                Spacer()
            }
            .padding()
            .background(AvionicsColors.obsidianVoid.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showRestorationSheet = false }
                }
            }
        }
    }

    private var faultInjectionSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("RF Channel Fault Injection (Simulator)")
                    .font(AvionicsTypography.cockpitHeader(17))
                    .foregroundStyle(AvionicsColors.readoutPrimary)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("SYNTHETIC PACKET DROP")
                            .font(AvionicsTypography.microTag(10))
                            .foregroundStyle(AvionicsColors.readoutMuted)
                        Spacer()
                        Text(String(format: "%.0f%%", scannerVM.packetDropInjectionPercent))
                            .font(AvionicsTypography.hexMono(13))
                            .foregroundStyle(AvionicsColors.aviationAmber)
                    }
                    Slider(value: $scannerVM.packetDropInjectionPercent, in: 0...25, step: 1) { _ in
                        scannerVM.applyFaultInjection()
                    }
                    .tint(AvionicsColors.aviationAmber)
                }
                .padding(14)
                .avionicsPanel()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("CRC-16 BIT CORRUPTION")
                            .font(AvionicsTypography.microTag(10))
                            .foregroundStyle(AvionicsColors.readoutMuted)
                        Spacer()
                        Text(String(format: "%.0f%%", scannerVM.crcFaultInjectionPercent))
                            .font(AvionicsTypography.hexMono(13))
                            .foregroundStyle(AvionicsColors.criticalRed)
                    }
                    Slider(value: $scannerVM.crcFaultInjectionPercent, in: 0...20, step: 1) { _ in
                        scannerVM.applyFaultInjection()
                    }
                    .tint(AvionicsColors.criticalRed)
                }
                .padding(14)
                .avionicsPanel()

                Spacer()
            }
            .padding()
            .background(AvionicsColors.obsidianVoid.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showFaultSheet = false }
                }
            }
        }
    }

    private func labeledSpec(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(AvionicsTypography.microTag(9))
                .foregroundStyle(AvionicsColors.readoutMuted)
            Text(value)
                .font(AvionicsTypography.hexMono(12))
                .foregroundStyle(AvionicsColors.readoutPrimary)
        }
    }
}
