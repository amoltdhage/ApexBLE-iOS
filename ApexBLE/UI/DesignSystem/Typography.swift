import SwiftUI

/// Typography system enforcing tabular numeric alignment for jitter-free 60fps telemetry readouts.
public enum AvionicsTypography {
    public static func gaugeHero(_ size: CGFloat = 28) -> Font {
        .system(size: size, weight: .bold, design: .rounded).monospacedDigit()
    }

    public static func metricReadout(_ size: CGFloat = 18) -> Font {
        .system(size: size, weight: .bold, design: .monospaced).monospacedDigit()
    }

    public static func hexMono(_ size: CGFloat = 12) -> Font {
        .system(size: size, weight: .medium, design: .monospaced)
    }

    public static func cockpitHeader(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .semibold, design: .default)
    }

    public static func microTag(_ size: CGFloat = 10) -> Font {
        .system(size: size, weight: .bold, design: .monospaced)
    }
}

public struct BezelCardModifier: ViewModifier {
    var borderColor: Color = AvionicsColors.bezelLine
    var cornerRadius: CGFloat = 12

    public func body(content: Content) -> some View {
        content
            .background(AvionicsColors.instrumentPanel)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(borderColor, lineWidth: 1)
            )
    }
}

public extension View {
    func avionicsPanel(borderColor: Color = AvionicsColors.bezelLine, cornerRadius: CGFloat = 12) -> some View {
        modifier(BezelCardModifier(borderColor: borderColor, cornerRadius: cornerRadius))
    }
}
