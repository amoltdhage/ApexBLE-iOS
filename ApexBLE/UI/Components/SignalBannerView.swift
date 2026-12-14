import ApexBLECore
import SwiftUI

/// Top avionics cockpit header displaying engine state, radio mode toggle, and link health pill.
public struct CockpitHeaderBar: View {
    public let connectionState: BLEConnectionState
    public let transportMode: BLETransportMode
    public let onToggleMode: () -> Void
    public let onOpenSettings: () -> Void

    public init(
        connectionState: BLEConnectionState,
        transportMode: BLETransportMode,
        onToggleMode: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.connectionState = connectionState
        self.transportMode = transportMode
        self.onToggleMode = onToggleMode
        self.onOpenSettings = onOpenSettings
    }

    private var stateColor: Color {
        switch connectionState {
        case .connected: return AvionicsColors.phosphorGreen
        case .scanning, .connecting, .restoring: return AvionicsColors.aviationAmber
        case .failure, .poweredOff, .unauthorized: return AvionicsColors.criticalRed
        case .idle, .disconnected: return AvionicsColors.readoutMuted
        }
    }

    public var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("APEX-BLE // ENGINE v1.4.0")
                    .font(AvionicsTypography.microTag(11))
                    .foregroundStyle(AvionicsColors.readoutPrimary)
                    .tracking(1.1)

                HStack(spacing: 6) {
                    StatusLEDIndicator(isActive: connectionState.isConnected || connectionState == .scanning, color: stateColor)
                    Text(connectionState.statusLabel)
                        .font(AvionicsTypography.microTag(10))
                        .foregroundStyle(stateColor)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button(action: onToggleMode) {
                HStack(spacing: 5) {
                    Image(systemName: transportMode == .simulator ? "cpu.fill" : "antenna.radiowaves.left.and.right")
                        .font(.system(size: 11, weight: .semibold))
                    Text(transportMode == .simulator ? "EMU" : "LIVE")
                        .font(AvionicsTypography.microTag(10))
                }
                .foregroundStyle(transportMode == .simulator ? AvionicsColors.cryoCyan : AvionicsColors.aviationAmber)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(AvionicsColors.recessedWell)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(AvionicsColors.bezelLine, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Button(action: onOpenSettings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AvionicsColors.readoutPrimary)
                    .padding(8)
                    .background(AvionicsColors.recessedWell)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(AvionicsColors.bezelLine, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AvionicsColors.instrumentPanel)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(AvionicsColors.bezelLine)
                .frame(height: 1)
        }
    }
}
