import ApexBLECore
import SwiftUI

/// Screen 2: Hex Stream & Raw Payload Inspector with byte-range schema coloring,
/// zero-copy decoded telemetry readout, buffer freeze lock, and Wireshark `.pcap` export.
public struct HexStreamView: View {
    @Bindable var viewModel: HexStreamViewModel

    @State private var showInjectSheet = false
    @State private var hexCommandInput = "02 01"
    @State private var targetCharUUID = ApexGATTUUID.configRegisterChar

    public init(viewModel: HexStreamViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            topInspectorBar

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    schemaLegendBar
                    hexStreamMonitor
                    decodedFrameCard
                    actionFooter
                }
                .padding(14)
            }
        }
        .background(AvionicsColors.obsidianVoid.ignoresSafeArea())
        .onAppear {
            viewModel.startObserving()
        }
        .sheet(isPresented: $showInjectSheet) {
            injectWriteSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    private var topInspectorBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("HEX STREAM INSPECTOR")
                    .font(AvionicsTypography.microTag(11))
                    .foregroundStyle(AvionicsColors.readoutPrimary)
                    .tracking(1.0)
                Text("TARGET: 0x\(viewModel.selectedRow?.characteristicUUID ?? ApexGATTUUID.sensorStreamChar)")
                    .font(AvionicsTypography.hexMono(10))
                    .foregroundStyle(AvionicsColors.readoutMuted)
            }

            Spacer()

            TelemetryPillTag(
                viewModel.isFrozen ? "BUFFER FROZEN" : "STREAM: ON",
                color: viewModel.isFrozen ? AvionicsColors.aviationAmber : AvionicsColors.phosphorGreen
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AvionicsColors.instrumentPanel)
        .overlay(alignment: .bottom) {
            Rectangle().fill(AvionicsColors.bezelLine).frame(height: 1)
        }
    }

    private var schemaLegendBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                TelemetryPillTag("0..1 SYNC", color: AvionicsColors.cryoCyan)
                TelemetryPillTag("2 SEQ", color: AvionicsColors.aviationAmber)
                TelemetryPillTag("3 FLAGS", color: AvionicsColors.aviationAmber)
                TelemetryPillTag("4..9 IMU XYZ", color: AvionicsColors.readoutPrimary)
                TelemetryPillTag("10..13 ENV", color: AvionicsColors.readoutMuted)
                TelemetryPillTag("14..15 CRC16", color: AvionicsColors.phosphorGreen)
            }
        }
    }

    private var hexStreamMonitor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("STREAM MONITOR (RAW PACKETS INGESTION)")
                .font(AvionicsTypography.microTag(10))
                .foregroundStyle(AvionicsColors.readoutMuted)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("OFFSET  BYTES (HEX)")
                    Spacer()
                    Text("ASCII")
                }
                .font(AvionicsTypography.microTag(9))
                .foregroundStyle(AvionicsColors.readoutMuted)
                .padding(.bottom, 4)

                Divider().overlay(AvionicsColors.bezelLine)

                if viewModel.rows.isEmpty {
                    Text("Awaiting inbound GATT notifications or L2CAP frames...")
                        .font(AvionicsTypography.hexMono(12))
                        .foregroundStyle(AvionicsColors.readoutMuted)
                        .padding(.vertical, 20)
                } else {
                    ForEach(viewModel.rows.prefix(16)) { row in
                        let isSelected = viewModel.selectedRow?.id == row.id
                        Button {
                            viewModel.selectRow(row)
                        } label: {
                            HStack(alignment: .top, spacing: 6) {
                                Text(row.offsetLabel)
                                    .font(AvionicsTypography.hexMono(10))
                                    .foregroundStyle(AvionicsColors.readoutMuted)
                                    .frame(width: 46, alignment: .leading)

                                highlightedByteLine(bytes: row.bytes, crcValid: row.decoded?.isCRCValid ?? true)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Text(row.asciiPreview.prefix(10))
                                    .font(AvionicsTypography.hexMono(10))
                                    .foregroundStyle(AvionicsColors.readoutMuted)
                                    .frame(width: 68, alignment: .trailing)
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 6)
                            .background(isSelected ? AvionicsColors.bezelLine.opacity(0.55) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(12)
            .avionicsPanel()
        }
    }

    @ViewBuilder
    private func highlightedByteLine(bytes: [UInt8], crcValid: Bool) -> some View {
        // Group bytes by schema role into a single colored Text concatenation for sharp mono alignment
        let text = bytes.enumerated().reduce(Text("")) { acc, pair in
            let (idx, byte) = pair
            let sep = idx == 0 ? "" : " "
            let color = byteColor(for: idx, crcValid: crcValid)
            let piece = Text(String(format: "%@%02X", sep, byte))
                .font(AvionicsTypography.hexMono(10.5))
                .foregroundColor(color)
            return acc + piece
        }
        text.lineLimit(2)
    }

    private func byteColor(for index: Int, crcValid: Bool) -> Color {
        switch index {
        case 0...1: return AvionicsColors.cryoCyan
        case 2...3: return AvionicsColors.aviationAmber
        case 4...9: return AvionicsColors.readoutPrimary
        case 10...13: return AvionicsColors.readoutMuted
        case 14...15: return crcValid ? AvionicsColors.phosphorGreen : AvionicsColors.criticalRed
        default: return AvionicsColors.readoutPrimary
        }
    }

    private var decodedFrameCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("DECODED TELEMETRY FRAME")
                .font(AvionicsTypography.microTag(10))
                .foregroundStyle(AvionicsColors.readoutMuted)

            if let packet = viewModel.selectedRow?.decoded {
                VStack(spacing: 8) {
                    decodedRow("Sync Preamble", "0x55AA [VALID]", color: AvionicsColors.cryoCyan)
                    decodedRow("Sequence / Mode", "#\(packet.sequence) • \(packet.powerMode.label) • L2CAP: \(packet.isL2CAPActive ? "ON" : "OFF")", color: AvionicsColors.aviationAmber)
                    decodedRow("Acceleration XYZ", String(format: "%+.3f g / %+.3f g / %+.3f g", packet.accelX_g, packet.accelY_g, packet.accelZ_g))
                    decodedRow("Temp / Battery", String(format: "%.2f °C  •  %d%% (%d Hz)", packet.temperatureCelsius, packet.batteryPercent, packet.sampleRateHz))
                    decodedRow(
                        "Checksum (CRC16)",
                        String(format: "0x%04X [%@]", packet.crcActual, packet.isCRCValid ? "OK" : String(format: "ERR exp 0x%04X", packet.crcExpected)),
                        color: packet.isCRCValid ? AvionicsColors.phosphorGreen : AvionicsColors.criticalRed
                    )
                }
                .padding(12)
                .avionicsPanel()
            } else {
                Text("Select a 16-byte ApexWire v1 telemetry frame above to inspect decoded fields.")
                    .font(AvionicsTypography.hexMono(12))
                    .foregroundStyle(AvionicsColors.readoutMuted)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .avionicsPanel()
            }
        }
    }

    private func decodedRow(_ label: String, _ value: String, color: Color = AvionicsColors.readoutPrimary) -> some View {
        HStack {
            Text("• \(label)")
                .font(AvionicsTypography.hexMono(11.5))
                .foregroundStyle(AvionicsColors.readoutMuted)
            Spacer()
            Text(value)
                .font(AvionicsTypography.hexMono(11.5))
                .foregroundStyle(color)
        }
    }

    private var actionFooter: some View {
        VStack(spacing: 8) {
            if let status = viewModel.exportStatusMessage {
                Text(status)
                    .font(AvionicsTypography.hexMono(11))
                    .foregroundStyle(AvionicsColors.cryoCyan)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                Button {
                    viewModel.toggleFreeze()
                } label: {
                    Text(viewModel.isFrozen ? "RESUME BUFFER" : "FREEZE BUFFER")
                        .font(AvionicsTypography.microTag(10))
                        .foregroundStyle(viewModel.isFrozen ? AvionicsColors.obsidianVoid : AvionicsColors.aviationAmber)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(viewModel.isFrozen ? AvionicsColors.aviationAmber : AvionicsColors.instrumentPanel)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AvionicsColors.aviationAmber.opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)

                if let url = viewModel.exportedPCAPURL {
                    ShareLink(item: url) {
                        Text("SHARE PCAP")
                            .font(AvionicsTypography.microTag(10))
                            .foregroundStyle(AvionicsColors.phosphorGreen)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .avionicsPanel(borderColor: AvionicsColors.phosphorGreen.opacity(0.5))
                    }
                } else {
                    Button {
                        viewModel.exportPCAP()
                    } label: {
                        Text("EXPORT PCAP")
                            .font(AvionicsTypography.microTag(10))
                            .foregroundStyle(AvionicsColors.cryoCyan)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .avionicsPanel(borderColor: AvionicsColors.cryoCyan.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showInjectSheet = true
                } label: {
                    Text("INJECT WRITE")
                        .font(AvionicsTypography.microTag(10))
                        .foregroundStyle(AvionicsColors.readoutPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .avionicsPanel()
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var injectWriteSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Inject Outbound GATT Command")
                    .font(AvionicsTypography.cockpitHeader(17))
                    .foregroundStyle(AvionicsColors.readoutPrimary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("TARGET CHARACTERISTIC UUID")
                        .font(AvionicsTypography.microTag(9))
                        .foregroundStyle(AvionicsColors.readoutMuted)
                    TextField("FFE2", text: $targetCharUUID)
                        .font(AvionicsTypography.hexMono(14))
                        .foregroundStyle(AvionicsColors.cryoCyan)
                        .padding(10)
                        .avionicsPanel()
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("HEX PAYLOAD BYTES")
                        .font(AvionicsTypography.microTag(9))
                        .foregroundStyle(AvionicsColors.readoutMuted)
                    TextField("02 01", text: $hexCommandInput)
                        .font(AvionicsTypography.hexMono(14))
                        .foregroundStyle(AvionicsColors.phosphorGreen)
                        .padding(10)
                        .avionicsPanel()
                }

                HStack(spacing: 8) {
                    presetButton("50 Hz", "00 01")
                    presetButton("100 Hz", "01 01")
                    presetButton("200 Hz", "02 01")
                }

                Button {
                    viewModel.injectWrite(hexString: hexCommandInput, characteristicUUID: targetCharUUID)
                    showInjectSheet = false
                } label: {
                    Text("TRANSMIT HEX COMMAND")
                        .font(AvionicsTypography.microTag(11))
                        .foregroundStyle(AvionicsColors.obsidianVoid)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(AvionicsColors.phosphorGreen)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding()
            .background(AvionicsColors.obsidianVoid.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showInjectSheet = false }
                }
            }
        }
    }

    private func presetButton(_ title: String, _ hex: String) -> some View {
        Button(title) {
            hexCommandInput = hex
        }
        .font(AvionicsTypography.microTag(10))
        .foregroundStyle(AvionicsColors.aviationAmber)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .avionicsPanel(borderColor: AvionicsColors.aviationAmber.opacity(0.4))
    }
}
