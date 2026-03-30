import SwiftUI

/// A single row in the download table showing file name, icon, and progress.
struct DownloadRowView: View {
    let item: DownloadItem

    var body: some View {
        HStack(spacing: 10) {
            FileTypeIcon(fileName: item.fileName)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.fileName)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if item.status == .downloading {
                    ProgressView(value: item.progress)
                        .progressViewStyle(.linear)
                        .frame(height: 4)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
