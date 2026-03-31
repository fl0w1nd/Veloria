import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Root view hosting the sidebar navigation, main download list, and status bar.
struct ContentView: View {
    @State private var selectedFilter: SidebarFilter = .all
    @State private var searchText = ""
    @State private var selectedItems = Set<UUID>()
    @State private var showAddDownload = false
    @State private var showBatchAdd = false
    @State private var isDropTargeted = false
    @State private var errorMessage: String?
    @State private var showFlowPanel = true
    @Environment(\.modelContext) private var modelContext
    @Environment(DownloadService.self) private var downloadService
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
                        showAddDownload: $showAddDownload,
                        showBatchAdd: $showBatchAdd,
                        onItemClick: { itemID in
                            selectedItems = [itemID]
                            guard showFlowPanel else { return }
                            flowViewModel.showTask(for: itemID, modelContext: modelContext)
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
            .onChange(of: downloadService.snapshotVersion) {
                if let snapshot = downloadService.latestSnapshot {
                    flowViewModel.ingestSnapshot(snapshot)
                    if showFlowPanel {
                        flowViewModel.refreshSelection(modelContext: modelContext)
                    }
                } else {
                    flowViewModel.handleDisconnect()
                }
            }
            .onAppear {
                flowViewModel.isPanelVisible = showFlowPanel
                flowViewModel.refreshSelection(modelContext: modelContext)
                flowViewModel.handleSelectionChange(selectedItems, modelContext: modelContext)
            }
            .onChange(of: selectedItems) { _, newSelection in
                guard showFlowPanel else { return }
                flowViewModel.handleSelectionChange(newSelection, modelContext: modelContext)
            }
        }
        .navigationTitle("")
        .searchable(
            text: $searchText,
            placement: .toolbar,
            prompt: String(localized: "搜索下载")
        )
        .frame(minWidth: 800, minHeight: 500)
        .sheet(isPresented: $showAddDownload) {
            AddDownloadSheet { url, fileName, saveDir, connections, headers in
                Task {
                    await addDownload(
                        url: url,
                        fileName: fileName,
                        saveDirectory: saveDir,
                        connections: connections,
                        headers: headers
                    )
                }
            }
        }
        .sheet(isPresented: $showBatchAdd) {
            BatchAddSheet { urls, saveDir, connections in
                Task {
                    for url in urls {
                        let fileName = URLMetadataService.extractFileName(from: url)
                        await addDownload(
                            url: url,
                            fileName: fileName,
                            saveDirectory: saveDir,
                            connections: connections,
                            headers: nil
                        )
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .addURLRequested)) { _ in
            showAddDownload = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .batchAddRequested)) { _ in
            showBatchAdd = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleFlowPanel)) { _ in
            withAnimation(.easeInOut(duration: 0.25)) {
                showFlowPanel.toggle()
            }
            flowViewModel.isPanelVisible = showFlowPanel
            if showFlowPanel {
                flowViewModel.refreshSelection(modelContext: modelContext)
                flowViewModel.handleSelectionChange(selectedItems, modelContext: modelContext)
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
    }

    // MARK: - Download

    @MainActor
    private func addDownload(
        url: String,
        fileName: String,
        saveDirectory: String,
        connections: Int,
        headers: [String: String]?
    ) async {
        guard downloadService.isConnected else {
            errorMessage = String(localized: "aria2 未连接，无法添加下载。请检查连接后重试。")
            return
        }
        do {
            _ = try await downloadService.addDownload(
                url: url,
                fileName: fileName,
                saveDirectory: saveDirectory,
                connectionCount: connections,
                customHeaders: headers
            )
        } catch {
            errorMessage = error.localizedDescription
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
                .strokeBorder(.blue.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [8]))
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
                            let settings = try? AppSettings.current(in: modelContext)
                            let fileName = URLMetadataService.extractFileName(from: url.absoluteString)
                            let dir = settings?.defaultSaveDirectory
                                ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path()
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
                        let settings = try? AppSettings.current(in: modelContext)
                        let dir = settings?.defaultSaveDirectory
                            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path()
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
