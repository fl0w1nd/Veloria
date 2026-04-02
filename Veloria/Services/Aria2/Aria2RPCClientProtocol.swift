import Foundation

/// Protocol for aria2 JSON-RPC communication, enabling mock injection for tests.
protocol Aria2RPCClientProtocol: Sendable {
    /// Send a raw RPC request and decode the result.
    func call<T: Decodable & Sendable>(
        method: String,
        params: [Aria2Param]
    ) async throws -> T

    /// Add a download by URL.
    func addUri(
        urls: [String],
        options: [String: String]
    ) async throws -> String

    /// Remove a download by GID.
    func remove(gid: String) async throws -> String

    /// Force remove a download by GID.
    func forceRemove(gid: String) async throws -> String

    /// Clean up internal metadata for a completed/removed download.
    func removeDownloadResult(gid: String) async throws

    /// Purge all completed/failed/removed download records.
    func purgeDownloadResult() async throws

    /// Pause a download.
    func pause(gid: String) async throws -> String

    /// Resume a paused download.
    func unpause(gid: String) async throws -> String

    /// Get status of a single download.
    func tellStatus(gid: String) async throws -> Aria2TaskStatus

    /// Get all active downloads.
    func tellActive() async throws -> [Aria2TaskStatus]

    /// Get waiting downloads.
    func tellWaiting(offset: Int, count: Int) async throws -> [Aria2TaskStatus]

    /// Get stopped downloads.
    func tellStopped(offset: Int, count: Int) async throws -> [Aria2TaskStatus]

    /// Get file list for a download.
    func getFiles(gid: String) async throws -> [Aria2File]

    /// Get URI list for a download (flat array of {uri, status}).
    func getUris(gid: String) async throws -> [Aria2URI]

    /// Get server connection info per file for a download.
    func getServers(gid: String) async throws -> [Aria2ServerList]

    /// Get global statistics.
    func getGlobalStat() async throws -> Aria2GlobalStat

    /// Change global options at runtime.
    func changeGlobalOption(_ options: [String: String]) async throws

    /// Get current global options.
    func getGlobalOption() async throws -> [String: String]

    /// Get aria2 version info.
    func getVersion() async throws -> Aria2VersionInfo
}
