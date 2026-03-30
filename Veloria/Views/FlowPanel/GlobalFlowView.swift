import SwiftUI

/// Global download flow overview: full-width speed sparklines with
/// a bottom summary row showing queue stats and primary task info.
struct GlobalFlowView: View {
    @Environment(DownloadFlowViewModel.self) private var viewModel

    var body: some View {
        VStack(spacing: 0) {
            chartsArea
                .padding(.horizontal, 16)
                .padding(.top, 8)

            Spacer(minLength: 4)
        }
        .overlay(alignment: .bottomTrailing) {
            summaryRow
                .padding(.trailing, 16)
                .padding(.bottom, 6)
        }
    }

    // MARK: - Speed Charts (full width)

    private var chartsArea: some View {
        VStack(spacing: 12) {
            speedRow(
                label: String(localized: "下载"),
                icon: "arrow.down",
                color: .blue,
                buffer: viewModel.globalDownloadSpeed,
                currentSpeed: viewModel.globalStat?.currentDownloadSpeed ?? 0
            )
            speedRow(
                label: String(localized: "上传"),
                icon: "arrow.up",
                color: .green,
                buffer: viewModel.globalUploadSpeed,
                currentSpeed: viewModel.globalStat?.currentUploadSpeed ?? 0
            )
        }
    }

    private func speedRow(
        label: String,
        icon: String,
        color: Color,
        buffer: TimeSeriesBuffer,
        currentSpeed: Int64
    ) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(color)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 42, alignment: .leading)

            SparklineChart(
                data: buffer.points,
                lineColor: color,
                showGradient: true,
                lineWidth: 1.2
            )
            .frame(height: 44)

            Text(ByteCountFormatter.formattedSpeed(currentSpeed))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(color)
                .frame(width: 80, alignment: .trailing)
        }
    }

    // MARK: - Summary Row

    private var summaryRow: some View {
        HStack(spacing: 16) {
            statBadge(
                icon: "bolt.fill",
                color: .blue,
                label: String(localized: "活跃"),
                value: viewModel.globalStat?.activeCount ?? 0
            )
            statBadge(
                icon: "clock.fill",
                color: .orange,
                label: String(localized: "等待"),
                value: viewModel.globalStat?.waitingCount ?? 0
            )
            statBadge(
                icon: "checkmark.circle.fill",
                color: .green,
                label: String(localized: "完成"),
                value: viewModel.globalStat?.stoppedCount ?? 0
            )
        }
    }

    private func statBadge(icon: String, color: Color, label: String, value: Int) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9))
                .foregroundStyle(color)
            Text("\(label) \(value)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

}
