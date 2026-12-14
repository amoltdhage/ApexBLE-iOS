import ApexBLECore
import SwiftUI

/// Displays a single GATT characteristic row with property badges, live notify LED,
/// cached hex readout, read/notify controls, and register write action.
public struct CharacteristicRowView: View {
    public let characteristic: GATTCharacteristicModel
    public let packetRateHz: Int
    public let onRead: () -> Void
    public let onToggleNotify: () -> Void
    public let onWriteRegister: () -> Void
    public let onViewGraph: () -> Void

    public init(
        characteristic: GATTCharacteristicModel,
        packetRateHz: Int,
        onRead: @escaping () -> Void,
        onToggleNotify: @escaping () -> Void,
        onWriteRegister: @escaping () -> Void,
        onViewGraph: @escaping () -> Void
    ) {
        self.characteristic = characteristic
        self.packetRateHz = packetRateHz
        self.onRead = onRead
        self.onToggleNotify = onToggleNotify
        self.onWriteRegister = onWriteRegister
        self.onViewGraph = onViewGraph
    }

    private var formattedValue: String {
        guard let data = characteristic.lastValue, !data.isEmpty else {
            return "--"
        }
        let hex = data.prefix(8).map { String(format: "%02X", $0) }.joined(separator: " ")
        if characteristic.uuid.uppercased() == ApexGATTUUID.batteryLevelChar, let first = data.first {
            return "0x\(hex) (\(first)%)"
        }
        if characteristic.uuid.uppercased() == ApexGATTUUID.configRegisterChar, let first = data.first {
            let hz = first == 0x02 ? 200 : (first == 0x00 ? 50 : 100)
            return "0x\(hex) (\(hz)Hz)"
        }
        return "0x\(hex)\(data.count > 8 ? " ..." : "")"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("CHAR: 0x\(characteristic.uuid)")
                            .font(AvionicsTypography.hexMono(12))
                            .foregroundStyle(AvionicsColors.cryoCyan)
                        if characteristic.isNotifying {
                            StatusLEDIndicator(isActive: true, color: AvionicsColors.aviationAmber)
                        }
                    }
                    Text(characteristic.name)
                        .font(AvionicsTypography.cockpitHeader(14))
                        .foregroundStyle(AvionicsColors.readoutPrimary)
                }
                Spacer()
                Text(characteristic.properties.badges.joined(separator: " | "))
                    .font(AvionicsTypography.microTag(9))
                    .foregroundStyle(AvionicsColors.readoutMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(AvionicsColors.recessedWell)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }

            if characteristic.isNotifying && (characteristic.uuid.uppercased() == ApexGATTUUID.sensorStreamChar || characteristic.uuid.uppercased() == ApexGATTUUID.heartAndMotionChar) {
                Text("Throughput: \(packetRateHz) Packets/sec")
                    .font(AvionicsTypography.hexMono(11))
                    .foregroundStyle(AvionicsColors.phosphorGreen)
            } else {
                Text("Value: \(formattedValue)")
                    .font(AvionicsTypography.hexMono(11))
                    .foregroundStyle(AvionicsColors.readoutMuted)
            }

            if !characteristic.descriptors.isEmpty {
                ForEach(characteristic.descriptors) { desc in
                    Text("↳ DESC 0x\(desc.uuid): \(desc.valueDescription)")
                        .font(AvionicsTypography.hexMono(10))
                        .foregroundStyle(AvionicsColors.readoutMuted)
                }
            }

            HStack(spacing: 8) {
                if characteristic.properties.contains(.read) {
                    actionChip("READ NOW", color: AvionicsColors.readoutPrimary, action: onRead)
                }
                if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                    actionChip(
                        characteristic.isNotifying ? "UNSUBSCRIBE ●" : "SUBSCRIBE NOTIFY",
                        color: characteristic.isNotifying ? AvionicsColors.aviationAmber : AvionicsColors.phosphorGreen,
                        action: onToggleNotify
                    )
                }
                if characteristic.properties.contains(.write) || characteristic.properties.contains(.writeWithoutResponse) {
                    actionChip("WRITE REGISTER", color: AvionicsColors.cryoCyan, action: onWriteRegister)
                }
                if characteristic.uuid.uppercased() == ApexGATTUUID.sensorStreamChar {
                    actionChip("LIVE GRAPH", color: AvionicsColors.phosphorGreen, action: onViewGraph)
                }
            }
        }
        .padding(12)
        .background(AvionicsColors.recessedWell)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(characteristic.isNotifying ? AvionicsColors.aviationAmber.opacity(0.4) : AvionicsColors.bezelLine, lineWidth: 1)
        )
    }

    private func actionChip(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(AvionicsTypography.microTag(9))
                .foregroundStyle(color)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(color.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(color.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
