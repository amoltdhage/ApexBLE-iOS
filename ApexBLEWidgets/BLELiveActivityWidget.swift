import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ApexBLEWidgetsBundle: WidgetBundle {
    var body: some Widget {
        BLELiveActivityWidget()
    }
}

struct BLELiveActivityWidget: Widget {
    private let obsidian = Color(red: 0.031, green: 0.035, blue: 0.047)
    private let green = Color(red: 0.0, green: 1.0, blue: 0.522)
    private let amber = Color(red: 1.0, green: 0.478, blue: 0.0)
    private let red = Color(red: 1.0, green: 0.2, blue: 0.294)
    private let muted = Color(red: 0.431, green: 0.471, blue: 0.549)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BLEActivityAttributes.self) { context in
            // Lock Screen / StandBy Banner
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(context.state.hasLinkWarning ? red : (context.state.isStreaming ? green : amber))
                            .frame(width: 8, height: 8)
                        Text(context.state.peripheralName)
                            .font(.system(.subheadline, design: .monospaced, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text(context.state.isStreaming ? "STATE: STREAMING" : "PAUSED")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(context.state.hasLinkWarning ? red : green)
                }

                HStack(spacing: 14) {
                    metricBlock(title: "THROUGHPUT", value: String(format: "%.1f KB/s", context.state.throughputKBps), color: green)
                    metricBlock(title: "RATE", value: "\(context.state.packetRateHz) Hz", color: amber)
                    metricBlock(title: "RSSI", value: "\(context.state.rssi) dBm", color: context.state.rssi < -85 ? red : .cyan)
                    metricBlock(title: "BATT", value: "\(context.state.batteryLevel)%", color: .white)
                }
            }
            .padding(14)
            .activityBackgroundTint(obsidian)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundStyle(context.state.hasLinkWarning ? red : green)
                        Text(context.state.peripheralName)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.isStreaming ? "STREAMING" : "IDLE")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(context.state.hasLinkWarning ? red : green)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        metricBlock(title: "RATE", value: String(format: "%.1f KB/s", context.state.throughputKBps), color: green)
                        metricBlock(title: "HZ", value: "\(context.state.packetRateHz) Hz", color: amber)
                        metricBlock(title: "BATT", value: "\(context.state.batteryLevel)%", color: .white)
                        metricBlock(
                            title: "DROP",
                            value: String(format: "%.1f%%", context.state.packetLossPercent),
                            color: context.state.packetLossPercent > 2.0 ? red : muted
                        )
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(context.state.hasLinkWarning ? red : green)
                        .frame(width: 6, height: 6)
                    Text("APEX")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                }
            } compactTrailing: {
                Text(String(format: "%.0f KB/s", context.state.throughputKBps))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(context.state.hasLinkWarning ? red : green)
            } minimal: {
                Image(systemName: "waveform.path.ecg")
                    .foregroundStyle(context.state.hasLinkWarning ? red : green)
            }
        }
    }

    @ViewBuilder
    private func metricBlock(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(muted)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
