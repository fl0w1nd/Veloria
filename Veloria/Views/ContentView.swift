import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Root view hosting the sidebar navigation, main download list, and status bar.
struct ContentView: View {
    @State private var selectedFilter: SidebarFilter = .all
    @State private var searchText = ""
    @State private var selectedItems = Set<PersistentIdentifier>()
    @State private var showAddDownload = false
    @State private var showBatchAdd = false
    @State private var isDropTargeted = false
    @Environment(\.modelContext) private var modelContext
    @Environment(DownloadService.self) private var downloadService

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selectedFilter)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
        } detail: {
            VStack(spacing: 0) {
                DownloadListView(
                    filter: selectedFilter,
                    searchText: $searchText,
                    selectedItems: $selectedItems,
                    showAddDownload: $showAddDownload,
                    showBatchAdd: $showBatchAdd
                )

                Divider()

                StatusBarView()
            }
        }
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
        .overlay {
            if isDropTargeted {
                dropOverlay
            }
        }
        .onDrop(of: [.url, .text, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
            return true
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
        if downloadService.isConnected {
            do {
                _ = try await downloadService.addDownload(
                    url: url,
                    fileName: fileName,
                    saveDirectory: saveDirectory,
                    connectionCount: connections,
                    customHeaders: headers
                )
            } catch {
                debugPrint("[Veloria] addDownload via aria2 failed: \(error), falling back to local")
                addDownloadLocally(
                    url: url, fileName: fileName,
                    saveDirectory: saveDirectory,
                    connections: connections, headers: headers
                )
            }
        } else {
            addDownloadLocally(
                url: url, fileName: fileName,
                saveDirectory: saveDirectory,
                connections: connections, headers: headers
            )
        }
    }

    /// Fallback: create DownloadItem locally when aria2 is not connected.
    private func addDownloadLocally(
        url: String,
        fileName: String,
        saveDirectory: String,
        connections: Int,
        headers: [String: String]?
    ) {
        let item = DownloadItem(
            url: url,
            fileName: fileName,
            saveDirectory: saveDirectory,
            connectionCount: connections,
            customHeaders: headers.flatMap {
                try? String(data: JSONEncoder().encode($0), encoding: .utf8)
            }
        )
        item.status = .pending

        if let category = try? CategoryManager.matchCategory(for: fileName, in: modelContext) {
            item.category = category
        }

        modelContext.insert(item)
        try? modelContext.save()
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
                            let fileName = URLMetadataService.extractFileName(from: url.absoluteString)
                            let dir = (try? AppSettings.current(in: modelContext))?.defaultSaveDirectory
                                ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path()
                                ?? "~/Downloads"
                            await addDownload(
                                url: url.absoluteString,
                                fileName: fileName,
                                saveDirectory: dir,
                                connections: 8,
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
                        let dir = (try? AppSettings.current(in: modelContext))?.defaultSaveDirectory
                            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path()
                            ?? "~/Downloads"
                        for urlStr in urls {
                            let fileName = URLMetadataService.extractFileName(from: urlStr)
                            await addDownload(
                                url: urlStr,
                                fileName: fileName,
                                saveDirectory: dir,
                                connections: 8,
                                headers: nil
                            )
                        }
                    }
                }
            }
        }
    }
}
