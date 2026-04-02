import Foundation
import SwiftData

struct DownloadCommandBatchResult: Sendable {
    let failedTaskIDs: [UUID]

    var hasFailures: Bool {
        !failedTaskIDs.isEmpty
    }
}

/// Handles user-initiated download commands (add, pause, resume, remove, retry).
///
/// This is the "write side" that was previously part of the monolithic
/// `DownloadService`. Each command:
/// 1. Sends an RPC call to aria2
/// 2. Updates the `DownloadRuntimeStore` (immediate UI feedback)
/// 3. Persists to `DownloadRepository` (durable record)
@MainActor
@Observable
final class DownloadCommandService {

    private let rpcClient: Aria2RPCClientProtocol
    private let runtimeStore: DownloadRuntimeStore
    private let repository: DownloadRepository

    init(
        rpcClient: Aria2RPCClientProtocol,
        runtimeStore: DownloadRuntimeStore,
        repository: DownloadRepository
    ) {
        self.rpcClient = rpcClient
        self.runtimeStore = runtimeStore
        self.repository = repository
    }

    var hasActiveDownloads: Bool {
        !runtimeStore.activeTasks.isEmpty
    }

    // MARK: - Add

    /// Add a new download via aria2 and register it in runtime + persistence.
    @discardableResult
    func addDownload(
        url: String,
        fileName: String,
        saveDirectory: String,
        connectionCount: Int = 8,
        customHeaders: [String: String]? = nil,
        proxyURL: String? = nil,
        proxyAlias: String? = nil,
        minSplitSize: Int? = nil,
        pieceSelectionAlgorithm: String? = nil
    ) async throws -> TaskRuntimeState {
        var options: [String: String] = [
            "dir": saveDirectory,
            "out": fileName,
            "split": String(connectionCount),
            "max-connection-per-server": String(connectionCount),
        ]

        if let minSplitSize {
            options["min-split-size"] = "\(minSplitSize)M"
        }
        if let pieceSelectionAlgorithm {
            options["stream-piece-selector"] = pieceSelectionAlgorithm
        }

        if let headers = customHeaders {
            let headerStrings = headers.map { "\($0.key): \($0.value)" }
            for (i, h) in headerStrings.enumerated() {
                options["header"] = i == 0 ? h : (options["header"]! + "\n" + h)
            }
        }

        if let proxyURL, !proxyURL.isEmpty {
            options["all-proxy"] = proxyURL
        }

        let gid = try await rpcClient.addUri(urls: [url], options: options)

        let settingsRetries = (try? repository.currentSettings())?.autoRetryCount ?? 3
        let item = DownloadItem(
            url: url,
            fileName: fileName,
            saveDirectory: saveDirectory,
            connectionCount: connectionCount,
            maxRetries: settingsRetries,
            customHeaders: customHeaders.flatMap {
                try? String(data: JSONEncoder().encode($0), encoding: .utf8)
            },
            activeProxyAlias: proxyAlias,
            activeProxyURL: proxyURL,
            minSplitSize: minSplitSize,
            pieceSelectionAlgorithm: pieceSelectionAlgorithm
        )
        item.aria2Gid = gid
        item.status = .downloading

        if let category = try? repository.matchCategory(for: fileName) {
            item.category = category
        }

        var runtimeTask = TaskRuntimeState(from: item)
        runtimeTask.aria2Gid = gid
        runtimeTask.status = .downloading

        do {
            try repository.insert(item)
        } catch {
            debugLog("addDownload persistence failed for \(fileName) [\(gid)]: \(error)")
            await rollbackAddedDownload(gid: gid, fileName: fileName)
            throw error
        }

        runtimeStore.register(runtimeTask)

        return runtimeTask
    }

    /// Find an in-progress task with the same URL (for duplicate detection).
    /// Only active tasks (downloading, paused, queued, pending) are considered;
    /// completed and failed tasks are treated as history.
    func findExistingTask(url: String) -> TaskRuntimeState? {
        runtimeStore.tasks.values.first {
            $0.url == url && $0.status.isActive
        }
    }

    /// Generate a unique file name by appending `(1)`, `(2)`, … until no
    /// conflict exists in the runtime store or on disk.
    func generateUniqueFileName(baseName: String, in saveDirectory: String) -> String {
        let ext = (baseName as NSString).pathExtension
        let stem = (baseName as NSString).deletingPathExtension
        let suffix = ext.isEmpty ? "" : ".\(ext)"

        var index = 1
        var candidate = "\(stem) (\(index))\(suffix)"
        while runtimeStore.tasks.values.contains(where: {
            $0.saveDirectory == saveDirectory && $0.fileName == candidate
        }) || FileManager.default.fileExists(
            atPath: (saveDirectory as NSString).appendingPathComponent(candidate)
        ) {
            index += 1
            candidate = "\(stem) (\(index))\(suffix)"
        }
        return candidate
    }

    // MARK: - Pause

    /// Pause a download by task ID.
    func pauseDownload(id: UUID) async throws {
        guard var task = runtimeStore.task(for: id),
              let gid = task.aria2Gid else { return }
        _ = try await rpcClient.pause(gid: gid)
        task.status = .paused
        runtimeStore.register(task)

        if let item = try? repository.fetchItem(id: id) {
            item.status = .paused
            do {
                try repository.save()
            } catch {
                debugLog("pauseDownload save failed for \(id): \(error)")
            }
        }
    }

    // MARK: - Resume

