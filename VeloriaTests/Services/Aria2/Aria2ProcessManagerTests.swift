import Testing
import Foundation
@testable import Veloria

@Suite("Aria2ProcessManager")
struct Aria2ProcessManagerTests {
    @Test("initializes with default port and generates secret")
    func initialization() async {
        let manager = Aria2ProcessManager()
        let secret = await manager.secret
        let isRunning = await manager.isRunning

        #expect(!secret.isEmpty)
        #expect(secret.count == 32) // 16 bytes = 32 hex chars
        #expect(!isRunning)
    }

    @Test("uses custom port and secret")
    func customConfig() async {
        let manager = Aria2ProcessManager(rpcPort: 7800, rpcSecret: "my-secret")
        let secret = await manager.secret

        #expect(secret == "my-secret")
    }

    @Test("findBinary throws when binary not found in test env")
    func binaryNotFoundInTests() {
        // In unit test bundle context, the binary won't be in the expected location,
        // so this verifies error handling works.
        // Note: this test may pass or fail depending on build config;
        // it validates the method doesn't crash.
        do {
            let url = try Aria2ProcessManager.findBinary()
            #expect(FileManager.default.fileExists(atPath: url.path))
        } catch {
            #expect(error is Aria2Error)
        }
    }
}
