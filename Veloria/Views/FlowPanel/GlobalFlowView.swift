import SwiftUI

/// Global download flow overview: a single large speed chart on the left
/// with stat cards and session summary on the right.
struct GlobalFlowView: View {
    @Environment(DownloadFlowViewModel.self) private var viewModel

    private var dlSpeed: Int64 { viewModel.globalStat?.currentDownloadSpeed ?? 0 }
    private var ulSpeed: Int64 { viewModel.globalStat?.currentUploadSpeed ?? 0 }
    private var hasUpload: Bool { viewModel.peakUploadSpeed > 0 }

    var body: some View {
        HStack(spacing: 0) {
            chartArea
                .frame(maxWidth: .infinity)
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .padding(.vertical, 10)

            Divider()
                .padding(.vertical, 10)

            statsArea
                .frame(width: 200)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
        }
    }

    // MARK: - Chart Area (left)

    private var chartArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Speed indicators row
            HStack(spacing: 16) {
                speedBadge(
                    icon: "arrow.down",
                    color: .blue,
                    label: String(localized: "下载"),
                    speed: dlSpeed,
                    peak: viewModel.peakDownloadSpeed
                )

                if hasUpload {
                    speedBadge(
                        icon: "arrow.up",
                        color: .green,
                        label: String(localized: "上传"),
                        speed: ulSpeed,
                        peak: viewModel.peakUploadSpeed
                    )
                }

                Spacer()
            }

            // Single combined sparkline (download + optional upload overlay)
            SparklineChart(
                data: viewModel.globalDownloadSpeed.points,
                lineColor: .blue,
                showGradient: true,
                lineWidth: 1.5,
                secondaryData: hasUpload ? viewModel.globalUploadSpeed.points : nil,
                secondaryColor: .green,
                showPeakLine: viewModel.peakDownloadSpeed > 0,
                peakValue: Double(viewModel.peakDownloadSpeed)
            )
            .frame(maxHeight: .infinity)
        }
    }

    private func speedBadge(
        icon: String,
        color: Color,
        label: String,
        speed: Int64,
        peak: Int64
    ) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(color)

            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)

                Text(ByteCountFormatter.formattedSpeed(speed))
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .contentTransition(.numericText())

                if peak > 0 {
                    Text(
                        String(
                            format: String(localized: "⤒ %@"),
                            ByteCountFormatter.formattedSpeed(peak)
                        )
                    )
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    // MARK: - Stats Area (right)

    private var statsArea: some View {
        VStack(spacing: 8) {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 6),
                    GridItem(.flexible(), spacing: 6),
                ],
                spacing: 6
            ) {
                StatCard(
                    icon: "bolt.fill",
                    color: .blue,
                    value: "\(viewModel.globalStat?.activeCount ?? 0)",
                    label: String(localized: "活跃"),
                    isCompact: true
                )
                StatCard(
                    icon: "clock.fill",
                    color: .orange,
                    value: "\(viewModel.globalStat?.waitingCount ?? 0)",
                    label: String(localized: "等待"),
                    isCompact: true
                )
                StatCard(
                    icon: "checkmark.circle.fill",
                    color: .green,
                    value: "\(viewModel.globalStat?.stoppedCount ?? 0)",
                    label: String(localized: "完成"),
                    isCompact: true
                )
                StatCard(
                    icon: "arrow.trianglehead.2.counterclockwise",
                    color: .purple,
                    value: "\(viewModel.globalStat?.totalStoppedCount ?? 0)",
                    label: String(localized: "历史"),
                    isCompact: true
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 3) {
                sessionRow(
                    icon: "clock.arrow.circlepath",
                    label: String(localized: "运行时长"),
                    value: viewModel.sessionUptime
                )
                sessionRow(
                    icon: "arrow.down.to.line",
                    label: String(localized: "总下载"),
                    value: ByteCountFormatter.formatted(viewModel.totalDownloadedSession)
                )
                if viewModel.totalUploadedSession > 0 {
                    sessionRow(
                        icon: "arrow.up.to.line",
                        label: String(localized: "总上传"),
                        value: ByteCountFormatter.formatted(viewModel.totalUploadedSession)
                    )
                }
            }

            Spacer(minLength: 0)
        }
    }

    private func sessionRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .frame(width: 12)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value)
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
    }
}
