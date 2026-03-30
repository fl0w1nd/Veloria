import Testing
import Foundation
@testable import Veloria

@Suite("Aria2RPCClient")
struct Aria2RPCClientTests {
    let transport = MockAria2RPCTransport()

    private func makeClient() -> Aria2RPCClient {
        Aria2RPCClient(
            rpcURL: URL(string: "http://localhost:6800/jsonrpc")!,
            secret: "test-token",
            transport: transport
        )
    }

    // MARK: - addUri

    @Test("addUri sends correct method and returns GID")
    func addUri() async throws {
        transport.setResponse("""
        {"jsonrpc":"2.0","id":"1","result":"2089b05ecca3d829"}
        """)

        let client = makeClient()
        let gid = try await client.addUri(
            urls: ["https://example.com/file.zip"],
            options: ["dir": "/tmp"]
        )

        #expect(gid == "2089b05ecca3d829")

        let req = transport.lastRequestJSON()
        #expect(req?["method"] as? String == "aria2.addUri")
    }

    // MARK: - remove

    @Test("remove sends correct GID")
    func remove() async throws {
        transport.setResponse("""
        {"jsonrpc":"2.0","id":"1","result":"2089b05ecca3d829"}
        """)

        let client = makeClient()
        let gid = try await client.remove(gid: "2089b05ecca3d829")
        #expect(gid == "2089b05ecca3d829")
    }

    // MARK: - pause / unpause

    @Test("pause and unpause round-trip")
    func pauseUnpause() async throws {
        transport.setResponse("""
        {"jsonrpc":"2.0","id":"1","result":"abc123"}
        """)

        let client = makeClient()
        let gid1 = try await client.pause(gid: "abc123")
        #expect(gid1 == "abc123")

        let gid2 = try await client.unpause(gid: "abc123")
        #expect(gid2 == "abc123")
    }

    // MARK: - tellStatus

    @Test("tellStatus parses task status correctly")
    func tellStatus() async throws {
        transport.setResponse("""
        {
            "jsonrpc":"2.0","id":"1",
            "result":{
                "gid":"abc123",
                "status":"active",
                "totalLength":"1048576",
                "completedLength":"524288",
                "downloadSpeed":"102400",
                "connections":"8",
                "dir":"/tmp",
                "files":[]
            }
        }
        """)

        let client = makeClient()
        let status = try await client.tellStatus(gid: "abc123")

        #expect(status.gid == "abc123")
        #expect(status.downloadStatus == .downloading)
        #expect(status.totalBytes == 1_048_576)
        #expect(status.completedBytes == 524_288)
        #expect(status.speed == 102_400)
        #expect(status.connectionCount == 8)
        #expect(status.progress == 0.5)
    }

    // MARK: - tellActive

    @Test("tellActive returns array of tasks")
    func tellActive() async throws {
        transport.setResponse("""
        {
            "jsonrpc":"2.0","id":"1",
            "result":[
                {"gid":"a1","status":"active","totalLength":"100","completedLength":"50","downloadSpeed":"10","files":[]},
                {"gid":"a2","status":"active","totalLength":"200","completedLength":"100","downloadSpeed":"20","files":[]}
            ]
        }
        """)

        let client = makeClient()
        let tasks = try await client.tellActive()
        #expect(tasks.count == 2)
        #expect(tasks[0].gid == "a1")
        #expect(tasks[1].gid == "a2")
    }

    // MARK: - getGlobalStat

    @Test("getGlobalStat parses stats")
    func getGlobalStat() async throws {
        transport.setResponse("""
        {
            "jsonrpc":"2.0","id":"1",
            "result":{
                "downloadSpeed":"1024000",
                "uploadSpeed":"0",
                "numActive":"3",
                "numWaiting":"5",
                "numStopped":"10",
                "numStoppedTotal":"50"
            }
        }
        """)

        let client = makeClient()
        let stat = try await client.getGlobalStat()

        #expect(stat.activeCount == 3)
        #expect(stat.waitingCount == 5)
        #expect(stat.currentDownloadSpeed == 1_024_000)
    }

    // MARK: - getVersion

    @Test("getVersion returns version string")
    func getVersion() async throws {
        transport.setResponse("""
        {
            "jsonrpc":"2.0","id":"1",
            "result":{"version":"1.37.0","enabledFeatures":["BitTorrent","GZip","HTTPS"]}
        }
        """)

        let client = makeClient()
        let ver = try await client.getVersion()

        #expect(ver.version == "1.37.0")
        #expect(ver.enabledFeatures.contains("HTTPS"))
    }

    // MARK: - Error Handling

    @Test("RPC error response throws Aria2Error")
    func rpcError() async throws {
        transport.setResponse("""
        {"jsonrpc":"2.0","id":"1","error":{"code":1,"message":"GID not found"}}
        """)

        let client = makeClient()
        await #expect(throws: Aria2Error.self) {
            let _: String = try await client.call(method: "aria2.remove", params: [.string("token:test-token"), .string("bad-gid")])
        }
    }

    @Test("network error propagates correctly")
    func networkError() async throws {
        transport.shouldThrow = URLError(.notConnectedToInternet)

        let client = makeClient()
        await #expect(throws: URLError.self) {
            _ = try await client.getVersion()
        }
    }

    // MARK: - Secret Token

    @Test("secret token is included in params")
    func secretToken() async throws {
        transport.setResponse("""
        {"jsonrpc":"2.0","id":"1","result":"1.37.0"}
        """)

        let client = makeClient()
        let _: String = try await client.call(
            method: "aria2.getVersion",
            params: []
        )

        let req = transport.lastRequestJSON()
        guard let params = req?["params"] as? [Any],
              let firstParam = params.first as? String else {
            #expect(Bool(false), "params should start with token")
            return
        }
        #expect(firstParam == "token:test-token")
    }
}
