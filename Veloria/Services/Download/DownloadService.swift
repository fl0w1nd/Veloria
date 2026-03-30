import Foundation
import SwiftData

/// High-level download orchestration bridging SwiftData and aria2.
@MainActor
@Observable
final class DownloadService {
    private(set) var rpcClient: Aria2RPCClientProtocol
    let processManager: Aria2ProcessManager
    private var poller: Aria2StatusPoller
    private let modelContext: ModelContext

    private(set) var isConnected = false
    private(set) var globalStat: Aria2GlobalStat?

    /// Maximum concurrent downloads (forwarded to aria2).
    var maxConcurrentDownloads: Int = 5

    init(
        rpcClient: Aria2RPCClientProtocol,
        processManager: Aria2ProcessManager,
        modelContext: ModelContext
    ) {
        self.rpcClient = rpcClient
        self.processManager = processManager
        self.poller = Aria2StatusPoller(client: rpcClient)
        self.modelContext = modelContext
    }

    /// Reconfigure with a new RPC client (after secret is known).
    func reconfigure(rpcClient: Aria2RPCClientProtocol) {
        self.rpcClient = rpcClient
        self.poller = Aria2StatusPoller(client: rpcClient)
    }

    // MARK: - Lifecycle

    /// Start aria2 daemon and begin polling.
    func start() async {
        do {
            try await processManager.start()
            debugLog("aria2 process started and port ready")

            // RPC should be available now — retry a few times just in case
            var lastError: Error?
            for attempt in 1...3 {
                do {
                    let version = try await rpcClient.getVersion()
                    isConnected = true
                    debugLog("aria2 \(version.version) connected (attempt \(attempt))")
                    lastError = nil
                    break
                } catch {
                    lastError = error
                    debugLog("RPC attempt \(attempt)/3: \(error)")
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }

            if let lastError {
                isConnected = false
                debugLog("Failed to connect to aria2 RPC: \(lastError)")
                return
            }

            await poller.start { [weak self] snapshot in
                Task { @MainActor [weak self] in
                    self?.handlePollUpdate(snapshot)
                }
            }
        } catch {
            isConnected = false
            debugLog("Failed to start aria2: \(error)")
        }
    }

    /// Stop polling and terminate aria2.
    func stop() async {
        await poller.stop()
        await processManager.stop()
        isConnected = false
    }

    // MARK: - Download Operations

    /// Add a new download.
    func addDownload(
        url: String,
        fileName: String,
        saveDirectory: String,
        connectionCount: Int = 8,
        customHeaders: [String: String]? = nil
    ) async throws -> DownloadItem {
        var options: [String: String] = [
            "dir": saveDirectory,
            "out": fileName,
            "split": String(connectionCount),
            "max-connection-per-server": String(connectionCount),
        ]

        if let headers = customHeaders {
            let headerStrings = headers.map { "\($0.key): \($0.value)" }
            for (i, h) in headerStrings.enumerated() {
                options["header"] = i == 0 ? h : (options["header"]! + "\n" + h)
            }
        }

        let gid = try await rpcClient.addUri(urls: [url], options: options)

        let item = DownloadItem(
            url: url,
            fileName: fileName,
            saveDirectory: saveDirectory,
            connectionCount: connectionCount,
            customHeaders: customHeaders.flatMap { try? String(data: JSONEncoder().encode($0), encoding: .utf8) }
        )
        item.aria2Gid = gid
        item.status = .downloading

        if let category = try? CategoryManager.matchCategory(for: fileName, in: modelContext) {
            item.category = category
        }

        modelContext.insert(item)
        try modelContext.save()

        return item
    }

    /// Pause a download.
    func pauseDownload(_ item: DownloadItem) async throws {
        guard let gid = item.aria2Gid else { return }
        _ = try await rpcClient.pause(gid: gid)
        item.status = .paused
        try modelContext.save()
    }

    /// Resume a paused download.
    func resumeDownload(_ item: DownloadItem) async throws {
        guard let gid = item.aria2Gid else { return }
        _ = try await rpcClient.unpause(gid: gid)
        item.status = .downloading
        try modelContext.save()
    }

    /// Remove/cancel a download.
    func removeDownload(_ item: DownloadItem, deleteFile: Bool = false) async throws {
        if let gid = item.aria2Gid {
            _ = try? await rpcClient.forceRemove(gid: gid)
        }

        if deleteFile {
            let filePath = (item.saveDirectory as NSString).appendingPathComponent(item.fileName)
            try? FileManager.default.removeItem(atPath: filePath)
        }

        modelContext.delete(item)
        try modelContext.save()
    }

    /// Retry a failed download.
    func retryDownload(_ item: DownloadItem) async throws {
        guard item.status == .failed, item.retryCount < item.maxRetries else { return }

        item.retryCount += 1
        let gid = try await rpcClient.addUri(
            urls: [item.url],
            options: [
                "dir": item.saveDirectory,
                "out": item.fileName,
                "split": String(item.connectionCount),
                "max-connection-per-server": String(item.connectionCount),
            ]
        )
        item.aria2Gid = gid
        item.status = .downloading
        try modelContext.save()
    }

    /// Pause all active downloads.
    func pauseAll() async {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.statusRawValue == "downloading" }
        )
        guard let items = try? modelContext.fetch(descriptor) else { return }
        for item in items {
            try? await pauseDownload(item)
        }
    }

    /// Resume all paused downloads.
    func resumeAll() async {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.statusRawValue == "paused" }
        )
        guard let items = try? modelContext.fetch(descriptor) else { return }
        for item in items {
            try? await resumeDownload(item)
        }
    }

    // MARK: - Speed Control

    /// Set global download speed limit (0 = unlimited).
    func setSpeedLimit(bytesPerSecond: Int64) async throws {
        let limit = bytesPerSecond > 0 ? String(bytesPerSecond) : "0"
        try await rpcClient.changeGlobalOption([
            "max-overall-download-limit": limit
        ])
    }

    // MARK: - Poll Handler

    private func handlePollUpdate(_ snapshot: Aria2PollSnapshot) {
        globalStat = snapshot.globalStat

        for task in snapshot.allTasks {
            updateLocalItem(from: task)
        }

        try? modelContext.save()
    }

    /// Sync aria2 task status → local SwiftData model.
    private func updateLocalItem(from task: Aria2TaskStatus) {
        let gid = task.gid
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.aria2Gid == gid }
        )

        guard let item = try? modelContext.fetch(descriptor).first else { return }

        item.status = task.downloadStatus
        item.downloadedBytes = task.completedBytes
        item.speed = task.speed

        if task.totalBytes > 0 {
            item.totalBytes = task.totalBytes
        }

        if task.downloadStatus == .completed && item.completedAt == nil {
            item.completedAt = Date()
            let filePath = (item.saveDirectory as NSString).appendingPathComponent(item.fileName)
            NotificationService.notifyDownloadComplete(fileName: item.fileName, path: filePath)
        }
    }

    private func debugLog(_ message: String) {
        #if DEBUG
        print("[Veloria] \(message)")
        #endif
    }
}
