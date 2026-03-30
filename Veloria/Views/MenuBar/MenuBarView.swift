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
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.title)
                        .foregroundStyle(.green)
                    Text(String(localized: "暂无进行中的下载"))
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                .padding(.vertical, 24)
                .padding(.horizontal)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(activeItems) { item in
                            menuBarRow(for: item)
                            if item.id != activeItems.last?.id {
                                Divider()
                                    .padding(.horizontal, 12)
                            }
                        }
                    }
                }
                .frame(maxHeight: 300)
            }

            Divider()

            HStack {
                Button(String(localized: "打开 Veloria")) {
                    NSApp.activate()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)

                Spacer()

                Button(String(localized: "退出")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .font(.callout)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 340)
    }

    private func menuBarRow(for item: DownloadItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                FileTypeIcon(fileName: item.fileName)
                    .frame(width: 18, height: 18)

                Text(item.fileName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .font(.callout)

                Spacer()

                if item.status == .downloading {
                    Text(ByteCountFormatter.formattedSpeed(item.speed))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.blue)
                }
            }

            if item.status == .downloading {
                HStack(spacing: 8) {
                    ProgressView(value: item.progress)
                        .progressViewStyle(.linear)
                        .tint(.blue)

                    Text("\(Int(item.progress * 100))%")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 30, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}
