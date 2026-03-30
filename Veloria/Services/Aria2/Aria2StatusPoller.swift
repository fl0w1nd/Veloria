import Foundation

/// Periodically polls aria2 for status updates and emits snapshots.
actor Aria2StatusPoller {
    private let client: Aria2RPCClientProtocol
    private let interval: TimeInterval
    private var pollingTask: Task<Void, Never>?
    private var onUpdate: (@Sendable (Aria2PollSnapshot) -> Void)?
    private var onDisconnect: (@Sendable () -> Void)?

    private var consecutiveErrors = 0
    /// Fire onDisconnect after this many consecutive poll failures.
    private let disconnectThreshold = 3
    /// Back-off interval used while in error state.
    private let backoffInterval: TimeInterval = 5.0

    init(
        client: Aria2RPCClientProtocol,
        interval: TimeInterval = 0.5
    ) {
        self.client = client
        self.interval = interval
    }

    /// Start polling.
    /// - Parameters:
    ///   - handler: Called on each successful poll with a status snapshot.
    ///   - onDisconnect: Fired once when consecutive poll failures reach the threshold.
    func start(
        handler: @escaping @Sendable (Aria2PollSnapshot) -> Void,
        onDisconnect: @escaping @Sendable () -> Void = {}
    ) {
        stop()
        onUpdate = handler
        self.onDisconnect = onDisconnect
        consecutiveErrors = 0

        pollingTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.poll()
                let sleepInterval = await self.currentInterval
                try? await Task.sleep(for: .seconds(sleepInterval))
            }
        }
    }

    /// Stop polling.
    func stop() {
        pollingTask?.cancel()
        pollingTask = nil
        onUpdate = nil
        onDisconnect = nil
    }

    var isPolling: Bool {
        pollingTask != nil && !(pollingTask?.isCancelled ?? true)
    }

    private var currentInterval: TimeInterval {
        consecutiveErrors >= disconnectThreshold ? backoffInterval : interval
    }

    // MARK: - Internal

    private func poll() async {
        do {
            async let active = client.tellActive()
            async let waiting = client.tellWaiting(offset: 0, count: 100)
            async let stopped = client.tellStopped(offset: 0, count: 100)
            async let globalStat = client.getGlobalStat()

            let snapshot = Aria2PollSnapshot(
                timestamp: Date(),
                activeTasks: try await active,
                waitingTasks: try await waiting,
                stoppedTasks: try await stopped,
                globalStat: try await globalStat
            )

            consecutiveErrors = 0
            onUpdate?(snapshot)
        } catch {
            consecutiveErrors += 1
            if consecutiveErrors == disconnectThreshold {
                onDisconnect?()
            }
        }
    }
}

/// Snapshot of aria2 state at a point in time.
struct Aria2PollSnapshot: Sendable {
    let timestamp: Date
    let activeTasks: [Aria2TaskStatus]
    let waitingTasks: [Aria2TaskStatus]
    let stoppedTasks: [Aria2TaskStatus]
    let globalStat: Aria2GlobalStat

    var allTasks: [Aria2TaskStatus] {
        activeTasks + waitingTasks + stoppedTasks
    }
}
