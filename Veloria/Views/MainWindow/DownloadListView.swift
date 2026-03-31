import AppKit
import SwiftUI
import SwiftData

/// Main content area displaying the list of downloads with a rich table.
struct DownloadListView: View {
    let filter: SidebarFilter
    @Binding var searchText: String
    @Binding var selectedItems: Set<UUID>
    @Binding var showAddDownload: Bool
    @Binding var showBatchAdd: Bool
    let onItemClick: (UUID) -> Void
    let onBackgroundClick: () -> Void
    @Query(sort: \DownloadItem.createdAt, order: .reverse) private var allItems: [DownloadItem]
    @Environment(DownloadService.self) private var downloadService
    @State private var errorMessage: String?
    @State private var pendingDeleteItems: [DownloadItem] = []
    @State private var showDeleteConfirmation = false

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
        .onDeleteCommand { requestDelete(visibleSelectedItems) }
        .onKeyPress(.space) {
            togglePauseSelected()
            return .handled
        }
        .onKeyPress(.return) {
            openSelected()
            return .handled
        }
        .alert(
            String(localized: "操作失败"),
            isPresented: .init(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button(String(localized: "好"), role: .cancel) {}
        } message: {
            if let errorMessage { Text(errorMessage) }
        }
        .confirmationDialog(
            String(localized: "确认删除"),
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "仅删除记录"), role: .destructive) {
                performDelete(deleteFile: false)
            }
            Button(String(localized: "删除记录和文件"), role: .destructive) {
                performDelete(deleteFile: true)
            }
            Button(String(localized: "取消"), role: .cancel) {
                pendingDeleteItems.removeAll()
            }
        } message: {
            let count = pendingDeleteItems.count
            Text(String(localized: "将删除 \(count) 项下载记录，此操作不可撤销。"))
        }
    }

    // MARK: - Download Table

    private var downloadTable: some View {
        Table(of: DownloadItem.self, selection: $selectedItems) {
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
        } rows: {
            ForEach(filteredItems) { item in
                TableRow(item)
            }
        }
        .background {
            TableClickObserver(
                rowIDs: filteredItems.map(\.id),
                onItemClick: onItemClick,
                onBackgroundClick: onBackgroundClick
            )
        }
        .tableStyle(.bordered(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: UUID.self) { ids in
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
    private func contextMenuContent(for ids: Set<UUID>) -> some View {
        let items = filteredItems.filter { ids.contains($0.id) }

        if items.contains(where: { $0.status == .downloading }) {
            Button(String(localized: "暂停")) {
                Task {
                    for item in items where item.status == .downloading {
                        do {
                            try await downloadService.pauseDownload(item)
                        } catch { errorMessage = error.localizedDescription }
                    }
                }
            }
        }

        if items.contains(where: { $0.status == .paused }) {
            Button(String(localized: "继续")) {
                Task {
                    for item in items where item.status == .paused {
                        do {
                            try await downloadService.resumeDownload(item)
                        } catch { errorMessage = error.localizedDescription }
                    }
                }
            }
        }

        if items.contains(where: { $0.status == .failed }) {
            Button(String(localized: "重试")) {
                Task {
                    for item in items where item.status == .failed {
                        do {
                            try await downloadService.retryDownload(item)
                        } catch { errorMessage = error.localizedDescription }
                    }
                }
            }
        }

        Divider()

        if items.contains(where: { $0.status == .completed }) {
            Button(String(localized: "打开文件")) {
                for item in items where item.status == .completed {
                    let path = (item.saveDirectory as NSString)
                        .appendingPathComponent(item.fileName)
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                }
            }
        }

        Button(String(localized: "在 Finder 中显示")) {
            for item in items {
                let path = (item.saveDirectory as NSString)
                    .appendingPathComponent(item.fileName)
                let url = URL(fileURLWithPath: path)
                if FileManager.default.fileExists(atPath: path) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } else {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: item.saveDirectory)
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
            requestDelete(items)
        }
    }

    // MARK: - Delete Confirmation Flow

    private func requestDelete(_ items: [DownloadItem]) {
        guard !items.isEmpty else { return }
        pendingDeleteItems = items
        showDeleteConfirmation = true
    }

    private func performDelete(deleteFile: Bool) {
        let items = pendingDeleteItems
        pendingDeleteItems.removeAll()
        selectedItems.subtract(items.map(\.id))
        Task {
            for item in items {
                do {
                    try await downloadService.removeDownload(item, deleteFile: deleteFile)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Keyboard Actions

    private func togglePauseSelected() {
        let items = visibleSelectedItems
        Task {
            for item in items {
                do {
                    switch item.status {
                    case .downloading, .pending, .queued:
                        try await downloadService.pauseDownload(item)
                    case .paused:
                        try await downloadService.resumeDownload(item)
                    default:
                        break
                    }
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func openSelected() {
        let items = visibleSelectedItems
        for item in items where item.status == .completed {
            let path = (item.saveDirectory as NSString).appendingPathComponent(item.fileName)
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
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

    /// Selected items that are currently visible in the filtered list.
    private var visibleSelectedItems: [DownloadItem] {
        filteredItems.filter { selectedItems.contains($0.id) }
    }

    /// Whether the pause/resume buttons should target visible selected items.
    private var hasVisibleSelection: Bool { !visibleSelectedItems.isEmpty }

    /// Selected items that can be paused (downloading / pending / queued).
    private var pausableSelected: [DownloadItem] {
        visibleSelectedItems.filter {
            $0.status == .downloading || $0.status == .pending || $0.status == .queued
        }
    }

    /// Selected items that can be resumed (paused).
    private var resumableSelected: [DownloadItem] {
        visibleSelectedItems.filter { $0.status == .paused }
    }

    /// Whether any download in the list is currently active (for global mode).
    private var hasActiveDownloads: Bool {
        allItems.contains { $0.status == .downloading || $0.status == .pending || $0.status == .queued }
    }

    /// Whether any download in the list is currently paused (for global mode).
    private var hasPausedDownloads: Bool {
        allItems.contains { $0.status == .paused }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                showAddDownload = true
            } label: {
                Label(String(localized: "添加链接"), systemImage: "plus")
            }
            .help(String(localized: "添加链接"))

            Button {
                showBatchAdd = true
            } label: {
                Label(String(localized: "批量添加"), systemImage: "list.bullet.rectangle")
            }
            .help(String(localized: "批量添加下载"))

            // Smart pause button: selection-aware
            Button {
                if hasVisibleSelection {
                    Task { await pauseSelected() }
                } else {
                    Task { await downloadService.pauseAll() }
                }
            } label: {
                Label(
                    hasVisibleSelection
                        ? String(localized: "暂停选中")
                        : String(localized: "全部暂停"),
                    systemImage: "pause.fill"
                )
            }
            .help(
                hasVisibleSelection
                    ? String(localized: "暂停选中项")
                    : String(localized: "暂停所有下载")
            )
            .disabled(hasVisibleSelection ? pausableSelected.isEmpty : !hasActiveDownloads)

            // Smart resume button: selection-aware
            Button {
                if hasVisibleSelection {
                    Task { await resumeSelected() }
                } else {
                    Task { await downloadService.resumeAll() }
                }
            } label: {
                Label(
                    hasVisibleSelection
                        ? String(localized: "继续选中")
                        : String(localized: "全部继续"),
                    systemImage: "play.fill"
                )
            }
            .help(
                hasVisibleSelection
                    ? String(localized: "继续选中项")
                    : String(localized: "继续所有暂停的下载")
            )
            .disabled(hasVisibleSelection ? resumableSelected.isEmpty : !hasPausedDownloads)

            Button {
                requestDelete(visibleSelectedItems)
            } label: {
                Label(String(localized: "删除选中"), systemImage: "trash")
            }
            .help(String(localized: "删除选中项"))
            .disabled(visibleSelectedItems.isEmpty)
        }
    }

    // MARK: - Selection-scoped Actions

    private func pauseSelected() async {
        for item in pausableSelected {
            do {
                try await downloadService.pauseDownload(item)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func resumeSelected() async {
        for item in resumableSelected {
            do {
                try await downloadService.resumeDownload(item)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct TableClickObserver: NSViewRepresentable {
    let rowIDs: [UUID]
    let onItemClick: (UUID) -> Void
    let onBackgroundClick: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onItemClick: onItemClick, onBackgroundClick: onBackgroundClick)
    }

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.rowIDs = rowIDs
        context.coordinator.onItemClick = onItemClick
        context.coordinator.onBackgroundClick = onBackgroundClick
        DispatchQueue.main.async {
            context.coordinator.attach(to: nsView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSGestureRecognizerDelegate {
        var rowIDs: [UUID] = []
        var onItemClick: (UUID) -> Void
        var onBackgroundClick: () -> Void

        private weak var observedClipView: NSClipView?
        private weak var tableView: NSTableView?
        private lazy var recognizer: NSClickGestureRecognizer = {
            let recognizer = NSClickGestureRecognizer(target: self, action: #selector(handleClick(_:)))
            recognizer.delegate = self
            recognizer.buttonMask = 0x1
            return recognizer
        }()

        init(onItemClick: @escaping (UUID) -> Void, onBackgroundClick: @escaping () -> Void) {
            self.onItemClick = onItemClick
            self.onBackgroundClick = onBackgroundClick
        }

        func attach(to view: NSView) {
            guard let scrollView = enclosingScrollView(from: view),
                  let tableView = scrollView.documentView as? NSTableView
            else {
                return
            }

            // SwiftUI Table selection is reliable for keyboard/programmatic changes,
            // but physical pointer clicks can miss or reorder selection callbacks.
            // Observe hit-testing at the AppKit table boundary so row clicks and
            // background clicks always produce explicit panel navigation intents.
            let clipView = scrollView.contentView
            guard observedClipView !== clipView else {
                self.tableView = tableView
                return
            }

            observedClipView?.removeGestureRecognizer(recognizer)
            clipView.addGestureRecognizer(recognizer)
            observedClipView = clipView
            self.tableView = tableView
        }

        func gestureRecognizer(_ gestureRecognizer: NSGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer) -> Bool {
            true
        }

        @objc private func handleClick(_ recognizer: NSClickGestureRecognizer) {
            guard let observedClipView, let tableView else { return }

            let locationInClipView = recognizer.location(in: observedClipView)
            let locationInTable = tableView.convert(locationInClipView, from: observedClipView)
            let row = tableView.row(at: locationInTable)

            guard row >= 0, row < rowIDs.count else {
                onBackgroundClick()
                return
            }

            onItemClick(rowIDs[row])
        }

        private func enclosingScrollView(from view: NSView) -> NSScrollView? {
            var current: NSView? = view
            while let candidate = current {
                if let scrollView = findScrollView(in: candidate) {
                    return scrollView
                }
                current = candidate.superview
            }
            return nil
        }

        private func findScrollView(in root: NSView) -> NSScrollView? {
            if let scrollView = root as? NSScrollView,
               scrollView.documentView is NSTableView {
                return scrollView
            }

            for subview in root.subviews {
                if let match = findScrollView(in: subview) {
                    return match
                }
            }

            return nil
        }
    }
}