    /// Resume a paused download by task ID.
    func resumeDownload(id: UUID) async throws {
        guard var task = runtimeStore.task(for: id),
              let gid = task.aria2Gid else { return }
        _ = try await rpcClient.unpause(gid: gid)
        task.status = .downloading
        runtimeStore.register(task)

        if let item = try? repository.fetchItem(id: id) {
            item.status = .downloading
            do {
                try repository.save()
            } catch {
                debugLog("resumeDownload save failed for \(id): \(error)")
            }
        }
    }

    // MARK: - Remove

    /// Remove a download, optionally deleting the file on disk.
    func removeDownload(id: UUID, deleteFile: Bool = false) async throws {
        let task = runtimeStore.task(for: id)

        if let gid = task?.aria2Gid {
            if shouldForceRemove(task?.status) {
                do {
                    _ = try await rpcClient.forceRemove(gid: gid)
                } catch let error as Aria2Error where error.isGidNotFound {
                    debugLog("removeDownload: active GID already gone, falling back to history cleanup — \(error)")
                }
            }

            try await removeDownloadResultIfPresent(gid: gid)
        }

        runtimeStore.remove(id: id)
        try repository.delete(id: id, deleteFile: deleteFile)
    }

    /// Purge all completed and failed history records from aria2 and local persistence.
    func purgeHistory() async throws {
        try await rpcClient.purgeDownloadResult()

        let historyItems = try repository.fetchHistoryItems()
        let historyIDs = historyItems.map(\.id)
        try repository.delete(historyItems, deleteFile: false)
        for id in historyIDs {
            runtimeStore.remove(id: id)
        }
    }

    // MARK: - Retry

    /// Retry a failed download by task ID.
    func retryDownload(id: UUID, effectiveMaxRetries: Int? = nil) async throws {
        guard var task = runtimeStore.task(for: id) else { return }
        let limit = effectiveMaxRetries ?? task.maxRetries
        guard task.status == .failed, task.retryCount < limit else { return }

        task.retryCount += 1
        var options: [String: String] = [
            "dir": task.saveDirectory,
            "out": task.fileName,
            "split": String(task.connectionCount),
            "max-connection-per-server": String(task.connectionCount),
        ]
        if let minSplitSize = task.minSplitSize {
            options["min-split-size"] = "\(minSplitSize)M"
        }
        if let pieceSelector = task.pieceSelectionAlgorithm {
            options["stream-piece-selector"] = pieceSelector
        }
        if let proxy = task.activeProxyURL, !proxy.isEmpty {
            options["all-proxy"] = proxy
        }

        let gid = try await rpcClient.addUri(
            urls: [task.url],
            options: options
        )
        task.aria2Gid = gid
        task.status = .downloading
        runtimeStore.register(task)
        runtimeStore.updateGID(for: id, newGID: gid)

        if let item = try? repository.fetchItem(id: id) {
            item.retryCount = task.retryCount
            item.aria2Gid = gid
            item.status = .downloading
            do {
                try repository.save()
            } catch {
                debugLog("retryDownload save failed for \(id): \(error)")
            }
        }
    }

    // MARK: - Bulk Operations

    /// Pause all active downloads.
    @discardableResult
    func pauseAll() async -> DownloadCommandBatchResult {
        let activeTasks = runtimeStore.tasks.values.filter {
            $0.status == .downloading
        }
        var failedTaskIDs: [UUID] = []
        for task in activeTasks {
            do {
                try await pauseDownload(id: task.id)
            } catch {
                failedTaskIDs.append(task.id)
                debugLog("pauseAll failed for \(task.id): \(error)")
            }
        }
        return DownloadCommandBatchResult(failedTaskIDs: failedTaskIDs)
    }

    /// Resume all paused downloads.
    @discardableResult
    func resumeAll() async -> DownloadCommandBatchResult {
        let pausedTasks = runtimeStore.tasks.values.filter {
            $0.status == .paused
        }
        var failedTaskIDs: [UUID] = []
        for task in pausedTasks {
            do {
                try await resumeDownload(id: task.id)
            } catch {
                failedTaskIDs.append(task.id)
                debugLog("resumeAll failed for \(task.id): \(error)")
            }
        }
        return DownloadCommandBatchResult(failedTaskIDs: failedTaskIDs)
    }

    /// Pause active transfers before application termination.
    func prepareForTermination() async {
        await pauseAll()
    }

    // MARK: - Helpers

    private func rollbackAddedDownload(gid: String, fileName: String) async {
        do {
            _ = try await rpcClient.forceRemove(gid: gid)
        } catch {
            debugLog("addDownload rollback remove failed for \(fileName) [\(gid)]: \(error)")
            return
        }

        do {
            try await rpcClient.removeDownloadResult(gid: gid)
        } catch {
            debugLog("addDownload rollback cleanup failed for \(fileName) [\(gid)]: \(error)")
        }
    }

    private func shouldForceRemove(_ status: DownloadStatus?) -> Bool {
        guard let status else { return true }
        switch status {
        case .completed, .failed:
            return false
        case .pending, .downloading, .paused, .queued:
            return true
        }
    }

    private func removeDownloadResultIfPresent(gid: String) async throws {
        do {
            try await rpcClient.removeDownloadResult(gid: gid)
        } catch let error as Aria2Error where error.isGidNotFound {
            debugLog("removeDownloadResult: GID already gone — \(error)")
        }
    }

    private func debugLog(_ message: String) {
        #if DEBUG
        print("[Veloria] \(message)")
        #endif
    }
}
