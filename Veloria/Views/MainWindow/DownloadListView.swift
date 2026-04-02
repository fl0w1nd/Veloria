import AppKit
import SwiftUI

/// Main content area displaying the list of downloads with a rich table.
///
/// Reads from `DownloadRuntimeStore` instead of SwiftData `@Query`,
/// eliminating high-frequency database-driven redraws.
struct DownloadListView: View {
    let filter: SidebarFilter
    @Binding var searchText: String
    @Binding var selectedItems: Set<UUID>
    @Binding var showAddDownload: Bool
    @Binding var showBatchAdd: Bool
    let onItemClick: (UUID) -> Void
    let onBackgroundClick: () -> Void
    @Environment(DownloadRuntimeStore.self) private var runtimeStore
    @Environment(DownloadCommandService.self) private var commandService
    @State private var errorMessage: String?
    @State private var pendingDeleteItems: [TaskRuntimeState] = []
    @State private var showDeleteConfirmation = false
    @State private var deleteFilesOnDelete = false
    @State private var showPurgeHistoryConfirmation = false

    private var filteredItems: [TaskRuntimeState] {
        var items = runtimeStore.sortedTasks

        switch filter {
        case .all:
            break
        case .active:
            items = items.filter {
                $0.status == .downloading || $0.status == .pending || $0.status == .queued
            }
        case .waiting:
            items = items.filter { $0.status == .paused }
        case .completed:
            items = items.filter { $0.status == .completed }
        case .failed:
            items = items.filter { $0.status == .failed }
        case .category(let categoryId):
            items = items.filter { $0.categoryID == categoryId }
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
        .sheet(
            isPresented: $showDeleteConfirmation,
            onDismiss: resetDeleteRequest
        ) {
            deleteConfirmationSheet
        }
        .confirmationDialog(
            String(localized: "确认删除全部历史记录"),
            isPresented: $showPurgeHistoryConfirmation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "删除全部历史记录"), role: .destructive) {
                purgeHistory()
            }
            Button(String(localized: "取消"), role: .cancel) {}
        } message: {
            Text(String(localized: "将删除所有已完成和失败的下载记录，不会删除文件。"))
        }
    }

    // MARK: - Download Table

    private var downloadTable: some View {
        Table(of: TaskRuntimeState.self, selection: $selectedItems) {
            TableColumn("") { task in
                DownloadRowView(task: task)
            }
        } rows: {
            ForEach(filteredItems) { task in
                TableRow(task)
            }
        }
        .tableColumnHeaders(.hidden)
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .background {
            TableClickObserver(
                rowIDs: filteredItems.map(\.id),
                onItemClick: onItemClick,
                onBackgroundClick: onBackgroundClick
            )
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            contextMenuContent(for: ids)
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
                            try await commandService.pauseDownload(id: item.id)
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
                            try await commandService.resumeDownload(id: item.id)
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
                            try await commandService.retryDownload(id: item.id)
                        } catch { errorMessage = error.localizedDescription }
                    }
                }
            }
        }

        Divider()

        if items.contains(where: { $0.status == .completed }) {
            Button(String(localized: "打开文件")) {
                for item in items where item.status == .completed {
                    NSWorkspace.shared.open(URL(fileURLWithPath: item.filePath))
                }
            }
        }

        Button(String(localized: "在 Finder 中显示")) {
            for item in items {
                let url = URL(fileURLWithPath: item.filePath)
                if FileManager.default.fileExists(atPath: item.filePath) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } else {
                    NSWorkspace.shared.selectFile(
                        nil,
                        inFileViewerRootedAtPath: item.saveDirectory
                    )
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

    private func requestDelete(_ items: [TaskRuntimeState]) {
        guard !items.isEmpty else { return }
        pendingDeleteItems = items
        deleteFilesOnDelete = false
        showDeleteConfirmation = true
    }

    private func performDelete(deleteFile: Bool) {
        let items = pendingDeleteItems
        resetDeleteRequest()
        selectedItems.subtract(items.map(\.id))
        Task {
            for item in items {
                do {
                    try await commandService.removeDownload(
                        id: item.id,
                        deleteFile: deleteFile
                    )
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func resetDeleteRequest() {
        pendingDeleteItems.removeAll()
        deleteFilesOnDelete = false
    }

    // MARK: - Keyboard Actions

    private func togglePauseSelected() {
        let items = visibleSelectedItems
        Task {
            for item in items {
                do {
                    switch item.status {
                    case .downloading, .pending, .queued:
                        try await commandService.pauseDownload(id: item.id)
                    case .paused:
                        try await commandService.resumeDownload(id: item.id)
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
            NSWorkspace.shared.open(URL(fileURLWithPath: item.filePath))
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

    private var visibleSelectedItems: [TaskRuntimeState] {
        filteredItems.filter { selectedItems.contains($0.id) }
    }

    private var hasVisibleSelection: Bool { !visibleSelectedItems.isEmpty }

    private var pausableSelected: [TaskRuntimeState] {
        visibleSelectedItems.filter {
            $0.status == .downloading || $0.status == .pending || $0.status == .queued
        }
    }

    private var resumableSelected: [TaskRuntimeState] {
        visibleSelectedItems.filter { $0.status == .paused }
    }

    private var hasActiveDownloads: Bool {
        runtimeStore.tasks.values.contains {
            $0.status == .downloading || $0.status == .pending || $0.status == .queued
        }
    }

    private var hasPausedDownloads: Bool {
        runtimeStore.tasks.values.contains { $0.status == .paused }
    }

    private var hasHistoryRecords: Bool {
        runtimeStore.tasks.values.contains { $0.status == .completed || $0.status == .failed }
    }

    private var deleteConfirmationSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(String(localized: "确认删除"))
                .font(.headline)

            Text(String(localized: "将删除 \(pendingDeleteItems.count) 项下载记录，此操作不可撤销。"))
                .foregroundStyle(.secondary)

            Toggle(String(localized: "同时删除文件"), isOn: $deleteFilesOnDelete)

            HStack {
                Spacer()

                Button(String(localized: "取消"), role: .cancel) {
                    showDeleteConfirmation = false
                }

                Button(String(localized: "删除"), role: .destructive) {
                    performDelete(deleteFile: deleteFilesOnDelete)
                    showDeleteConfirmation = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 360)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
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

            Button {
                if hasVisibleSelection {
                    Task { await pauseSelected() }
                } else {
                    Task { await commandService.pauseAll() }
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

            Button {
                if hasVisibleSelection {
                    Task { await resumeSelected() }
                } else {
                    Task { await commandService.resumeAll() }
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

            Button(role: .destructive) {
                showPurgeHistoryConfirmation = true
            } label: {
                Label(String(localized: "删除全部历史记录"), systemImage: "clock.arrow.circlepath")
            }
            .help(String(localized: "删除全部已完成和失败记录"))
            .disabled(!hasHistoryRecords)
        }
    }

    // MARK: - Selection-scoped Actions

    private func pauseSelected() async {
        for item in pausableSelected {
            do {
                try await commandService.pauseDownload(id: item.id)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func resumeSelected() async {
        for item in resumableSelected {
            do {
                try await commandService.resumeDownload(id: item.id)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func purgeHistory() {
        let purgedIDs = Set(
            runtimeStore.tasks.values
                .filter { $0.status == .completed || $0.status == .failed }
                .map(\.id)
        )

        Task {
            do {
                try await commandService.purgeHistory()
                selectedItems.subtract(purgedIDs)
                if selectedItems.isEmpty {
                    onBackgroundClick()
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - AppKit Click Observer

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
            let recognizer = NSClickGestureRecognizer(
                target: self,
                action: #selector(handleClick(_:))
            )
            recognizer.delegate = self
            recognizer.buttonMask = 0x1
            return recognizer
        }()

        init(
            onItemClick: @escaping (UUID) -> Void,
            onBackgroundClick: @escaping () -> Void
        ) {
            self.onItemClick = onItemClick
            self.onBackgroundClick = onBackgroundClick
        }

        func attach(to view: NSView) {
            guard let scrollView = enclosingScrollView(from: view),
                  let tableView = scrollView.documentView as? NSTableView
            else {
                return
            }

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

        func gestureRecognizer(
            _ gestureRecognizer: NSGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: NSGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func handleClick(_ recognizer: NSClickGestureRecognizer) {
            guard let observedClipView, let tableView else { return }

            let locationInClipView = recognizer.location(in: observedClipView)
            let locationInTable = tableView.convert(
                locationInClipView,
                from: observedClipView
            )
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
               scrollView.documentView is NSTableView
            {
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
