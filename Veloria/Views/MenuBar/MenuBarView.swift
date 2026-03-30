import SwiftUI
import SwiftData

/// Menu bar dropdown showing active downloads and quick actions.
struct MenuBarView: View {
    @Query(
        filter: #Predicate<DownloadItem> {
            $0.statusRawValue == "downloading" || $0.statusRawValue == "pending"
        },
        sort: \DownloadItem.createdAt,
        order: .reverse
    ) private var activeItems: [DownloadItem]

    var body: some View {
        VStack(spacing: 0) {
            if activeItems.isEmpty {
                Text(String(localized: "暂无进行中的下载"))
                    .foregroundStyle(.secondary)
                    .padding()
            } else {
                ForEach(activeItems) { item in
                    menuBarRow(for: item)
                    Divider()
                }
            }

            Divider()

            Button(String(localized: "打开 Veloria")) {
                NSApp.activate()
            }
            .keyboardShortcut("o")
            .padding(.horizontal)
            .padding(.vertical, 8)

            Divider()

            Button(String(localized: "退出")) {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .frame(width: 320)
    }

    private func menuBarRow(for item: DownloadItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                FileTypeIcon(fileName: item.fileName)
                    .frame(width: 16, height: 16)
                Text(item.fileName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(ByteCountFormatter.formattedSpeed(item.speed))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            if item.status == .downloading {
                ProgressView(value: item.progress)
                    .progressViewStyle(.linear)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }
}
