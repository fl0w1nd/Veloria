import SwiftUI

/// Global download flow overview: a single large speed chart on the left
/// with stat cards and session summary on the right.
struct GlobalFlowView: View {
    @Environment(DownloadFlowViewModel.self) private var viewModel
    @Environment(DownloadRuntimeStore.self) private var runtimeStore
    @Environment(EngineSessionCoordinator.self) private var coordinator

    private var dlSpeed: Int64 { viewModel.globalStat?.currentDownloadSpeed ?? 0 }
    private var ulSpeed: Int64 { viewModel.globalStat?.currentUploadSpeed ?? 0 }
    private var hasUpload: Bool { viewModel.peakUploadSpeed > 0 }

    private var downloadingCount: Int {
        runtimeStore.tasks.values.filter {
            $0.status == .downloading || $0.status == .pending || $0.status == .queued
        }.count
    }

    private var waitingCount: Int {
        runtimeStore.tasks.values.filter { $0.status == .paused }.count
    }

    private var completedCount: Int {
        runtimeStore.tasks.values.filter { $0.status == .completed }.count
    }

    private var failedCount: Int {
        runtimeStore.tasks.values.filter { $0.status == .failed }.count
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                chartArea
                    .frame(height: 160)

                Divider()

                statsArea

                if viewModel.globalTotalBytes > 0 {
                    Divider()
                    globalProgressArea
                }

                Divider()

                sessionArea

                Divider()

                engineConfigArea
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Chart Area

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
            .frame(maxWidth: .infinity)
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

    // MARK: - Stats Area

    private var statsArea: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(String(localized: "任务概览"), systemImage: "list.bullet")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)

            statusRow(
                color: .blue,
                icon: "arrow.down.circle.fill",
                label: String(localized: "下载中"),
                count: downloadingCount
            )
            statusRow(
                color: .orange,
                icon: "pause.circle.fill",
                label: String(localized: "等待中"),
                count: waitingCount
            )
            statusRow(
                color: .green,
                icon: "checkmark.circle.fill",
                label: String(localized: "已完成"),
                count: completedCount
            )
            statusRow(
                color: .red,
                icon: "exclamationmark.triangle.fill",
                label: String(localized: "失败"),
                count: failedCount
            )
        }
    }

    private func statusRow(
        color: Color,
        icon: String,
        label: String,
        count: Int
    ) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9))
                .foregroundStyle(color)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 12)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text("\(count)")
                .font(.caption2)
                .fontWeight(.medium)
                .monospacedDigit()
                .foregroundStyle(count > 0 ? .primary : .tertiary)
                .contentTransition(.numericText())
        }
    }

    // MARK: - Global Progress

    private var globalProgressArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(String(localized: "全局进度"), systemImage: "chart.bar.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Text(progressPercentage)
                    .font(.caption)
                    .fontWeight(.medium)
                    .monospacedDigit()
                    .foregroundStyle(.blue)
                    .contentTransition(.numericText())
            }

            ProgressView(value: viewModel.globalProgress)
                .tint(.blue)

            HStack {
                Text(ByteCountFormatter.formatted(viewModel.globalCompletedBytes))
                    .font(.system(size: 9))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Spacer()

                Text(ByteCountFormatter.formatted(viewModel.globalTotalBytes))
                    .font(.system(size: 9))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var progressPercentage: String {
        let pct = viewModel.globalProgress * 100
        if pct >= 100 { return "100%" }
        if pct < 0.1 { return "0%" }
        return String(format: "%.1f%%", pct)
    }

    // MARK: - Session Area

    private var sessionArea: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(String(localized: "会话统计"), systemImage: "deskclock.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)

            sessionRow(
                icon: "clock.arrow.circlepath",
                label: String(localized: "运行时长"),
                value: viewModel.sessionUptime
            )
            sessionRow(
                icon: "arrow.down.to.line",
                label: String(localized: "本次下载"),
                value: ByteCountFormatter.formatted(viewModel.totalDownloadedSession)
            )
            if viewModel.totalUploadedSession > 0 {
                sessionRow(
                    icon: "arrow.up.to.line",
                    label: String(localized: "本次上传"),
                    value: ByteCountFormatter.formatted(viewModel.totalUploadedSession)
                )
            }
            if viewModel.totalConnections > 0 {
                sessionRow(
                    icon: "link",
                    label: String(localized: "总连接数"),
                    value: "\(viewModel.totalConnections)"
                )
            }
            if viewModel.averageDownloadSpeed > 0 {
                sessionRow(
                    icon: "gauge.with.dots.needle.33percent",
                    label: String(localized: "平均速度"),
                    value: ByteCountFormatter.formattedSpeed(viewModel.averageDownloadSpeed)
                )
            }

            if viewModel.cumulativeDownloadedTotal > 0 {
                Divider()
                    .padding(.vertical, 2)

                Label(String(localized: "累计统计"), systemImage: "chart.line.uptrend.xyaxis")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                sessionRow(
                    icon: "arrow.down.to.line",
                    label: String(localized: "累计下载"),
                    value: ByteCountFormatter.formatted(viewModel.cumulativeDownloadedTotal)
                )
                if viewModel.cumulativeUploadedTotal > 0 {
                    sessionRow(
                        icon: "arrow.up.to.line",
                        label: String(localized: "累计上传"),
                        value: ByteCountFormatter.formatted(viewModel.cumulativeUploadedTotal)
                    )
                }
            }
        }
    }

    // MARK: - Engine Config Area

    private var engineConfigArea: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(String(localized: "引擎配置"), systemImage: "gearshape.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)

            if let settings = try? coordinator.repository.currentSettings() {
                engineConfigRows(settings)
            }
        }
    }

    private func effectiveSpeeds(for settings: AppSettings) -> (download: Int64, upload: Int64) {
        if let presetID = settings.activeSpeedPresetID,
           let preset = settings.speedPresets.first(where: { $0.id == presetID }) {
            return (preset.maxDownloadSpeed, preset.maxUploadSpeed)
        }
        return (settings.maxDownloadSpeed, settings.maxUploadSpeed)
    }

    @ViewBuilder
    private func engineConfigRows(_ settings: AppSettings) -> some View {
        let speeds = effectiveSpeeds(for: settings)

        sessionRow(
            icon: "arrow.down.to.line.compact",
            label: String(localized: "并发下载"),
            value: "\(settings.maxConcurrentDownloads)"
        )

        sessionRow(
            icon: "speedometer",
            label: String(localized: "下载限速"),
            value: AppSettings.formatSpeed(speeds.download)
        )

        if speeds.upload > 0 || viewModel.peakUploadSpeed > 0 {
            sessionRow(
                icon: "speedometer",
                label: String(localized: "上传限速"),
                value: AppSettings.formatSpeed(speeds.upload)
            )
        }

        sessionRow(
            icon: "point.3.connected.trianglepath.dotted",
            label: String(localized: "单任务连接"),
            value: "\(settings.defaultConnectionCount)"
        )

        sessionRow(
            icon: "arrow.counterclockwise",
            label: String(localized: "自动重试"),
            value: "\(settings.autoRetryCount)"
        )

        sessionRow(
            icon: "scissors",
            label: String(localized: "最小分片"),
            value: "\(settings.minSplitSize) MB"
        )

        sessionRow(
            icon: "square.3.layers.3d.down.left",
            label: String(localized: "分片策略"),
            value: (PieceSelectionAlgorithm(rawValue: settings.pieceSelectionAlgorithm) ?? .default).displayName
        )
    }

    // MARK: - Helpers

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
