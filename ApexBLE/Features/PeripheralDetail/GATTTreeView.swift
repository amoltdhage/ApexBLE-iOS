import ApexBLECore
import SwiftUI

/// Screen 3: GATT Tree & Characteristics Cockpit.
public struct GATTTreeView: View {
    @Bindable var scannerVM: ScannerViewModel
    let telemetryVM: TelemetryPipelineViewModel
    let onOpenGraph: () -> Void

    @State private var expandedServices: Set<String> = [
        ApexGATTUUID.batteryService,
        ApexGATTUUID.heartAndMotionService,
        ApexGATTUUID.telemetryService
    ]
    @State private var editingCharacteristic: GATTCharacteristicModel?
    @State private var registerHexInput: String = "02 01"

    public init(
        scannerVM: ScannerViewModel,
        telemetryVM: TelemetryPipelineViewModel,
        onOpenGraph: @escaping () -> Void
    ) {
        self.scannerVM = scannerVM
        self.telemetryVM = telemetryVM
        self.onOpenGraph = onOpenGraph
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView {
                VStack(spacing: 12) {
                    if !scannerVM.connectionState.isConnected {
                        emptyConnectionPanel
                    } else if scannerVM.services.isEmpty {
                        Text("Discovering primary GATT services and descriptors...")
                            .font(AvionicsTypography.hexMono(12))
                            .foregroundStyle(AvionicsColors.readoutMuted)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .avionicsPanel()
                    } else {
                        ForEach(scannerVM.services) { service in
                            serviceSection(service)
                        }
                    }
                }
                .padding(14)
            }
        }
        .background(AvionicsColors.obsidianVoid.ignoresSafeArea())
        .sheet(item: $editingCharacteristic) { target in
            registerEditorSheet(for: target)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("GATT TREE ROSTER")
                    .font(AvionicsTypography.microTag(11))
                    .foregroundStyle(AvionicsColors.readoutPrimary)
                    .tracking(1.0)
                Text("DEVICE: \(scannerVM.linkMetrics.peripheralName) • BATT: \(telemetryVM.latestPacket?.batteryPercent ?? 94)%")
                    .font(AvionicsTypography.hexMono(10))
                    .foregroundStyle(AvionicsColors.readoutMuted)
            }
            Spacer()
            if scannerVM.connectionState.isConnected {
                Button("L2CAP 0x0084") {
                    scannerVM.openL2CAPChannel()
                }
                .font(AvionicsTypography.microTag(10))
                .foregroundStyle(AvionicsColors.cryoCyan)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .avionicsPanel(borderColor: AvionicsColors.cryoCyan.opacity(0.4))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AvionicsColors.instrumentPanel)
        .overlay(alignment: .bottom) {
            Rectangle().fill(AvionicsColors.bezelLine).frame(height: 1)
        }
    }

    private var emptyConnectionPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("NO ACTIVE GATT SESSION")
                .font(AvionicsTypography.microTag(11))
                .foregroundStyle(AvionicsColors.aviationAmber)
            Text("Connect to a peripheral on the Cockpit tab to inspect its GATT Services, Characteristics, CCCD descriptors, and write control registers.")
                .font(AvionicsTypography.cockpitHeader(13))
                .foregroundStyle(AvionicsColors.readoutMuted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .avionicsPanel()
    }

    private func serviceSection(_ service: GATTServiceModel) -> some View {
        let isExpanded = expandedServices.contains(service.id)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                if isExpanded {
                    expandedServices.remove(service.id)
                } else {
                    expandedServices.insert(service.id)
                }
            } label: {
                HStack {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(AvionicsColors.aviationAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SERVICE: 0x\(service.uuid)")
                            .font(AvionicsTypography.hexMono(12))
                            .foregroundStyle(AvionicsColors.readoutPrimary)
                        Text(service.name)
                            .font(AvionicsTypography.cockpitHeader(12))
                            .foregroundStyle(AvionicsColors.readoutMuted)
                    }
                    Spacer()
                    TelemetryPillTag("\(service.characteristics.count) CHARS", color: AvionicsColors.readoutMuted)
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 8) {
                    ForEach(service.characteristics) { characteristic in
                        CharacteristicRowView(
                            characteristic: characteristic,
                            packetRateHz: telemetryVM.packetFrequencyHz,
                            onRead: { scannerVM.readCharacteristic(uuid: characteristic.uuid) },
                            onToggleNotify: { scannerVM.toggleNotify(for: characteristic) },
                            onWriteRegister: {
                                registerHexInput = characteristic.uuid.uppercased() == ApexGATTUUID.configRegisterChar ? "02 01" : "01 00"
                                editingCharacteristic = characteristic
                            },
                            onViewGraph: onOpenGraph
                        )
                    }
                }
            }
        }
        .padding(12)
        .avionicsPanel()
    }

    private func registerEditorSheet(for characteristic: GATTCharacteristicModel) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Write Register: 0x\(characteristic.uuid)")
                    .font(AvionicsTypography.cockpitHeader(17))
                    .foregroundStyle(AvionicsColors.readoutPrimary)

                Text(characteristic.name)
                    .font(AvionicsTypography.hexMono(12))
                    .foregroundStyle(AvionicsColors.readoutMuted)

                TextField("Hex payload (e.g. 02 01)", text: $registerHexInput)
                    .font(AvionicsTypography.hexMono(15))
                    .foregroundStyle(AvionicsColors.phosphorGreen)
                    .padding(12)
                    .avionicsPanel()

                if characteristic.uuid.uppercased() == ApexGATTUUID.configRegisterChar {
                    Text("SAMPLING RATE PRESETS")
                        .font(AvionicsTypography.microTag(9))
                        .foregroundStyle(AvionicsColors.readoutMuted)

                    HStack(spacing: 8) {
                        presetChip("50 Hz", "00 01")
                        presetChip("100 Hz", "01 01")
                        presetChip("200 Hz", "02 01")
                    }
                }

                Button {
                    if let payload = HexStreamViewModel.parseHexBytes(registerHexInput) {
                        scannerVM.writeCharacteristic(uuid: characteristic.uuid, data: payload, withResponse: true)
                    }
                    editingCharacteristic = nil
                } label: {
                    Text("COMMIT REGISTER WRITE")
                        .font(AvionicsTypography.microTag(11))
                        .foregroundStyle(AvionicsColors.obsidianVoid)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(AvionicsColors.cryoCyan)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding()
            .background(AvionicsColors.obsidianVoid.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { editingCharacteristic = nil }
                }
            }
        }
    }

    private func presetChip(_ title: String, _ hex: String) -> some View {
        Button(title) {
            registerHexInput = hex
        }
        .font(AvionicsTypography.microTag(10))
        .foregroundStyle(AvionicsColors.aviationAmber)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .avionicsPanel(borderColor: AvionicsColors.aviationAmber.opacity(0.45))
    }
}
