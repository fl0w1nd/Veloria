import Foundation
import SwiftData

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
        proxyAlias: String? = nil
    ) async throws -> TaskRuntimeState {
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
            activeProxyURL: proxyURL
        )
        item.aria2Gid = gid
        item.status = .downloading

        if let category = try? repository.matchCategory(for: fileName) {
            item.category = category
        }

        try repository.insert(item)

        var runtimeTask = TaskRuntimeState(from: item)
        runtimeTask.aria2Gid = gid
        runtimeTask.status = .downloading
        runtimeStore.register(runtimeTask)

        return runtimeTask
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
            try? repository.save()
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
            try? repository.save()
        }
    }

    // MARK: - Remove

    /// Remove a download, optionally deleting the file on disk.
    func removeDownload(id: UUID, deleteFile: Bool = false) async throws {
        let task = runtimeStore.task(for: id)

        if let gid = task?.aria2Gid {
            do {
                _ = try await rpcClient.forceRemove(gid: gid)
                try? await rpcClient.removeDownloadResult(gid: gid)
            } catch let error as Aria2Error where error.isGidNotFound {
                debugLog("removeDownload: GID already gone — \(error)")
            }
        }

        runtimeStore.remove(id: id)
        try repository.delete(id: id, deleteFile: deleteFile)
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
            try? repository.save()
        }
    }

    // MARK: - Bulk Operations

    /// Pause all active downloads.
    func pauseAll() async {
        let activeTasks = runtimeStore.tasks.values.filter {
            $0.status == .downloading
        }
        for task in activeTasks {
            try? await pauseDownload(id: task.id)
        }
    }

    /// Resume all paused downloads.
    func resumeAll() async {
        let pausedTasks = runtimeStore.tasks.values.filter {
            $0.status == .paused
        }
        for task in pausedTasks {
            try? await resumeDownload(id: task.id)
        }
    }

    /// Pause active transfers before application termination.
    func prepareForTermination() async {
        await pauseAll()
    }

    // MARK: - Helpers

    private func debugLog(_ message: String) {
        #if DEBUG
        print("[Veloria] \(message)")
        #endif
    }
}
