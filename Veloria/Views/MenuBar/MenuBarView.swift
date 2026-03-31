import SwiftUI

/// Menu bar dropdown showing active downloads and quick actions.
///
/// Reads from `DownloadRuntimeStore` instead of SwiftData `@Query`.
struct MenuBarView: View {
    @Environment(DownloadRuntimeStore.self) private var runtimeStore
    let appLifecycleController: AppLifecycleController

    private let contentMinHeight: CGFloat = 96

    private var activeItems: [TaskRuntimeState] {
        runtimeStore.menuBarTasks
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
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
                            ForEach(activeItems) { task in
                                menuBarRow(for: task)
                                if task.id != activeItems.last?.id {
                                    Divider()
                                        .padding(.horizontal, 12)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 300)
                }
            }
            .frame(maxWidth: .infinity, minHeight: contentMinHeight, alignment: .top)

            Divider()

            HStack {
                Button(String(localized: "打开 Veloria")) {
                    appLifecycleController.showMainWindow()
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

    private func menuBarRow(for task: TaskRuntimeState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                FileTypeIcon(fileName: task.fileName)
                    .frame(width: 18, height: 18)

                Text(task.fileName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .font(.callout)

                Spacer()

                if task.status == .downloading {
                    Text(ByteCountFormatter.formattedSpeed(task.speed))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.blue)
                }
            }

            if task.status == .downloading {
                HStack(spacing: 8) {
                    ProgressView(value: task.progress)
                        .progressViewStyle(.linear)
                        .tint(.blue)

                    Text("\(Int(task.progress * 100))%")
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
