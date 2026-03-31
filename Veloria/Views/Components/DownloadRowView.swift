import SwiftUI

/// A single row in the download table showing file icon, name, and progress.
struct DownloadRowView: View {
    let task: TaskRuntimeState

    var body: some View {
        HStack(spacing: 12) {
            FileTypeIcon(fileName: task.fileName)
                .frame(width: 32, height: 32)
                .shadow(color: .black.opacity(0.1), radius: 1, y: 1)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(task.fileName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .font(.headline)
                    
                    if let domain = task.domain {
                        Text(domain)
                            .font(.system(size: 9, weight: .medium))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(Color.secondary.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }

                    Spacer()
                }

                if task.status == .downloading {
                    AnimatedProgressView(value: task.progress)
                } else {
                    ProgressView(value: task.progress)
                        .progressViewStyle(.linear)
                        .tint(staticProgressColor)
                        .opacity(task.progress > 0 || task.status == .failed ? 1 : 0.4)
                        .frame(height: 6)
                }

                HStack(spacing: 4) {
                    Text("\(ByteCountFormatter.formatted(task.downloadedBytes)) / \(task.totalBytes.map { ByteCountFormatter.formatted($0) } ?? String(localized: "未知"))")
                        .monospacedDigit()
                    
                    Text("·")
                    
                    if task.status == .downloading, task.speed > 0 {
                        Text(ByteCountFormatter.formattedSpeed(task.speed))
                            .contentTransition(.numericText())
                            .monospacedDigit()
                        Text("·")
                        Text(calculateETA())
                            .monospacedDigit()
                    } else {
                        Text(task.createdAt, formatter: detailedDateFormatter)
                    }
                    
                    Spacer()
                    
                    DownloadStatusBadge(status: task.status)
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
        switch task.status {
        case .completed: return .green
        case .failed: return .red
        default: return .secondary
        }
    }
    
    private func calculateETA() -> String {
        guard let total = task.totalBytes, total > 0, task.speed > 0 else {
            return "—"
        }
        let remainingBytes = total - task.downloadedBytes
        let seconds = Double(remainingBytes) / Double(task.speed)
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
