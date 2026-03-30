import Foundation

/// Manages the lifecycle of the embedded aria2c daemon process.
actor Aria2ProcessManager {
    private var process: Process?
    private let rpcPort: Int
    private let rpcSecret: String

    private(set) var isRunning = false

    init(rpcPort: Int = 6800, rpcSecret: String = "") {
        self.rpcPort = rpcPort
        self.rpcSecret = rpcSecret.isEmpty ? Self.generateSecret() : rpcSecret
    }

    var secret: String { rpcSecret }

    // MARK: - Lifecycle

    /// Start the aria2c daemon with RPC enabled.
    func start() throws {
        guard !isRunning else { return }

        let binaryURL = try Self.findBinary()
        let configArgs = buildArguments()

        let proc = Process()
        proc.executableURL = binaryURL
        proc.arguments = configArgs
        proc.environment = Self.buildEnvironment(binaryDir: binaryURL.deletingLastPathComponent().path)
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice

        proc.terminationHandler = { [weak self] _ in
            Task { [weak self] in
                await self?.handleTermination()
            }
        }

        try proc.run()
        process = proc
        isRunning = true
    }

    /// Gracefully stop the aria2c daemon.
    func stop() {
        guard let proc = process, proc.isRunning else {
            cleanup()
            return
        }
        proc.terminate()
        proc.waitUntilExit()
        cleanup()
    }

    /// Force kill the daemon.
    func forceStop() {
        guard let proc = process, proc.isRunning else {
            cleanup()
            return
        }
        proc.interrupt()
        cleanup()
    }

    // MARK: - Internal

    private func handleTermination() {
        isRunning = false
        process = nil
    }

    private func cleanup() {
        isRunning = false
        process = nil
    }

    private func buildArguments() -> [String] {
        var args = [
            "--enable-rpc=true",
            "--rpc-listen-port=\(rpcPort)",
            "--rpc-listen-all=false",
            "--rpc-allow-origin-all=false",
            "--daemon=false",
            "--check-certificate=true",
            "--auto-file-renaming=true",
            "--max-concurrent-downloads=5",
            "--max-connection-per-server=16",
            "--min-split-size=1M",
            "--split=16",
            "--continue=true",
            "--allow-overwrite=false",
            "--auto-save-interval=10",
            "--console-log-level=warn",
        ]

        if !rpcSecret.isEmpty {
            args.append("--rpc-secret=\(rpcSecret)")
        }

        return args
    }

    // MARK: - Static Helpers

    /// Locate the bundled aria2c binary.
    static func findBinary() throws -> URL {
        // 1. App bundle: Contents/Resources/Binaries/aria2c
        if let bundlePath = Bundle.main.resourceURL?
            .appendingPathComponent("Binaries")
            .appendingPathComponent("aria2c"),
           FileManager.default.isExecutableFile(atPath: bundlePath.path) {
            return bundlePath
        }

        // 2. Fallback for development: project source directory
        let devPath = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Veloria")
            .appendingPathComponent("Resources")
            .appendingPathComponent("Binaries")
            .appendingPathComponent("aria2c")

        if FileManager.default.isExecutableFile(atPath: devPath.path) {
            return devPath
        }

        // 3. Homebrew / system aria2c (development only)
        for systemPath in ["/opt/homebrew/bin/aria2c", "/usr/local/bin/aria2c"] {
            if FileManager.default.isExecutableFile(atPath: systemPath) {
                return URL(fileURLWithPath: systemPath)
            }
        }

        throw Aria2Error.binaryNotFound
    }

    /// Set DYLD_LIBRARY_PATH so aria2c finds its bundled dylibs.
    private static func buildEnvironment(binaryDir: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["DYLD_LIBRARY_PATH"] = binaryDir
        return env
    }

    private static func generateSecret() -> String {
        let bytes = (0..<16).map { _ in UInt8.random(in: 0...255) }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
