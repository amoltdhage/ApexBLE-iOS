import SwiftUI

/// 5-segment RF RSSI signal strength bar indicator (`-48 dBm [■■■■□]`).
public struct RSSISignalMeter: View {
    public let rssi: Int

    public init(rssi: Int) {
        self.rssi = rssi
    }

    private var activeBars: Int {
        switch rssi {
        case (-55)...0: return 5
        case (-67)..<(-55): return 4
        case (-78)..<(-67): return 3
        case (-88)..<(-78): return 2
        case (-105)..<(-88): return 1
        default: return 0
        }
    }

    private var tint: Color {
        if rssi >= -67 { return AvionicsColors.phosphorGreen }
        if rssi >= -84 { return AvionicsColors.aviationAmber }
        return AvionicsColors.criticalRed
    }

    public var body: some View {
        HStack(spacing: 6) {
            Text("\(rssi) dBm")
                .font(AvionicsTypography.hexMono(11))
                .foregroundStyle(tint)
                .monospacedDigit()

            HStack(alignment: .bottom, spacing: 2) {
                ForEach(1...5, id: \.self) { bar in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(bar <= activeBars ? tint : AvionicsColors.bezelLine)
                        .frame(width: 4, height: CGFloat(4 + bar * 2))
                }
            }
        }
    }
}

/// Hardware technical specification badge (`MTU: 247B`, `L2CAP: 0x0084`, `100 HZ`).
public struct TelemetryPillTag: View {
    public let title: String
    public let color: Color

    public init(_ title: String, color: Color = AvionicsColors.cryoCyan) {
        self.title = title
        self.color = color
    }

    public var body: some View {
        Text(title)
            .font(AvionicsTypography.microTag(10))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.12))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(color.opacity(0.35), lineWidth: 1)
            )
    }
}

/// Pulsing hardware status LED indicator.
public struct StatusLEDIndicator: View {
    public let isActive: Bool
    public let color: Color

    public init(isActive: Bool, color: Color = AvionicsColors.phosphorGreen) {
        self.isActive = isActive
        self.color = color
    }

    public var body: some View {
        ZStack {
            if isActive {
                Circle()
                    .fill(color.opacity(0.28))
                    .frame(width: 14, height: 14)
            }
            Circle()
                .fill(isActive ? color : AvionicsColors.readoutMuted.opacity(0.4))
                .frame(width: 7, height: 7)
        }
    }
}

/// Compact avionics metric tile for Cockpit and Telemetry Monitor screens.
public struct AvionicsMetricTile: View {
    public let label: String
    public let value: String
    public let accent: Color

    public init(label: String, value: String, accent: Color = AvionicsColors.readoutPrimary) {
        self.label = label
        self.value = value
        self.accent = accent
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(AvionicsTypography.microTag(10))
                .foregroundStyle(AvionicsColors.readoutMuted)
                .tracking(0.8)
            Text(value)
                .font(AvionicsTypography.metricReadout(17))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .avionicsPanel()
    }
}
