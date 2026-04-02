import SwiftUI
import SwiftData

/// Bottom status bar: connection status, task counts, global speed, speed control.
///
/// Reads entirely from `DownloadRuntimeStore` and `DownloadFlowViewModel`.
/// No `@Query` — the runtime store is the single truth source.
struct StatusBarView: View {
    @Environment(DownloadRuntimeStore.self) private var runtimeStore
    @Environment(DownloadFlowViewModel.self) private var flowViewModel
    @Environment(EngineSessionCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var modelContext
    @State private var showSpeedPopover = false
    @State private var settings: AppSettings?

    private var totalDownloadSpeed: Int64 {
        flowViewModel.globalStat?.currentDownloadSpeed ?? 0
    }

    private var totalUploadSpeed: Int64 {
        flowViewModel.globalStat?.currentUploadSpeed ?? 0
    }

    private var totalConnections: Int {
        flowViewModel.activeTasks.reduce(0) { $0 + $1.connectionCount }
    }

    var body: some View {
        HStack(spacing: 0) {
            connectionIndicator

            separator

            Label(
                String(
                    format: String(localized: "总任务 %@"),
                    "\(runtimeStore.taskCount)"
                ),
                systemImage: "arrow.down.to.line"
            )
            .foregroundStyle(.secondary)
            .font(.caption)

            separator

            speedLimitButton

            Spacer()

            HStack(spacing: 10) {
                if totalConnections > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "link")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                        Text("\(totalConnections)")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                }

                if totalDownloadSpeed > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down")
                            .font(.caption2)
                            .foregroundStyle(.blue)
                        Text(ByteCountFormatter.formattedSpeed(totalDownloadSpeed))
                            .monospacedDigit()
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                }

                if totalUploadSpeed > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up")
                            .font(.caption2)
                            .foregroundStyle(.green)
                        Text(ByteCountFormatter.formattedSpeed(totalUploadSpeed))
                            .monospacedDigit()
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
        .task {
            settings = try? AppSettings.current(in: modelContext)
        }
    }

    // MARK: - Speed Limit Button

    private var speedModeLabel: String {
        guard let settings else { return String(localized: "默认") }
        if let presetID = settings.activeSpeedPresetID,
           let preset = settings.speedPresets.first(where: { $0.id == presetID }) {
            return preset.name
        }
        return String(localized: "默认")
    }

    private var speedLimitButton: some View {
        Button {
            showSpeedPopover.toggle()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "gauge.with.needle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .symbolRenderingMode(.hierarchical)
                Text(speedModeLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
        .help(String(localized: "速度限制"))
        .popover(isPresented: $showSpeedPopover, arrowEdge: .top) {
            SpeedLimitPopover()
        }
    }

    // MARK: - Connection Indicator

    private var connectionIndicator: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(runtimeStore.isConnected ? .green : .red)
                .frame(width: 6, height: 6)
            Text(runtimeStore.isConnected
                 ? String(localized: "本机 aria2 已连接")
                 : String(localized: "本机 aria2 未连接"))
                .font(.caption)
                .foregroundStyle(.secondary)

            if !runtimeStore.isConnected {
                Button(String(localized: "重新连接")) {
                    Task { await coordinator.reconnect() }
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.blue)
            }
        }
    }

    private var separator: some View {
        Text("︱")
            .font(.caption2)
            .foregroundStyle(.quaternary)
            .padding(.horizontal, 6)
    }
}
