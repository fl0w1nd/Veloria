import SwiftUI
import Charts

/// Sparkline chart with dynamic Y-axis scale, dual-series support,
/// and optional peak reference line.
///
/// Fixes:
/// - Y-axis shows auto-scaled speed tick marks (0, 500 KB/s, 1 MB/s, …)
/// - Uses `.monotone` interpolation and minimum-point guard to prevent
///   the "weird diagonal line" artifact when the buffer has very few points.
/// - Download + Upload share one chart with distinct area fills.
struct SparklineChart: View {
    let data: [TimeSeriesBuffer.Sample]
    var lineColor: Color = .blue
    var showGradient: Bool = true
    var lineWidth: CGFloat = 1.5
    /// Optional secondary data series (e.g. upload speed overlaid on download chart).
    var secondaryData: [TimeSeriesBuffer.Sample]? = nil
    var secondaryColor: Color = .green
    /// Show a dashed horizontal line at the peak value.
    var showPeakLine: Bool = false
    /// Peak value to display — if nil, auto-detected from data.
    var peakValue: Double? = nil
    /// Show Y-axis with dynamic speed labels.
    var showYAxis: Bool = true

    // MARK: - Computed

    private var hasNonZeroData: Bool {
        data.contains { $0.value > 0 }
    }

    /// Effective peak for the reference line.
    private var effectivePeak: Double {
        if let peak = peakValue, peak > 0 { return peak }
        return data.map(\.value).max() ?? 0
    }

    /// Max Y computed from both series with 10% headroom.
    private var yAxisMax: Double {
        var peak = data.map(\.value).max() ?? 0
        if let secondary = secondaryData {
            let secondaryPeak = secondary.map(\.value).max() ?? 0
            peak = max(peak, secondaryPeak)
        }
        if let forced = peakValue {
            peak = max(peak, forced)
        }
        return peak > 0 ? peak * 1.1 : 1
    }

    /// Y-axis tick values — generates 3-4 nice round ticks based on data range.
    private var yTicks: [Double] {
        let maxVal = yAxisMax
        guard maxVal > 0 else { return [0] }

        let step = niceStep(for: maxVal, targetTicks: 3)
        var ticks: [Double] = [0]
        var current = step
        while current < maxVal {
            ticks.append(current)
            current += step
        }
        return ticks
    }

    var body: some View {
        if data.count >= 2 {
            chart
        } else {
            placeholderLine
        }
    }

    // MARK: - Chart

    private var chart: some View {
        Chart {
            // Primary series (download)
            ForEach(data, id: \.timestamp) { sample in
                LineMark(
                    x: .value("T", sample.timestamp),
                    y: .value("V", sample.value),
                    series: .value("S", "dl")
                )
                .foregroundStyle(lineColor.opacity(hasNonZeroData ? 1.0 : 0.3))
                .lineStyle(StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
            }

            if showGradient, hasNonZeroData {
                ForEach(data, id: \.timestamp) { sample in
                    AreaMark(
                        x: .value("T", sample.timestamp),
                        y: .value("V", sample.value),
                        series: .value("S", "dl")
                    )
                    .foregroundStyle(
                        .linearGradient(
                            colors: [lineColor.opacity(0.2), lineColor.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.monotone)
                }
            }

            // Secondary series (upload)
            if let secondary = secondaryData, secondary.contains(where: { $0.value > 0 }) {
                ForEach(secondary, id: \.timestamp) { sample in
                    LineMark(
                        x: .value("T", sample.timestamp),
                        y: .value("V", sample.value),
                        series: .value("S", "ul")
                    )
                    .foregroundStyle(secondaryColor.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: lineWidth * 0.8, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                }

                ForEach(secondary, id: \.timestamp) { sample in
                    AreaMark(
                        x: .value("T", sample.timestamp),
                        y: .value("V", sample.value),
                        series: .value("S", "ul")
                    )
                    .foregroundStyle(
                        .linearGradient(
                            colors: [secondaryColor.opacity(0.15), secondaryColor.opacity(0.01)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.monotone)
                }
            }

            // Peak reference line
            if showPeakLine, effectivePeak > 0 {
                RuleMark(y: .value("Peak", effectivePeak))
                    .foregroundStyle(lineColor.opacity(0.2))
                    .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [4, 3]))
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(showYAxis ? .automatic : .hidden)
        .chartYAxis {
            if showYAxis {
                AxisMarks(values: yTicks) { axisValue in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.3, dash: [2, 3]))
                        .foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let v = axisValue.as(Double.self) {
                            Text(formatAxisSpeed(v))
                                .font(.system(size: 8))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .chartYScale(domain: 0 ... yAxisMax)
        .chartPlotStyle { plot in
            plot.padding(.vertical, 6)
        }
    }

    /// Flat line placeholder when there isn't enough data for a chart.
    private var placeholderLine: some View {
        GeometryReader { geo in
            Path { path in
                let y = geo.size.height * 0.85
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: geo.size.width, y: y))
            }
            .stroke(lineColor.opacity(0.15), lineWidth: 0.5)
        }
    }

    // MARK: - Helpers

    /// Calculate a "nice" step value for Y-axis ticks.
    /// Returns a round number (1, 2, 5, 10, 20, 50, 100, …) * magnitude.
    private func niceStep(for maxValue: Double, targetTicks: Int) -> Double {
        guard maxValue > 0, targetTicks > 0 else { return 1 }
        let rough = maxValue / Double(targetTicks)
        let magnitude = pow(10, floor(log10(rough)))
        let normalized = rough / magnitude

        let nice: Double
        if normalized <= 1.5 {
            nice = 1
        } else if normalized <= 3.5 {
            nice = 2
        } else if normalized <= 7.5 {
            nice = 5
        } else {
            nice = 10
        }
        return nice * magnitude
    }

    /// Format a speed value for Y-axis label.
    private func formatAxisSpeed(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond <= 0 { return "0" }
        if bytesPerSecond < 1_000 { return "\(Int(bytesPerSecond)) B/s" }
        if bytesPerSecond < 1_000_000 {
            let kb = bytesPerSecond / 1_000
            return kb >= 100 ? "\(Int(kb)) KB/s" : String(format: "%.0f KB/s", kb)
        }
        let mb = bytesPerSecond / 1_000_000
        return mb >= 10 ? "\(Int(mb)) MB/s" : String(format: "%.1f MB/s", mb)
    }
}
