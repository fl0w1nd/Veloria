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
    private(set) var latestSnapshot: Aria2PollSnapshot?
    /// Monotonically increasing counter bumped on each poll update; cheap Equatable trigger.
    private(set) var snapshotVersion: UInt64 = 0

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

            await applySettings()
            await reconcileOnRestart()
            await reconcilePendingTasks()
            startPolling()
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

    /// Attempt to restart aria2 and reconnect after a disconnect.
    func reconnect() async {
        debugLog("Attempting reconnect...")
        await stop()
        await start()
    }

    private func startPolling() {
        Task {
            await poller.start(
                handler: { [weak self] snapshot in
                    Task { @MainActor [weak self] in
                        self?.handlePollUpdate(snapshot)
                    }
                },
                onDisconnect: { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.handleDisconnect()
                    }
                }
            )
        }
    }

    /// Called by the poller when consecutive RPC failures exceed the threshold.
    private func handleDisconnect() {
        guard isConnected else { return }
        isConnected = false
        globalStat = nil
        latestSnapshot = nil
        snapshotVersion &+= 1

        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.statusRawValue == "downloading" }
        )
        if let activeItems = try? modelContext.fetch(descriptor) {
            for item in activeItems {
                item.speed = 0
            }
            try? modelContext.save()
        }

        debugLog("aria2 connection lost — speeds zeroed, isConnected=false")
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

        let settingsRetries = (try? AppSettings.current(in: modelContext))?.autoRetryCount ?? 3
        let item = DownloadItem(
            url: url,
            fileName: fileName,
            saveDirectory: saveDirectory,
            connectionCount: connectionCount,
            maxRetries: settingsRetries,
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
    /// - Throws on aria2 errors other than "GID not found".
    func removeDownload(_ item: DownloadItem, deleteFile: Bool = false) async throws {
        if let gid = item.aria2Gid {
            do {
                _ = try await rpcClient.forceRemove(gid: gid)
                try? await rpcClient.removeDownloadResult(gid: gid)
            } catch let error as Aria2Error where error.isGidNotFound {
                debugLog("removeDownload: GID already gone — \(error)")
            }
        }

        if deleteFile {
            let fm = FileManager.default
            let filePath = (item.saveDirectory as NSString).appendingPathComponent(item.fileName)
            try? fm.removeItem(atPath: filePath)
            try? fm.removeItem(atPath: filePath + ".aria2")
        }

        modelContext.delete(item)
        try modelContext.save()
    }

    /// Retry a failed download.
    /// - Parameter effectiveMaxRetries: Override for item.maxRetries, typically from AppSettings.autoRetryCount.
    func retryDownload(_ item: DownloadItem, effectiveMaxRetries: Int? = nil) async throws {
        let limit = effectiveMaxRetries ?? item.maxRetries
        guard item.status == .failed, item.retryCount < limit else { return }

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

    // MARK: - Settings

    /// Push current AppSettings to aria2 via changeGlobalOption (called once at startup).
    private func applySettings() async {
        guard let settings = try? AppSettings.current(in: modelContext) else { return }
        var options: [String: String] = [
            "max-overall-download-limit": String(settings.maxDownloadSpeed),
            "max-overall-upload-limit": String(settings.maxUploadSpeed),
            "max-concurrent-downloads": String(settings.maxConcurrentDownloads),
        ]
        if let globalID = settings.globalProxyID,
           let proxy = settings.proxyConfigs.first(where: { $0.id == globalID }),
           !proxy.url.isEmpty {
            options["all-proxy"] = proxy.url
        }
        try? await rpcClient.changeGlobalOption(options)
        debugLog("Applied runtime settings to aria2")
    }

    /// Push a specific set of options to aria2 — called by Settings UI on change.
    /// Silently does nothing if aria2 is unreachable.
    func applySettingsChange(_ options: [String: String]) async {
        do {
            try await rpcClient.changeGlobalOption(options)
            debugLog("Pushed settings change: \(options.keys.joined(separator: ", "))")
        } catch {
            debugLog("applySettingsChange failed (aria2 may be offline): \(error)")
        }
    }

    // MARK: - Reconciliation

    /// Resubmit orphaned pending items that have no aria2 GID.
    private func reconcilePendingTasks() async {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.statusRawValue == "pending" && $0.aria2Gid == nil }
        )
        guard let orphans = try? modelContext.fetch(descriptor), !orphans.isEmpty else { return }
        debugLog("Reconciling \(orphans.count) pending orphan(s)")

        for item in orphans {
            do {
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
            } catch {
                item.status = .failed
                debugLog("Reconcile failed for \(item.fileName): \(error)")
            }
        }
        try? modelContext.save()
    }

    /// On restart, verify downloading/queued items still exist in aria2.
    private func reconcileOnRestart() async {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate {
                $0.statusRawValue == "downloading" || $0.statusRawValue == "queued"
            }
        )
        guard let items = try? modelContext.fetch(descriptor), !items.isEmpty else { return }
        debugLog("Reconciling \(items.count) active/queued item(s) after restart")

        for item in items {
            guard let gid = item.aria2Gid else {
                // No GID → treat as orphan, resubmit
                do {
                    let newGid = try await rpcClient.addUri(
                        urls: [item.url],
                        options: [
                            "dir": item.saveDirectory,
                            "out": item.fileName,
                            "split": String(item.connectionCount),
                            "max-connection-per-server": String(item.connectionCount),
                        ]
                    )
                    item.aria2Gid = newGid
                    item.status = .downloading
                } catch {
                    item.status = .failed
                }
                continue
            }

            do {
                let status = try await rpcClient.tellStatus(gid: gid)
                item.status = status.downloadStatus
                item.downloadedBytes = mergedCompletedBytes(
                    current: item.downloadedBytes,
                    remote: status.completedBytes,
                    status: status.downloadStatus
                )
                if status.totalBytes > 0 { item.totalBytes = status.totalBytes }
            } catch {
                // aria2 doesn't know this GID — resubmit
                do {
                    let newGid = try await rpcClient.addUri(
                        urls: [item.url],
                        options: [
                            "dir": item.saveDirectory,
                            "out": item.fileName,
                            "split": String(item.connectionCount),
                            "max-connection-per-server": String(item.connectionCount),
                        ]
                    )
                    item.aria2Gid = newGid
                    item.status = .downloading
                } catch {
                    item.status = .failed
                    debugLog("Reconcile restart failed for \(item.fileName): \(error)")
                }
            }
        }
        try? modelContext.save()
    }

    // MARK: - Poll Handler

    private func handlePollUpdate(_ snapshot: Aria2PollSnapshot) {
        globalStat = snapshot.globalStat
        latestSnapshot = snapshot
        snapshotVersion &+= 1

        for task in snapshot.allTasks {
            updateLocalItem(from: task)
        }

        try? modelContext.save()
    }

    /// Sync aria2 task status -> local SwiftData model.
    private func updateLocalItem(from task: Aria2TaskStatus) {
        let gid = task.gid
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.aria2Gid == gid }
        )

        guard let item = try? modelContext.fetch(descriptor).first else { return }

        let previousStatus = item.status
        item.status = task.downloadStatus
        item.downloadedBytes = mergedCompletedBytes(
            current: item.downloadedBytes,
            remote: task.completedBytes,
            status: task.downloadStatus
        )
        item.speed = task.speed

        if task.totalBytes > 0 {
            item.totalBytes = task.totalBytes
        }

        if task.downloadStatus == .completed && item.completedAt == nil {
            item.completedAt = Date()
            let filePath = (item.saveDirectory as NSString).appendingPathComponent(item.fileName)
            let settings = try? AppSettings.current(in: modelContext)
            NotificationService.notifyDownloadComplete(
                fileName: item.fileName,
                path: filePath,
                showNotification: settings?.showNotificationOnComplete ?? true,
                playSound: settings?.playSoundOnComplete ?? true
            )
        }

        // Auto-retry on transition to failed
        if task.downloadStatus == .failed && previousStatus != .failed {
            let settingsRetries = (try? AppSettings.current(in: modelContext))?.autoRetryCount ?? item.maxRetries
            if item.retryCount < settingsRetries {
                debugLog("Auto-retrying \(item.fileName) (\(item.retryCount + 1)/\(settingsRetries))")
                Task {
                    try? await retryDownload(item, effectiveMaxRetries: settingsRetries)
                }
            }
        }
    }

    func mergedCompletedBytes(
        current: Int64,
        remote: Int64,
        status: DownloadStatus
    ) -> Int64 {
        if status == .paused, remote == 0, current > 0 {
            return current
        }
        return remote
    }

    private func debugLog(_ message: String) {
        #if DEBUG
        print("[Veloria] \(message)")
        #endif
    }
}
