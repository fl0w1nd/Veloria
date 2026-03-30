import SwiftUI
import SwiftData

/// Bottom status bar showing aria2 connection status and global stats.
struct StatusBarView: View {
    @Query private var allItems: [DownloadItem]
    @Environment(DownloadService.self) private var downloadService

    private var activeCount: Int {
        allItems.filter { $0.status == .downloading }.count
    }

    private var totalSpeed: Int64 {
        allItems.filter { $0.status == .downloading }
            .reduce(0) { $0 + $1.speed }
    }

    var body: some View {
        HStack(spacing: 16) {
            connectionIndicator

            Divider()
                .frame(height: 12)

            Label(
                "\(allItems.count)",
                systemImage: "arrow.down.to.line"
            )
            .foregroundStyle(.secondary)
            .font(.caption)

            if activeCount > 0 {
                Label(
                    String(localized: "\(activeCount) 个活动中"),
                    systemImage: "bolt.fill"
                )
                .foregroundStyle(.blue)
                .font(.caption)
            }

            Spacer()

            if totalSpeed > 0 {
                HStack(spacing: 4) {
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
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var connectionIndicator: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(downloadService.isConnected ? .green : .red)
                .frame(width: 6, height: 6)
            Text(downloadService.isConnected
                 ? String(localized: "aria2 已连接")
                 : String(localized: "aria2 未连接"))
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
}
