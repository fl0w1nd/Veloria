import Foundation

/// JSON-RPC client for communicating with the aria2 daemon.
final class Aria2RPCClient: Aria2RPCClientProtocol, Sendable {
    private let rpcURL: URL
    private let secret: String
    private let transport: Aria2RPCTransportProtocol

    init(
        rpcURL: URL = URL(string: "http://localhost:6800/jsonrpc")!,
        secret: String = "",
        transport: Aria2RPCTransportProtocol = URLSessionTransport()
    ) {
        self.rpcURL = rpcURL
        self.secret = secret
        self.transport = transport
    }

    // MARK: - Generic RPC Call

    func call<T: Decodable & Sendable>(
        method: String,
        params: [Aria2Param]
    ) async throws -> T {
        var fullParams: [Aria2Param] = [.string("token:\(secret)")]
        fullParams.append(contentsOf: params)

        let request = Aria2RPCRequest(method: method, params: fullParams)
        let encoder = JSONEncoder()

        guard let body = try? encoder.encode(request) else {
            throw Aria2Error.encodingFailed
        }

        let data = try await transport.send(body, to: rpcURL)
        let decoder = JSONDecoder()
        let response = try decoder.decode(Aria2RPCResponse<T>.self, from: data)

        if let error = response.error {
            throw Aria2Error.rpcRequestFailed(code: error.code, message: error.message)
        }

        guard let result = response.result else {
            throw Aria2Error.invalidResponse("null result")
        }

        return result
    }

    // MARK: - Download Management

    func addUri(urls: [String], options: [String: String] = [:]) async throws -> String {
        try await call(
            method: "aria2.addUri",
            params: [.stringArray(urls), .dictionary(options)]
        )
    }

    func remove(gid: String) async throws -> String {
        try await call(method: "aria2.remove", params: [.string(gid)])
    }

    func forceRemove(gid: String) async throws -> String {
        try await call(method: "aria2.forceRemove", params: [.string(gid)])
    }

    func removeDownloadResult(gid: String) async throws {
        let _: String = try await call(
            method: "aria2.removeDownloadResult",
            params: [.string(gid)]
        )
    }

    func purgeDownloadResult() async throws {
        let _: String = try await call(
            method: "aria2.purgeDownloadResult",
            params: []
        )
    }

    func pause(gid: String) async throws -> String {
        try await call(method: "aria2.pause", params: [.string(gid)])
    }

    func unpause(gid: String) async throws -> String {
        try await call(method: "aria2.unpause", params: [.string(gid)])
    }

    // MARK: - Status Queries

    func tellStatus(gid: String) async throws -> Aria2TaskStatus {
        try await call(method: "aria2.tellStatus", params: [.string(gid)])
    }

    func tellActive() async throws -> [Aria2TaskStatus] {
        try await call(method: "aria2.tellActive", params: [])
    }

    func tellWaiting(offset: Int = 0, count: Int = 100) async throws -> [Aria2TaskStatus] {
        try await call(
            method: "aria2.tellWaiting",
            params: [.int(offset), .int(count)]
        )
    }

    func tellStopped(offset: Int = 0, count: Int = 100) async throws -> [Aria2TaskStatus] {
        try await call(
            method: "aria2.tellStopped",
            params: [.int(offset), .int(count)]
        )
    }

    func getFiles(gid: String) async throws -> [Aria2File] {
        try await call(method: "aria2.getFiles", params: [.string(gid)])
    }

    func getUris(gid: String) async throws -> [Aria2URI] {
        try await call(method: "aria2.getUris", params: [.string(gid)])
    }

    func getServers(gid: String) async throws -> [Aria2ServerList] {
        try await call(method: "aria2.getServers", params: [.string(gid)])
    }

    // MARK: - Global

    func getGlobalStat() async throws -> Aria2GlobalStat {
        try await call(method: "aria2.getGlobalStat", params: [])
    }

    func changeGlobalOption(_ options: [String: String]) async throws {
        let _: String = try await call(
            method: "aria2.changeGlobalOption",
            params: [.dictionary(options)]
        )
    }

    func getGlobalOption() async throws -> [String: String] {
        try await call(method: "aria2.getGlobalOption", params: [])
    }

    func getVersion() async throws -> Aria2VersionInfo {
        try await call(method: "aria2.getVersion", params: [])
    }
}
