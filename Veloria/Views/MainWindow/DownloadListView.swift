import SwiftUI
import SwiftData

/// Main content area displaying the list of downloads.
struct DownloadListView: View {
    let filter: SidebarFilter
    @Binding var searchText: String
    @Query(sort: \DownloadItem.createdAt, order: .reverse) private var allItems: [DownloadItem]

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
            TableColumn(String(localized: "文件名")) { item in
                DownloadRowView(item: item)
            }
            .width(min: 200, ideal: 350)

            TableColumn(String(localized: "大小")) { item in
                Text(ByteCountFormatter.formatted(item.totalBytes))
                    .monospacedDigit()
            }
            .width(min: 60, ideal: 80)

            TableColumn(String(localized: "状态")) { item in
                DownloadStatusBadge(status: item.status)
            }
            .width(min: 70, ideal: 90)

            TableColumn(String(localized: "速度")) { item in
                if item.status == .downloading {
                    Text(ByteCountFormatter.formattedSpeed(item.speed))
                        .monospacedDigit()
                }
            }
            .width(min: 80, ideal: 100)

            TableColumn(String(localized: "日期")) { item in
                Text(item.createdAt, style: .date)
                    .foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 100)
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        ContentUnavailableView {
            Label(
                String(localized: "暂无下载"),
                systemImage: "arrow.down.to.line"
            )
        } description: {
            Text(String(localized: "点击工具栏的 + 按钮或从浏览器截获下载"))
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                // TODO: Add URL action
            } label: {
                Label(String(localized: "添加链接"), systemImage: "plus")
            }

            Button {
                // TODO: Pause all
            } label: {
                Label(String(localized: "全部暂停"), systemImage: "pause.fill")
            }

            Button {
                // TODO: Resume all
            } label: {
                Label(String(localized: "全部继续"), systemImage: "play.fill")
            }
        }
    }
}
