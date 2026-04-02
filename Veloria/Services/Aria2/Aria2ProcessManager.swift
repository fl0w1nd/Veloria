import Foundation

/// Configuration snapshot passed to aria2 at launch time.
struct Aria2Config: Sendable {
    var rpcPort: Int = 6800
    var rpcSecret: String = ""
    var maxConcurrentDownloads: Int = 5
    var maxConnectionPerServer: Int = 16
    var maxDownloadSpeed: Int64 = 0
    var maxUploadSpeed: Int64 = 0
    var proxy: String? = nil
    var userAgent: String = "Veloria/1.0"
    var sessionFilePath: String? = nil
    var minSplitSize: Int = 4
    var pieceSelectionAlgorithm: String = "default"
}

/// Manages the lifecycle of the embedded aria2c daemon process.
actor Aria2ProcessManager {
    private var process: Process?
    private let config: Aria2Config

    private(set) var isRunning = false

    init(config: Aria2Config) {
        var cfg = config
        if cfg.rpcSecret.isEmpty { cfg.rpcSecret = Self.generateSecret() }
        self.config = cfg
    }

    /// Convenience init for backward compatibility.
    init(rpcPort: Int = 6800, rpcSecret: String = "") {
        self.init(config: Aria2Config(rpcPort: rpcPort, rpcSecret: rpcSecret))
    }

    nonisolated var secret: String { config.rpcSecret }
    nonisolated var port: Int { config.rpcPort }

    // MARK: - Lifecycle

    /// Start the aria2c daemon with RPC enabled.
    /// Blocks until the RPC port is confirmed listening or timeout.
    func start() throws {
        guard !isRunning else { return }

        // 1. Kill any stale process and wait until the port is actually free
        Self.ensurePortFree(config.rpcPort)

        // 2. Find binary and build args
        let binaryURL = try Self.findBinary()
        let configArgs = buildArguments()

        // 3. Launch the process
        let proc = Process()
        proc.executableURL = binaryURL
        proc.arguments = configArgs
        proc.environment = Self.buildEnvironment(
            binaryDir: binaryURL.deletingLastPathComponent().path
        )

        let outPipe = Pipe()
        proc.standardOutput = outPipe
        let errPipe = Pipe()
        proc.standardError = errPipe

        #if DEBUG
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if let line = String(data: data, encoding: .utf8), !line.isEmpty {
                print("[aria2c] \(line)", terminator: "")
            }
        }
        #endif

        proc.terminationHandler = { [weak self] terminatedProc in
            let code = terminatedProc.terminationStatus
            #if DEBUG
            print("[aria2c] terminated with status \(code)")
            #endif
            Task { [weak self] in
                await self?.handleTermination()
            }
        }

        try proc.run()
        process = proc
        isRunning = true

        #if DEBUG
        print("[Veloria] aria2c PID=\(proc.processIdentifier), waiting for port \(config.rpcPort)...")
        #endif

        // 4. Wait until aria2 is actually listening on the port
        let ready = Self.waitForPort(config.rpcPort, timeoutSeconds: 8)
        if !ready {
            // Process started but never listened — check if it's still alive
            if !proc.isRunning {
                let code = proc.terminationStatus
                cleanup()
                throw Aria2Error.processStartFailed(
                    "aria2c exited immediately with code \(code)"
                )
            }
            #if DEBUG
            print("[Veloria] WARNING: aria2c port not ready after timeout, proceeding anyway")
            #endif
        }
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
            "--rpc-listen-port=\(config.rpcPort)",
            "--rpc-listen-all=false",
            "--rpc-allow-origin-all=false",
            "--daemon=false",
            "--check-certificate=true",
            "--auto-file-renaming=true",
            "--max-concurrent-downloads=\(config.maxConcurrentDownloads)",
            "--max-connection-per-server=\(config.maxConnectionPerServer)",
            "--min-split-size=\(config.minSplitSize)M",
            "--split=\(config.maxConnectionPerServer)",
            "--stream-piece-selector=\(config.pieceSelectionAlgorithm)",
            "--continue=true",
            "--allow-overwrite=false",
            "--auto-save-interval=10",
            "--console-log-level=warn",
        ]

        if !config.rpcSecret.isEmpty {
            args.append("--rpc-secret=\(config.rpcSecret)")
        }

        if config.maxDownloadSpeed > 0 {
            args.append("--max-overall-download-limit=\(config.maxDownloadSpeed)")
        }
        if config.maxUploadSpeed > 0 {
            args.append("--max-overall-upload-limit=\(config.maxUploadSpeed)")
        }

        if let proxy = config.proxy, !proxy.isEmpty {
            args.append("--all-proxy=\(proxy)")
        }

        args.append("--user-agent=\(config.userAgent)")

        if let sessionPath = config.sessionFilePath {
            args.append("--save-session=\(sessionPath)")
            args.append("--save-session-interval=30")
            if FileManager.default.fileExists(atPath: sessionPath) {
                args.append("--input-file=\(sessionPath)")
            }
        }

        return args
    }

    // MARK: - Static Helpers

    /// Locate the bundled aria2c binary.
    static func findBinary() throws -> URL {
        if let bundlePath = Bundle.main.resourceURL?
            .appendingPathComponent("Binaries")
            .appendingPathComponent("aria2c"),
           FileManager.default.isExecutableFile(atPath: bundlePath.path) {
            return bundlePath
        }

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

        for systemPath in ["/opt/homebrew/bin/aria2c", "/usr/local/bin/aria2c"] {
            if FileManager.default.isExecutableFile(atPath: systemPath) {
                return URL(fileURLWithPath: systemPath)
            }
        }

        throw Aria2Error.binaryNotFound
    }

    private static func buildEnvironment(binaryDir: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["DYLD_LIBRARY_PATH"] = binaryDir
        return env
    }

    private static func generateSecret() -> String {
        let bytes = (0..<16).map { _ in UInt8.random(in: 0...255) }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Port Management

    /// Kill stale processes on the port and block until the port is free.
    private static func ensurePortFree(_ port: Int) {
        let pids = pidsListeningOn(port: port)
        guard !pids.isEmpty else { return }

        #if DEBUG
        print("[Veloria] Killing stale PIDs on port \(port): \(pids)")
        #endif

        // SIGTERM first
        for pid in pids { kill(pid, SIGTERM) }

        // Wait up to 2 seconds for port to be released
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 0.1)
            if pidsListeningOn(port: port).isEmpty { return }
        }

        // SIGKILL as last resort
        let remaining = pidsListeningOn(port: port)
        for pid in remaining { kill(pid, SIGKILL) }

        // Wait another second
        for _ in 0..<10 {
            Thread.sleep(forTimeInterval: 0.1)
            if pidsListeningOn(port: port).isEmpty { return }
        }

        #if DEBUG
        print("[Veloria] WARNING: port \(port) still occupied after cleanup")
        #endif
    }

    /// Check if a TCP port is accepting connections.
    private static func waitForPort(_ port: Int, timeoutSeconds: Int) -> Bool {
        let deadline = Date().addingTimeInterval(TimeInterval(timeoutSeconds))

        while Date() < deadline {
            if canConnect(toPort: port) {
                return true
            }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return false
    }

    /// Attempt a raw TCP connect to localhost:port.
    private static func canConnect(toPort port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    /// Find PIDs listening on a given TCP port.
    private static func pidsListeningOn(port: Int) -> [Int32] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        proc.arguments = ["-ti", "tcp:\(port)"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return [] }
            return output.split(separator: "\n")
                .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
        } catch {
            return []
        }
    }
}
