import SwiftUI

/// A single row in the download table showing file icon, name, and progress.
struct DownloadRowView: View {
    let item: DownloadItem

    var body: some View {
        HStack(spacing: 10) {
            FileTypeIcon(fileName: item.fileName)
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.fileName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .font(.body)

                if item.status == .downloading {
                    HStack(spacing: 6) {
                        ProgressView(value: item.progress)
                            .progressViewStyle(.linear)
                            .tint(.blue)

                        Text(percentString)
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .trailing)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var percentString: String {
        let pct = Int(item.progress * 100)
        return "\(pct)%"
    }
}
