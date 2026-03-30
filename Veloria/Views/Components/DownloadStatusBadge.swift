import SwiftUI

/// Compact badge showing download status with icon.
struct DownloadStatusBadge: View {
    let status: DownloadStatus

    private var tintColor: Color {
        switch status {
        case .downloading: .blue
        case .completed: .green
        case .failed: .red
        case .paused: .orange
        case .pending, .queued: .secondary
        }
    }

    var body: some View {
        Label {
            Text(status.displayName)
                .font(.caption)
        } icon: {
            Image(systemName: status.iconName)
                .symbolRenderingMode(.multicolor)
                .font(.caption)
        }
        .foregroundStyle(tintColor)
    }
}
