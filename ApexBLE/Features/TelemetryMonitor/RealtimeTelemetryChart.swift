import SwiftUI

/// High-FPS GPU-accelerated avionics oscilloscope rendering 50Hz–200Hz telemetry streams
/// with min-max envelope downsampling, technical graticule lines, and phosphor persistence glow.
public struct RealtimeTelemetryChart: View {
    public let samples: [Double]
    public let secondarySamples: [Double]
    public let lineColor: Color
    public let secondaryColor: Color
    public let valueRange: ClosedRange<Double>
    public let unitSuffix: String
    public let height: CGFloat

    public init(
        samples: [Double],
        secondarySamples: [Double] = [],
        lineColor: Color = AvionicsColors.phosphorGreen,
        secondaryColor: Color = AvionicsColors.cryoCyan,
        valueRange: ClosedRange<Double> = -2.0...2.0,
        unitSuffix: String = "g",
        height: CGFloat = 170
    ) {
        self.samples = samples
        self.secondarySamples = secondarySamples
        self.lineColor = lineColor
        self.secondaryColor = secondaryColor
        self.valueRange = valueRange
        self.unitSuffix = unitSuffix
        self.height = height
    }

    public var body: some View {
        Canvas(rendersAsynchronously: true) { context, size in
            drawGraticule(in: &context, size: size)

            if secondarySamples.count > 1 {
                let downsampledSecondary = downsampleMinMax(secondarySamples, targetBins: Int(max(40, size.width / 2)))
                let secondaryPath = buildWaveformPath(samples: downsampledSecondary, size: size)
                context.stroke(
                    secondaryPath,
                    with: .color(secondaryColor.opacity(0.65)),
                    style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)
                )
            }

            if samples.count > 1 {
                let downsampled = downsampleMinMax(samples, targetBins: Int(max(48, size.width / 2)))
                let path = buildWaveformPath(samples: downsampled, size: size)

                // Soft phosphor bloom pass
                context.stroke(
                    path,
                    with: .color(lineColor.opacity(0.28)),
                    style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
                )

                // Crisp primary trace
                context.stroke(
                    path,
                    with: .color(lineColor),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
                )

                // Area fill beneath trace
                var fillPath = path
                fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
                fillPath.addLine(to: CGPoint(x: 0, y: size.height))
                fillPath.closeSubpath()
                context.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(colors: [lineColor.opacity(0.18), lineColor.opacity(0.01)]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
            }
        }
        .frame(height: height)
        .background(AvionicsColors.obsidianVoid)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(AvionicsColors.bezelLine, lineWidth: 1)
        )
        .overlay(alignment: .topLeading) {
            Text(String(format: "+%.1f %@", valueRange.upperBound, unitSuffix))
                .font(AvionicsTypography.microTag(9))
                .foregroundStyle(AvionicsColors.readoutMuted)
                .padding(6)
        }
        .overlay(alignment: .bottomLeading) {
            Text(String(format: "%.1f %@", valueRange.lowerBound, unitSuffix))
                .font(AvionicsTypography.microTag(9))
                .foregroundStyle(AvionicsColors.readoutMuted)
                .padding(6)
        }
        .drawingGroup()
    }

    private func drawGraticule(in context: inout GraphicsContext, size: CGSize) {
        var gridPath = Path()
        let rows = 4
        let cols = 8

        for r in 1..<rows {
            let y = size.height * CGFloat(r) / CGFloat(rows)
            gridPath.move(to: CGPoint(x: 0, y: y))
            gridPath.addLine(to: CGPoint(x: size.width, y: y))
        }

        for c in 1..<cols {
            let x = size.width * CGFloat(c) / CGFloat(cols)
            gridPath.move(to: CGPoint(x: x, y: 0))
            gridPath.addLine(to: CGPoint(x: x, y: size.height))
        }

        context.stroke(
            gridPath,
            with: .color(AvionicsColors.bezelLine.opacity(0.65)),
            style: StrokeStyle(lineWidth: 0.6, dash: [3, 4])
        )
    }

    private func buildWaveformPath(samples: [Double], size: CGSize) -> Path {
        var path = Path()
        guard samples.count > 1 else { return path }

        let span = max(0.0001, valueRange.upperBound - valueRange.lowerBound)
        let stepX = size.width / CGFloat(samples.count - 1)
        let inset: CGFloat = 8
        let usableHeight = max(1, size.height - inset * 2)

        for (idx, value) in samples.enumerated() {
            let clamped = min(max(value, valueRange.lowerBound), valueRange.upperBound)
            let normalized = (clamped - valueRange.lowerBound) / span
            let x = CGFloat(idx) * stepX
            let y = inset + usableHeight * (1.0 - CGFloat(normalized))
            let pt = CGPoint(x: x, y: y)
            if idx == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        return path
    }

    /// Preserves high-frequency peaks and valleys while capping vertex count to display width.
    private func downsampleMinMax(_ input: [Double], targetBins: Int) -> [Double] {
        guard input.count > targetBins * 2, targetBins > 2 else { return input }
        let bucketSize = Double(input.count) / Double(targetBins)
        var output: [Double] = []
        output.reserveCapacity(targetBins * 2)

        for bin in 0..<targetBins {
            let start = Int(Double(bin) * bucketSize)
            let end = min(input.count, Int(Double(bin + 1) * bucketSize))
            guard start < end else { continue }
            var minVal = input[start]
            var maxVal = input[start]
            for i in start..<end {
                let v = input[i]
                if v < minVal { minVal = v }
                if v > maxVal { maxVal = v }
            }
            output.append(minVal)
            if maxVal != minVal {
                output.append(maxVal)
            }
        }
        return output
    }
}
