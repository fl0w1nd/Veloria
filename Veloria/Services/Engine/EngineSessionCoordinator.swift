import Foundation

/// Manages the aria2 engine lifecycle, polling, and connection state.
///
/// Extracted from the former monolithic `DownloadService` to separate
/// engine concerns (process, RPC, polling) from user-facing command
/// execution and SwiftData persistence.
///
/// Data flow:
///   EngineSessionCoordinator -> Aria2StatusPoller -> DownloadRuntimeStore
@MainActor
@Observable
final class EngineSessionCoordinator {

    private(set) var rpcClient: Aria2RPCClientProtocol
    let processManager: Aria2ProcessManager
    private var poller: Aria2StatusPoller
    private let runtimeStore: DownloadRuntimeStore
    let repository: DownloadRepository

    /// Latest raw snapshot for FlowViewModel time-series ingestion.
    private(set) var latestSnapshot: Aria2PollSnapshot?

    /// Fires when a task transitions to failed and is eligible for auto-retry.
    var onAutoRetryNeeded: ((_ taskID: UUID, _ effectiveMaxRetries: Int) async -> Void)?

    /// Fires when a download completes (for notifications).
    var onDownloadCompleted: ((_ fileName: String, _ filePath: String) -> Void)?

    /// Called by the persistence timer to drain session download/upload deltas
    /// from the FlowViewModel. Returns (downloadedDelta, uploadedDelta).
    var onDrainSessionStats: (() -> (downloaded: Int64, uploaded: Int64))?

    init(
        rpcClient: Aria2RPCClientProtocol,
        processManager: Aria2ProcessManager,
        runtimeStore: DownloadRuntimeStore,
        repository: DownloadRepository
    ) {
        self.rpcClient = rpcClient
        self.processManager = processManager
        self.poller = Aria2StatusPoller(client: rpcClient)
        self.runtimeStore = runtimeStore
        self.repository = repository
    }

    /// Reconfigure with a new RPC client (after secret is known).
    func reconfigure(rpcClient: Aria2RPCClientProtocol) {
        self.rpcClient = rpcClient
        self.poller = Aria2StatusPoller(client: rpcClient)
    }

    // MARK: - Lifecycle

