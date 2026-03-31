import SwiftUI

/// A single row in the download table showing file icon, name, and progress.
struct DownloadRowView: View {
    let item: DownloadItem
    


    var body: some View {
        HStack(spacing: 12) {
            FileTypeIcon(fileName: item.fileName)
                .frame(width: 32, height: 32)
                .shadow(color: .black.opacity(0.1), radius: 1, y: 1)

            VStack(alignment: .leading, spacing: 5) {
                // 1. Title Row
                HStack(spacing: 6) {
                    Text(item.fileName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .font(.headline)
                    
                    if let domain = item.domain {
                        Text(domain)
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(Color.secondary.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }

                    Spacer()
                }

                // 2. Permanent Progress Bar
                if item.status == .downloading {
                    AnimatedProgressView(value: item.progress)
                } else {
                    ProgressView(value: item.progress)
                        .progressViewStyle(.linear)
                        .tint(staticProgressColor)
                        .opacity(item.progress > 0 || item.status == .failed ? 1 : 0.4)
                        .frame(height: 6)
                }

                // 3. Meta Row
                HStack(spacing: 4) {
                    Text("\(ByteCountFormatter.formatted(item.downloadedBytes)) / \(item.totalBytes.map { ByteCountFormatter.formatted($0) } ?? String(localized: "未知"))")
                        .monospacedDigit()
                    
                    Text("·")
                    
                    if item.status == .downloading, item.speed > 0 {
                        Text(ByteCountFormatter.formattedSpeed(item.speed))
                            .contentTransition(.numericText())
                            .monospacedDigit()
                        Text("·")
                        Text(calculateETA())
                            .monospacedDigit()
                    } else {
                        Text(item.createdAt, formatter: detailedDateFormatter)
                    }
                    
                    Spacer()
                    
                    DownloadStatusBadge(status: item.status)
                        .scaleEffect(0.9, anchor: .trailing)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 4)
    }

    private var staticProgressColor: Color? {
        switch item.status {
        case .completed: return .green
        case .failed: return .red
        default: return .secondary
        }
    }
    
    private func calculateETA() -> String {
        guard let total = item.totalBytes, total > 0, item.speed > 0 else {
            return "—"
        }
        let remainingBytes = total - item.downloadedBytes
        let seconds = Double(remainingBytes) / Double(item.speed)
        let s = Int(seconds)
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \((s % 3600) / 60)m"
    }

}

private let detailedDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f
}()

// MARK: - Animated Progress View

/// Gradient progress bar that avoids GeometryReader to prevent layout
/// instability during high-frequency @Query refreshes in Table rows.
private struct AnimatedProgressView: View {
    let value: Double

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .frame(height: 6)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.blue.opacity(0.8), .cyan],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .mask(alignment: .leading) {
                        Rectangle()
                            .scaleEffect(x: max(0.001, value), anchor: .leading)
                    }
            }
            .clipShape(Capsule())
    }
}
