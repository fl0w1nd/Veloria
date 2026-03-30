import SwiftUI
import SwiftData

/// Main content area displaying the list of downloads with a rich table.
struct DownloadListView: View {
    let filter: SidebarFilter
    @Binding var searchText: String
    @Binding var selectedItems: Set<PersistentIdentifier>
    @Query(sort: \DownloadItem.createdAt, order: .reverse) private var allItems: [DownloadItem]
    @Environment(\.modelContext) private var modelContext

    private var filteredItems: [DownloadItem] {
        var items = allItems

        switch filter {
        case .all:
            break
        case .active:
            items = items.filter {
                $0.status == .downloading || $0.status == .pending || $0.status == .queued
            }
        case .completed:
            items = items.filter { $0.status == .completed }
        case .failed:
            items = items.filter { $0.status == .failed }
        case .category(let categoryId):
            items = items.filter { $0.category?.id == categoryId }
        }

        if !searchText.isEmpty {
            items = items.filter {
                $0.fileName.localizedCaseInsensitiveContains(searchText)
                    || $0.url.localizedCaseInsensitiveContains(searchText)
                    || ($0.domain?.localizedCaseInsensitiveContains(searchText) ?? false)
            }
        }

        return items
    }

    var body: some View {
        Group {
            if filteredItems.isEmpty {
                emptyState
            } else {
                downloadTable
            }
        }
        .toolbar { toolbarContent }
    }

    // MARK: - Download Table

    private var downloadTable: some View {
        Table(filteredItems) {
            TableColumn(String(localized: "文件名")) { (item: DownloadItem) in
                DownloadRowView(item: item)
            }
            .width(min: 250, ideal: 400)

            TableColumn(String(localized: "大小")) { (item: DownloadItem) in
                Text(ByteCountFormatter.formatted(item.totalBytes))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)

            TableColumn(String(localized: "状态")) { (item: DownloadItem) in
                DownloadStatusBadge(status: item.status)
            }
            .width(min: 70, ideal: 90)

            TableColumn(String(localized: "速度")) { (item: DownloadItem) in
                speedCell(for: item)
            }
            .width(min: 80, ideal: 100)

            TableColumn(String(localized: "日期")) { (item: DownloadItem) in
                Text(item.createdAt, style: .date)
                    .foregroundStyle(.tertiary)
            }
            .width(min: 80, ideal: 100)
        }
        .tableStyle(.bordered(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: PersistentIdentifier.self) { ids in
            contextMenuContent(for: ids)
        }
    }

    @ViewBuilder
    private func speedCell(for item: DownloadItem) -> some View {
        if item.status == .downloading, item.speed > 0 {
            Text(ByteCountFormatter.formattedSpeed(item.speed))
                .monospacedDigit()
                .foregroundStyle(.blue)
        } else {
            Text("")
        }
    }

    // MARK: - Context Menu

    @ViewBuilder
    private func contextMenuContent(for ids: Set<PersistentIdentifier>) -> some View {
        let items = filteredItems.filter { ids.contains($0.persistentModelID) }

        if items.contains(where: { $0.status == .downloading }) {
            Button(String(localized: "暂停")) {
                // TODO: wire to DownloadService
            }
        }

        if items.contains(where: { $0.status == .paused }) {
            Button(String(localized: "继续")) {
                // TODO: wire to DownloadService
            }
        }

        if items.contains(where: { $0.status == .failed }) {
            Button(String(localized: "重试")) {
                // TODO: wire to DownloadService
            }
        }

        Divider()

        if items.contains(where: { $0.status == .completed }) {
            Button(String(localized: "在 Finder 中显示")) {
                for item in items where item.status == .completed {
                    let path = (item.saveDirectory as NSString)
                        .appendingPathComponent(item.fileName)
                    NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
                }
            }
        }

        Button(String(localized: "复制链接")) {
            let urls = items.map(\.url).joined(separator: "\n")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(urls, forType: .string)
        }

        Divider()

        Button(String(localized: "删除"), role: .destructive) {
            for item in items {
                modelContext.delete(item)
            }
            try? modelContext.save()
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        ContentUnavailableView {
            Label(
                String(localized: "暂无下载"),
                systemImage: "arrow.down.to.line"
            )
            .font(.title2)
        } description: {
            Text(String(localized: "点击工具栏的 + 按钮或从浏览器截获下载"))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                NotificationCenter.default.post(
                    name: .addURLRequested, object: nil
                )
            } label: {
                Label(String(localized: "添加链接"), systemImage: "plus")
            }
            .help(String(localized: "添加链接"))

            Button {
                // TODO: pause all
            } label: {
                Label(String(localized: "全部暂停"), systemImage: "pause.fill")
            }
            .help(String(localized: "全部暂停"))

            Button {
                // TODO: resume all
            } label: {
                Label(String(localized: "全部继续"), systemImage: "play.fill")
            }
            .help(String(localized: "全部继续"))

            Button {
                let items = filteredItems.filter {
                    selectedItems.contains($0.persistentModelID)
                }
                for item in items {
                    modelContext.delete(item)
                }
                try? modelContext.save()
                selectedItems.removeAll()
            } label: {
                Label(String(localized: "删除选中"), systemImage: "trash")
            }
            .help(String(localized: "删除选中项"))
            .disabled(selectedItems.isEmpty)
        }
    }
}
