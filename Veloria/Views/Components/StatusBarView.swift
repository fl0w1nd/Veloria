import SwiftUI
import SwiftData

/// Bottom status bar: connection status · task counts · global speed.
struct StatusBarView: View {
    @Query private var allItems: [DownloadItem]
    @Environment(DownloadService.self) private var downloadService

    private var totalSpeed: Int64 {
        allItems.filter { $0.status == .downloading }
            .reduce(0) { $0 + $1.speed }
    }

    var body: some View {
        HStack(spacing: 0) {
            connectionIndicator

            separator

            Label(
                String(localized: "总任务 \(allItems.count)"),
                systemImage: "arrow.down.to.line"
            )
            .foregroundStyle(.secondary)
            .font(.caption)

            Spacer()

            if totalSpeed > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "arrow.down")
                        .font(.caption2)
                        .foregroundStyle(.blue)
                    Text(ByteCountFormatter.formattedSpeed(totalSpeed))
                        .monospacedDigit()
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }

    // MARK: - Connection Indicator

    private var connectionIndicator: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(downloadService.isConnected ? .green : .red)
                .frame(width: 6, height: 6)
            Text(downloadService.isConnected
                 ? String(localized: "本机 aria2 已连接")
                 : String(localized: "本机 aria2 未连接"))
                .font(.caption)
                .foregroundStyle(.secondary)

            if !downloadService.isConnected {
                Button(String(localized: "重新连接")) {
                    Task { await downloadService.reconnect() }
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