    /// Start aria2 daemon, verify connection, apply settings, reconcile, begin polling.
    func start() async {
        do {
            try await processManager.start()
            debugLog("aria2 process started and port ready")

            var lastError: Error?
            for attempt in 1...3 {
                do {
                    let version = try await rpcClient.getVersion()
                    runtimeStore.setConnected(true)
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
                runtimeStore.setConnected(false)
                debugLog("Failed to connect to aria2 RPC: \(lastError)")
                return
            }

            await applySettings()
            await hydrateRuntimeStore()
            await reconcileOnRestart()
            await reconcilePendingTasks()
            startPolling()
            startPersistenceProjection()
        } catch {
            runtimeStore.setConnected(false)
            debugLog("Failed to start aria2: \(error)")
        }
    }

    /// Stop polling and terminate aria2.
    func stop() async {
        await poller.stop()
        persistenceTimer?.cancel()
        persistenceTimer = nil
        flushPersistence()
        await processManager.stop()
        runtimeStore.setConnected(false)
    }

    /// Attempt to restart aria2 and reconnect after a disconnect.
    func reconnect() async {
        debugLog("Attempting reconnect...")
        await stop()
        await start()
    }

    // MARK: - Polling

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

    private func handlePollUpdate(_ snapshot: Aria2PollSnapshot) {
        recoverOrphanedTasks(from: snapshot)
        latestSnapshot = snapshot
        let previousStates = captureAutoRetryStates()
        runtimeStore.ingestSnapshot(snapshot)
        checkAutoRetry(previousStates: previousStates, snapshot: snapshot)
        checkCompletions()
    }

    private func handleDisconnect() {
        guard runtimeStore.isConnected else { return }
        runtimeStore.setConnected(false)
        debugLog("aria2 connection lost — speeds zeroed, isConnected=false")
    }

    // MARK: - Auto-Retry Detection

    /// Capture pre-ingestion statuses for tasks that might fail.
    private func captureAutoRetryStates() -> [UUID: DownloadStatus] {
        var states: [UUID: DownloadStatus] = [:]
        for (id, task) in runtimeStore.tasks {
            states[id] = task.status
        }
        return states
    }

    private func checkAutoRetry(
        previousStates: [UUID: DownloadStatus],
        snapshot: Aria2PollSnapshot
    ) {
        for taskStatus in snapshot.allTasks where taskStatus.downloadStatus == .failed {
            guard let taskID = runtimeStore.task(forGID: taskStatus.gid)?.id,
                  let previous = previousStates[taskID],
                  previous != .failed else { continue }

            guard let task = runtimeStore.task(for: taskID) else { continue }
            let settingsRetries = (try? repository.currentSettings())?.autoRetryCount
                ?? task.maxRetries

            if task.retryCount < settingsRetries {
                debugLog("Auto-retrying \(task.fileName) (\(task.retryCount + 1)/\(settingsRetries))")
                Task { [weak self] in
                    await self?.onAutoRetryNeeded?(taskID, settingsRetries)
                }
            }
        }
    }

    // MARK: - Completion Notifications

    private func checkCompletions() {
        let urgentIDs = runtimeStore.urgentTaskIDs
        for id in urgentIDs {
            guard let task = runtimeStore.task(for: id),
                  task.status == .completed else { continue }
            let settings = try? repository.currentSettings()
            NotificationService.notifyDownloadComplete(
                fileName: task.fileName,
                path: task.filePath,
                showNotification: settings?.showNotificationOnComplete ?? true,
                playSound: settings?.playSoundOnComplete ?? true
            )
        }
    }

    // MARK: - Persistence Projection

    private var persistenceTimer: Task<Void, Never>?

    private func startPersistenceProjection() {
        persistenceTimer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { break }
                self?.flushPersistence()
            }
        }
    }

    /// Flush dirty tasks to SwiftData.
    private func flushPersistence() {
        let urgentIDs = runtimeStore.drainUrgentTaskIDs()
        let dirtyIDs = runtimeStore.drainDirtyTaskIDs()
        let allIDs = urgentIDs.union(dirtyIDs)
        if !allIDs.isEmpty {
            do {
                try repository.projectBatch(from: runtimeStore, ids: allIDs)
                debugLog("Projected \(allIDs.count) task(s) to SwiftData")
            } catch {
                debugLog("Persistence projection failed: \(error)")
            }
        }
        flushCumulativeStats()
    }

    /// Persist cumulative download/upload stats to AppSettings.
    private func flushCumulativeStats() {
        guard let delta = onDrainSessionStats?(),
              delta.downloaded > 0 || delta.uploaded > 0 else { return }
        do {
            guard let settings = try repository.currentSettings() else { return }
            settings.cumulativeDownloadedBytes += delta.downloaded
            settings.cumulativeUploadedBytes += delta.uploaded
            try repository.save()
        } catch {
            debugLog("Cumulative stats flush failed: \(error)")
        }
    }

    // MARK: - Startup Hydration

    /// Load persisted tasks into the runtime store at startup.
    private func hydrateRuntimeStore() async {
        do {
            let items = try repository.loadAll()
            let runtimeTasks = items.map { TaskRuntimeState(from: $0) }
            runtimeStore.registerBatch(runtimeTasks)
            debugLog("Hydrated \(runtimeTasks.count) task(s) into runtime store")
        } catch {
            debugLog("Failed to hydrate runtime store: \(error)")
        }
    }

    // MARK: - Reconciliation

    /// Recover active or waiting aria2 tasks that survived outside SwiftData
    /// so the main list and live flow panel stay consistent after local DB loss.
    func recoverOrphanedTasks(from snapshot: Aria2PollSnapshot) {
        for status in snapshot.activeTasks + snapshot.waitingTasks {
            if runtimeStore.task(forGID: status.gid) != nil {
                continue
            }

            if let existing = try? repository.fetchItem(gid: status.gid) {
                runtimeStore.register(TaskRuntimeState(from: existing))
                continue
            }

            let item = recoveredItem(from: status)
            if let category = try? repository.matchCategory(for: item.fileName) {
                item.category = category
            }

            do {
                try repository.insert(item)
                runtimeStore.register(TaskRuntimeState(from: item))
                debugLog("Recovered aria2 orphan task \(item.fileName) [\(status.gid)]")
            } catch {
                debugLog("Failed to recover orphan task [\(status.gid)]: \(error)")
            }
        }
    }

    /// Resubmit orphaned pending items that have no aria2 GID.
    private func reconcilePendingTasks() async {
        guard let orphans = try? repository.fetchOrphanedPendingItems(),
              !orphans.isEmpty else { return }
        debugLog("Reconciling \(orphans.count) pending orphan(s)")

        for item in orphans {
            do {
                var opts: [String: String] = [
                    "dir": item.saveDirectory,
                    "out": item.fileName,
                    "split": String(item.connectionCount),
                    "max-connection-per-server": String(item.connectionCount),
                ]
                if let mss = item.minSplitSize {
                    opts["min-split-size"] = "\(mss)M"
                }
                if let ps = item.pieceSelectionAlgorithm {
                    opts["stream-piece-selector"] = ps
                }
                let gid = try await rpcClient.addUri(
                    urls: [item.url],
                    options: opts
                )
                item.aria2Gid = gid
                item.status = .downloading

                runtimeStore.updateGID(for: item.id, newGID: gid)
                if var runtimeTask = runtimeStore.task(for: item.id) {
                    runtimeTask.status = .downloading
                    runtimeStore.register(runtimeTask)
                }
            } catch {
                item.status = .failed
                if var runtimeTask = runtimeStore.task(for: item.id) {
                    runtimeTask.status = .failed
                    runtimeStore.register(runtimeTask)
                }
                debugLog("Reconcile failed for \(item.fileName): \(error)")
            }
        }
        do {
            try repository.save()
        } catch {
            debugLog("Failed to save reconciled pending tasks: \(error)")
        }
    }

    /// On restart, verify downloading/queued items still exist in aria2.
    private func reconcileOnRestart() async {
        guard let items = try? repository.fetchActiveOrQueuedItems(),
              !items.isEmpty else { return }
        debugLog("Reconciling \(items.count) active/queued item(s) after restart")

        for item in items {
            guard let gid = item.aria2Gid else {
                await resubmitItem(item)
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

                if var runtimeTask = runtimeStore.task(for: item.id) {
                    runtimeTask.status = status.downloadStatus
                    runtimeTask.downloadedBytes = item.downloadedBytes
                    if status.totalBytes > 0 { runtimeTask.totalBytes = status.totalBytes }
                    runtimeStore.register(runtimeTask)
                }
            } catch {
                await resubmitItem(item)
            }
        }
        do {
            try repository.save()
        } catch {
            debugLog("Failed to save restart reconciliation: \(error)")
        }
    }

    private func resubmitItem(_ item: DownloadItem) async {
        do {
            var opts: [String: String] = [
                "dir": item.saveDirectory,
                "out": item.fileName,
                "split": String(item.connectionCount),
                "max-connection-per-server": String(item.connectionCount),
            ]
            if let mss = item.minSplitSize {
                opts["min-split-size"] = "\(mss)M"
            }
            if let ps = item.pieceSelectionAlgorithm {
                opts["stream-piece-selector"] = ps
            }
            let newGid = try await rpcClient.addUri(
                urls: [item.url],
                options: opts
            )
            item.aria2Gid = newGid
            item.status = .downloading

            runtimeStore.updateGID(for: item.id, newGID: newGid)
            if var runtimeTask = runtimeStore.task(for: item.id) {
                runtimeTask.aria2Gid = newGid
                runtimeTask.status = .downloading
                runtimeStore.register(runtimeTask)
            }
        } catch {
            item.status = .failed
            if var runtimeTask = runtimeStore.task(for: item.id) {
                runtimeTask.status = .failed
                runtimeStore.register(runtimeTask)
            }
            debugLog("Reconcile restart failed for \(item.fileName): \(error)")
        }
    }

    // MARK: - Settings

    /// Push current AppSettings to aria2 via changeGlobalOption.
    private func applySettings() async {
        guard let settings = try? repository.currentSettings() else { return }
        var options: [String: String] = [
            "max-overall-download-limit": String(settings.maxDownloadSpeed),
            "max-overall-upload-limit": String(settings.maxUploadSpeed),
            "max-concurrent-downloads": String(settings.maxConcurrentDownloads),
            "min-split-size": "\(settings.minSplitSize)M",
            "stream-piece-selector": settings.pieceSelectionAlgorithm,
        ]
        if let globalID = settings.globalProxyID,
           let proxy = settings.proxyConfigs.first(where: { $0.id == globalID }),
           !proxy.url.isEmpty {
            options["all-proxy"] = proxy.url
        }
        do {
            try await rpcClient.changeGlobalOption(options)
            debugLog("Applied runtime settings to aria2")
        } catch {
            debugLog("Failed to apply runtime settings to aria2: \(error)")
        }
    }

    /// Push a specific set of options to aria2 — called by Settings UI on change.
    func applySettingsChange(_ options: [String: String]) async {
        do {
            try await rpcClient.changeGlobalOption(options)
            debugLog("Pushed settings change: \(options.keys.joined(separator: ", "))")
        } catch {
            debugLog("applySettingsChange failed (aria2 may be offline): \(error)")
        }
    }

    // MARK: - Helpers

    private func mergedCompletedBytes(
        current: Int64,
        remote: Int64,
        status: DownloadStatus
    ) -> Int64 {
        if status == .paused, remote == 0, current > 0 {
            return current
        }
        return remote
    }

    private func recoveredItem(from status: Aria2TaskStatus) -> DownloadItem {
        let firstFile = status.files?.first
        let firstURI = firstFile?.uris?.first(where: { !$0.uri.isEmpty })
            ?? status.files?.lazy.compactMap(\.uris).flatMap { $0 }.first(where: { !$0.uri.isEmpty })

        let filePath = firstFile?.path
        let saveDirectory = status.dir
            ?? filePath.map { ($0 as NSString).deletingLastPathComponent }
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path()
            ?? NSHomeDirectory()

        let fileName = filePath
            .map { ($0 as NSString).lastPathComponent }
            .flatMap { $0.isEmpty ? nil : $0 }
            ?? status.bittorrent?.info?.name
            ?? firstURI.map { URLMetadataService.extractFileName(from: $0.uri) }
            ?? status.gid

        let item = DownloadItem(
            url: firstURI?.uri ?? "aria2://\(status.gid)",
            fileName: fileName,
            saveDirectory: saveDirectory,
            totalBytes: status.totalBytes > 0 ? status.totalBytes : nil,
            connectionCount: status.connectionCount > 0 ? status.connectionCount : 8
        )
        item.aria2Gid = status.gid
        item.status = status.downloadStatus
        item.downloadedBytes = status.completedBytes
        if status.downloadStatus == .completed {
            item.completedAt = Date()
        }
        return item
    }

    private func debugLog(_ message: String) {
        #if DEBUG
        print("[Veloria] \(message)")
        #endif
    }
}
