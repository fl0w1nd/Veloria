import SwiftUI

/// Compact badge showing download status with icon and label.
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
        HStack(spacing: 4) {
            Image(systemName: status.iconName)
                .symbolRenderingMode(.hierarchical)
                .font(.caption2)
            Text(status.displayName)
                .font(.caption)
        }
        .foregroundStyle(tintColor)
    }
}
