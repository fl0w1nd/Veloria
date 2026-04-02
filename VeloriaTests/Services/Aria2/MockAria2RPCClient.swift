import Foundation
@testable import Veloria

/// Mock RPC client that records calls and returns preset responses.
final class MockAria2RPCClient: Aria2RPCClientProtocol, @unchecked Sendable {
    var addUriResult: String = "mock-gid-001"
    var removeResult: String = "mock-gid-001"
    var pauseResult: String = "mock-gid-001"
    var unpauseResult: String = "mock-gid-001"
    var tellStatusResult: Aria2TaskStatus?
    var tellActiveResult: [Aria2TaskStatus] = []
    var tellWaitingResult: [Aria2TaskStatus] = []
    var tellStoppedResult: [Aria2TaskStatus] = []
    var globalStatResult = Aria2GlobalStat(
        downloadSpeed: "0", uploadSpeed: "0",
        numActive: "0", numWaiting: "0",
        numStopped: "0", numStoppedTotal: "0"
    )
    var versionResult = Aria2VersionInfo(version: "1.37.0", enabledFeatures: [])
    var getFilesResult: [Aria2File] = []
    var getUrisResult: [Aria2URI] = []
    var getServersResult: [Aria2ServerList] = []
    var globalOptionResult: [String: String] = [:]
    var changedOptions: [String: String] = [:]
    var tellStatusHandler: (@Sendable (String) async throws -> Aria2TaskStatus)?
    var addUriError: Error?
    var forceRemoveError: Error?
    var removeDownloadResultError: Error?
    var purgeDownloadResultError: Error?
    var pauseHandler: (@Sendable (String) async throws -> String)?
    var unpauseHandler: (@Sendable (String) async throws -> String)?
    var getFilesHandler: (@Sendable (String) async throws -> [Aria2File])?
    var getUrisHandler: (@Sendable (String) async throws -> [Aria2URI])?
    var getServersHandler: (@Sendable (String) async throws -> [Aria2ServerList])?
    var changeGlobalOptionError: Error?

    private(set) var callLog: [String] = []
    var shouldThrow: Error?
    var tellStatusError: Error?

    func call<T: Decodable & Sendable>(method: String, params: [Aria2Param]) async throws -> T {
        callLog.append(method)
        if let error = shouldThrow { throw error }
        fatalError("Use typed methods instead")
    }

    func addUri(urls: [String], options: [String: String]) async throws -> String {
        callLog.append("addUri")
        if let error = addUriError { throw error }
        if let error = shouldThrow { throw error }
        return addUriResult
    }

    func remove(gid: String) async throws -> String {
        callLog.append("remove")
        if let error = shouldThrow { throw error }
        return removeResult
    }

    func forceRemove(gid: String) async throws -> String {
        callLog.append("forceRemove")
        if let error = forceRemoveError { throw error }
        if let error = shouldThrow { throw error }
        return removeResult
    }

    func removeDownloadResult(gid: String) async throws {
        callLog.append("removeDownloadResult")
        if let error = removeDownloadResultError { throw error }
        if let error = shouldThrow { throw error }
    }

    func purgeDownloadResult() async throws {
        callLog.append("purgeDownloadResult")
        if let error = purgeDownloadResultError { throw error }
        if let error = shouldThrow { throw error }
    }

    func pause(gid: String) async throws -> String {
        callLog.append("pause")
        if let pauseHandler {
            return try await pauseHandler(gid)
        }
        if let error = shouldThrow { throw error }
        return pauseResult
    }

    func unpause(gid: String) async throws -> String {
        callLog.append("unpause")
        if let unpauseHandler {
            return try await unpauseHandler(gid)
        }
        if let error = shouldThrow { throw error }
        return unpauseResult
    }

    func tellStatus(gid: String) async throws -> Aria2TaskStatus {
        callLog.append("tellStatus")
        if let tellStatusHandler {
            return try await tellStatusHandler(gid)
        }
        if let error = tellStatusError { throw error }
        if let error = shouldThrow { throw error }
        guard let result = tellStatusResult else {
            throw Aria2Error.invalidResponse("no mock data")
        }
        return result
    }

    func tellActive() async throws -> [Aria2TaskStatus] {
        callLog.append("tellActive")
        return tellActiveResult
    }

    func tellWaiting(offset: Int, count: Int) async throws -> [Aria2TaskStatus] {
        callLog.append("tellWaiting")
        return tellWaitingResult
    }

    func tellStopped(offset: Int, count: Int) async throws -> [Aria2TaskStatus] {
        callLog.append("tellStopped")
        return tellStoppedResult
    }

    func getFiles(gid: String) async throws -> [Aria2File] {
        callLog.append("getFiles")
        if let getFilesHandler {
            return try await getFilesHandler(gid)
        }
        if let error = shouldThrow { throw error }
        return getFilesResult
    }

    func getUris(gid: String) async throws -> [Aria2URI] {
        callLog.append("getUris")
        if let getUrisHandler {
            return try await getUrisHandler(gid)
        }
        if let error = shouldThrow { throw error }
        return getUrisResult
    }

    func getServers(gid: String) async throws -> [Aria2ServerList] {
        callLog.append("getServers")
        if let getServersHandler {
            return try await getServersHandler(gid)
        }
        if let error = shouldThrow { throw error }
        return getServersResult
    }

    func getGlobalStat() async throws -> Aria2GlobalStat {
        callLog.append("getGlobalStat")
        return globalStatResult
    }

    func changeGlobalOption(_ options: [String: String]) async throws {
        callLog.append("changeGlobalOption")
        if let error = changeGlobalOptionError { throw error }
        changedOptions.merge(options) { _, new in new }
    }

    func getGlobalOption() async throws -> [String: String] {
        callLog.append("getGlobalOption")
        return globalOptionResult
    }

    func getVersion() async throws -> Aria2VersionInfo {
        callLog.append("getVersion")
        if let error = shouldThrow { throw error }
        return versionResult
    }
}
