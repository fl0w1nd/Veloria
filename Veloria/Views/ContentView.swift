import SwiftUI
import UniformTypeIdentifiers

/// Root view hosting the sidebar navigation, main download list, and status bar.
struct ContentView: View {
    @State private var selectedFilter: SidebarFilter = .all
    @State private var searchText = ""
    @State private var selectedItems = Set<UUID>()
    @State private var showAddDownloadSheet = false
    @State private var addDownloadSheetMode: AddDownloadSheetMode = .link
    @State private var isDropTargeted = false
    @State private var errorMessage: String?
    @State private var showFlowPanel = true
    @State private var duplicateTask: TaskRuntimeState?
    @State private var pendingAddAction: (@MainActor () async -> Void)?
    @Environment(DownloadRuntimeStore.self) private var runtimeStore
    @Environment(DownloadCommandService.self) private var commandService
    @Environment(EngineSessionCoordinator.self) private var coordinator
    @Environment(DownloadFlowViewModel.self) private var flowViewModel

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selectedFilter)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
        } detail: {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    DownloadListView(
                        filter: selectedFilter,
                        searchText: $searchText,
                        selectedItems: $selectedItems,
                        showAddDownloadSheet: $showAddDownloadSheet,
                        addDownloadSheetMode: $addDownloadSheetMode,
                        onItemClick: { itemID in
                            selectedItems = [itemID]
                            guard showFlowPanel else { return }
                            flowViewModel.showTask(for: itemID)
                        },
                        onBackgroundClick: {
                            selectedItems.removeAll()
                            guard showFlowPanel else { return }
                            flowViewModel.showGlobal()
                        }
                    )
                    .frame(maxHeight: .infinity)
                    Divider()
                        .opacity(0.5)
                    StatusBarView()
                        .background(Color(.windowBackgroundColor))
                }

                if showFlowPanel {
                    Divider()
                    DownloadFlowPanel()
                        .frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .onChange(of: runtimeStore.snapshotVersion) {
                if let snapshot = coordinator.latestSnapshot {
                    flowViewModel.ingestSnapshot(snapshot)
                    if showFlowPanel {
                        flowViewModel.refreshSelection()
                    }
                } else {
                    flowViewModel.handleDisconnect()
                }
            }
            .onAppear {
                flowViewModel.isPanelVisible = showFlowPanel
                flowViewModel.refreshSelection()
                flowViewModel.handleSelectionChange(selectedItems)

                // Load cumulative stats baseline and wire drain callback
                if let settings = try? coordinator.repository.currentSettings() {
                    flowViewModel.loadCumulativeBaseline(
                        downloaded: settings.cumulativeDownloadedBytes,
                        uploaded: settings.cumulativeUploadedBytes
                    )
                }
                coordinator.onDrainSessionStats = { [weak flowViewModel] in
                    flowViewModel?.drainSessionDelta() ?? (0, 0)
                }
            }
            .onChange(of: selectedItems) { _, newSelection in
                guard showFlowPanel else { return }
                flowViewModel.handleSelectionChange(newSelection)
            }
        }
        .navigationTitle("")
        .searchable(
            text: $searchText,
            placement: .toolbar,
            prompt: String(localized: "搜索下载")
        )
        .frame(minWidth: 800, minHeight: 500)
        .sheet(isPresented: $showAddDownloadSheet) {
            AddDownloadSheet(initialMode: addDownloadSheetMode) {
                url, fileName, saveDir, connections, headers, proxyURL, proxyAlias, minSplit, pieceAlgo in
                Task {
                    await addDownload(
                        url: url,
                        fileName: fileName,
                        saveDirectory: saveDir,
                        connections: connections,
                        headers: headers,
                        proxyURL: proxyURL,
                        proxyAlias: proxyAlias,
                        minSplitSize: minSplit,
                        pieceSelectionAlgorithm: pieceAlgo
                    )
                }
            } onBatchDownload: { urls, saveDir, connections, proxyURL, proxyAlias, minSplit, pieceAlgo in
                Task {
                    await addBatchDownloads(
                        urls: urls,
                        saveDirectory: saveDir,
                        connections: connections,
                        proxyURL: proxyURL,
                        proxyAlias: proxyAlias,
                        minSplitSize: minSplit,
                        pieceSelectionAlgorithm: pieceAlgo
                    )
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .addDownloadSheetRequested)) { notification in
            presentAddDownloadSheet(notification.addDownloadSheetMode ?? .link)
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleFlowPanel)) { _ in
            withAnimation(.easeInOut(duration: 0.25)) {
                showFlowPanel.toggle()
            }
            flowViewModel.isPanelVisible = showFlowPanel
            if showFlowPanel {
                flowViewModel.refreshSelection()
                flowViewModel.handleSelectionChange(selectedItems)
            }
        }
        .onDisappear {
            flowViewModel.isPanelVisible = false
        }
        .overlay {
            if isDropTargeted {
                dropOverlay
            }
        }
        .onDrop(of: [.url, .text, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
            return true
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
        .alert(
            String(localized: "任务已存在"),
            isPresented: .init(
                get: { duplicateTask != nil },
                set: { if !$0 { duplicateTask = nil; pendingAddAction = nil } }
            ),
            presenting: duplicateTask
        ) { _ in
            Button(duplicatePrimaryTitle(for: duplicateTask?.status ?? .pending)) {
                if let task = duplicateTask { handleDuplicatePrimary(task) }
            }
            Button(String(localized: "仍然添加")) {
                let action = pendingAddAction
                duplicateTask = nil
                pendingAddAction = nil
                Task { await action?() }
            }
            Button(String(localized: "取消"), role: .cancel) {
                duplicateTask = nil
                pendingAddAction = nil
            }
        } message: { task in
            Text(duplicateMessage(for: task))
        }
    }

    // MARK: - Download

    @MainActor
    private func addDownload(
        url: String,
        fileName: String,
        saveDirectory: String,
        connections: Int,
        headers: [String: String]?,
        proxyURL: String? = nil,
        proxyAlias: String? = nil,
        minSplitSize: Int? = nil,
        pieceSelectionAlgorithm: String? = nil
    ) async {
        guard runtimeStore.isConnected else {
            errorMessage = String(localized: "aria2 未连接，无法添加下载。请检查连接后重试。")
            return
        }

        if let existing = commandService.findExistingTask(url: url) {
            duplicateTask = existing
            pendingAddAction = {
                let uniqueName = commandService.generateUniqueFileName(
                    baseName: fileName,
                    in: saveDirectory
                )
                do {
                    _ = try await commandService.addDownload(
                        url: url,
                        fileName: uniqueName,
                        saveDirectory: saveDirectory,
                        connectionCount: connections,
                        customHeaders: headers,
                        proxyURL: proxyURL,
                        proxyAlias: proxyAlias,
                        minSplitSize: minSplitSize,
                        pieceSelectionAlgorithm: pieceSelectionAlgorithm
                    )
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            return
        }

        do {
            _ = try await commandService.addDownload(
                url: url,
                fileName: fileName,
                saveDirectory: saveDirectory,
                connectionCount: connections,
                customHeaders: headers,
                proxyURL: proxyURL,
                proxyAlias: proxyAlias,
                minSplitSize: minSplitSize,
                pieceSelectionAlgorithm: pieceSelectionAlgorithm
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func addBatchDownloads(
        urls: [String],
        saveDirectory: String,
        connections: Int,
        proxyURL: String? = nil,
        proxyAlias: String? = nil,
        minSplitSize: Int? = nil,
        pieceSelectionAlgorithm: String? = nil
    ) async {
        for url in urls {
            let fileName = URLMetadataService.extractFileName(from: url)
            await addDownload(
                url: url,
                fileName: fileName,
                saveDirectory: saveDirectory,
                connections: connections,
                headers: nil,
                proxyURL: proxyURL,
                proxyAlias: proxyAlias,
                minSplitSize: minSplitSize,
                pieceSelectionAlgorithm: pieceSelectionAlgorithm
            )
        }
    }

    private func presentAddDownloadSheet(_ mode: AddDownloadSheetMode) {
        addDownloadSheetMode = mode
        showAddDownloadSheet = true
    }

    // MARK: - Duplicate Alert

    private func handleDuplicatePrimary(_ task: TaskRuntimeState) {
        switch task.status {
        case .paused:
            Task {
                do {
                    try await commandService.resumeDownload(id: task.id)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        default:
            break
        }
        selectedItems = [task.id]
        if showFlowPanel { flowViewModel.showTask(for: task.id) }
        duplicateTask = nil
    }

    private func duplicatePrimaryTitle(for status: DownloadStatus) -> String {
        return switch status {
        case .paused:
            String(localized: "继续下载")
        case .downloading, .queued, .pending, .completed, .failed:
            String(localized: "显示任务")
        }
    }

    private func duplicateMessage(for task: TaskRuntimeState) -> String {
        let name = task.fileName
        return switch task.status {
        case .downloading:
            String(localized: "「\(name)」正在下载中。")
        case .queued, .pending:
            String(localized: "「\(name)」正在排队等待中。")
        case .paused:
            String(localized: "「\(name)」已暂停。")
        case .completed, .failed:
            String(localized: "「\(name)」\(task.status.displayName)。")
        }
    }

    // MARK: - Drop

    private var dropOverlay: some View {
        ZStack {
            Color.blue.opacity(0.08)
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.blue)
                Text(String(localized: "拖放链接以添加下载"))
                    .font(.headline)
                    .foregroundStyle(.blue)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    .blue.opacity(0.4),
                    style: StrokeStyle(lineWidth: 2, dash: [8])
                )
                .padding(8)
        )
        .allowsHitTesting(false)
    }

    private func handleDrop(_ providers: [NSItemProvider]) {
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url, URLMetadataService.isValidURL(url.absoluteString) {
                        Task { @MainActor in
                            let settings = try? coordinator.repository.currentSettings()
                            let fileName = URLMetadataService.extractFileName(
                                from: url.absoluteString
                            )
                            let dir = settings?.defaultSaveDirectory
                                ?? FileManager.default.urls(
                                    for: .downloadsDirectory,
                                    in: .userDomainMask
                                ).first?.path()
                                ?? "~/Downloads"
                            await addDownload(
                                url: url.absoluteString,
                                fileName: fileName,
                                saveDirectory: dir,
                                connections: settings?.defaultConnectionCount ?? 8,
                                headers: nil
                            )
                        }
                    }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text else { return }
                    let urls = text.split(separator: "\n")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { URLMetadataService.isValidURL($0) }
                    Task { @MainActor in
                        let settings = try? coordinator.repository.currentSettings()
                        let dir = settings?.defaultSaveDirectory
                            ?? FileManager.default.urls(
                                for: .downloadsDirectory,
                                in: .userDomainMask
                            ).first?.path()
                            ?? "~/Downloads"
                        for urlStr in urls {
                            let fileName = URLMetadataService.extractFileName(from: urlStr)
                            await addDownload(
                                url: urlStr,
                                fileName: fileName,
                                saveDirectory: dir,
                                connections: settings?.defaultConnectionCount ?? 8,
                                headers: nil
                            )
                        }
                    }
                }
            }
        }
    }
}
