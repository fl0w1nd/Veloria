import SwiftUI
import Charts

/// Minimal sparkline chart for displaying time-series speed data.
/// Renders as a smooth line with optional gradient fill, no axes or labels.
struct SparklineChart: View {
    let data: [TimeSeriesBuffer.Sample]
    var lineColor: Color = .blue
    var showGradient: Bool = true
    var lineWidth: CGFloat = 1.5

    private var hasNonZeroData: Bool {
        data.contains { $0.value > 0 }
    }

    /// Max Y with 15% headroom so peaks don't clip the container edge.
    private var yAxisMax: Double {
        let peak = data.map(\.value).max() ?? 0
        return peak > 0 ? peak * 1.15 : 1
    }

    var body: some View {
        if data.count >= 2 {
            chart
        } else {
            placeholderLine
        }
    }

    private var chart: some View {
        Chart(data, id: \.timestamp) { sample in
            LineMark(
                x: .value("T", sample.timestamp),
                y: .value("V", sample.value)
            )
            .foregroundStyle(lineColor.opacity(hasNonZeroData ? 1.0 : 0.3))
            .lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.catmullRom)

            if showGradient, hasNonZeroData {
                AreaMark(
                    x: .value("T", sample.timestamp),
                    y: .value("V", sample.value)
                )
                .foregroundStyle(
                    .linearGradient(
                        colors: [lineColor.opacity(0.25), lineColor.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartYScale(domain: 0 ... yAxisMax)
        .drawingGroup()
    }

    /// Flat line placeholder when there isn't enough data for a chart.
    private var placeholderLine: some View {
        GeometryReader { geo in
            Path { path in
                let y = geo.size.height / 2
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: geo.size.width, y: y))
            }
            .stroke(lineColor.opacity(0.2), lineWidth: 1)
        }
    }
}
