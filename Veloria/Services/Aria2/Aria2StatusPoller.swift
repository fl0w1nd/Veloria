import Foundation

/// Periodically polls aria2 for status updates and emits snapshots.
actor Aria2StatusPoller {
    private let client: Aria2RPCClientProtocol
    private let interval: TimeInterval
    private var pollingTask: Task<Void, Never>?
    private var onUpdate: (@Sendable (Aria2PollSnapshot) -> Void)?

    init(
        client: Aria2RPCClientProtocol,
        interval: TimeInterval = 1.0
    ) {
        self.client = client
        self.interval = interval
    }

    /// Start polling. Calls `handler` on each successful poll.
    func start(handler: @escaping @Sendable (Aria2PollSnapshot) -> Void) {
        stop()
        onUpdate = handler

        pollingTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.poll()
                try? await Task.sleep(for: .seconds(self.interval))
            }
        }
    }

    /// Stop polling.
    func stop() {
        pollingTask?.cancel()
        pollingTask = nil
        onUpdate = nil
    }

    var isPolling: Bool {
        pollingTask != nil && !(pollingTask?.isCancelled ?? true)
    }

    // MARK: - Internal

    private func poll() async {
        do {
            async let active = client.tellActive()
            async let waiting = client.tellWaiting(offset: 0, count: 100)
            async let stopped = client.tellStopped(offset: 0, count: 100)
            async let globalStat = client.getGlobalStat()

            let snapshot = Aria2PollSnapshot(
                activeTasks: try await active,
                waitingTasks: try await waiting,
                stoppedTasks: try await stopped,
                globalStat: try await globalStat
            )

            onUpdate?(snapshot)
        } catch {
            // Polling errors are expected when aria2 is shutting down;
            // silently skip this cycle.
        }
    }
}

/// Snapshot of aria2 state at a point in time.
struct Aria2PollSnapshot: Sendable {
    let activeTasks: [Aria2TaskStatus]
    let waitingTasks: [Aria2TaskStatus]
    let stoppedTasks: [Aria2TaskStatus]
    let globalStat: Aria2GlobalStat

    var allTasks: [Aria2TaskStatus] {
        activeTasks + waitingTasks + stoppedTasks
    }
}
