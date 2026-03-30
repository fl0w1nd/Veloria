import Foundation

/// Holds per-task detail data fetched on demand (files, URIs, servers).
struct TaskDetailData: Sendable {
    var files: [Aria2File] = []
    var uris: [Aria2URI] = []
    var servers: [Aria2ServerList] = []
    var status: Aria2TaskStatus?
}

/// Manages time-series data for the download flow visualization panel.
/// Ingests poll snapshots from DownloadService and maintains rolling
/// speed buffers for global and per-task views.
@MainActor
@Observable
final class DownloadFlowViewModel {
    // MARK: - Configuration

    private let bufferCapacity = 240
    /// Servers change slowly; poll every 4th detail cycle (~2s at 500ms)
    private let serverPollDivisor = 4

    // MARK: - Global Time Series

    private(set) var globalDownloadSpeed = TimeSeriesBuffer(capacity: 240)
    private(set) var globalUploadSpeed = TimeSeriesBuffer(capacity: 240)

    // MARK: - Per-Task Time Series (keyed by aria2 GID)

    private(set) var taskSpeedBuffers: [String: TimeSeriesBuffer] = [:]

    // MARK: - Active Task Snapshots (latest poll data)

    private(set) var activeTasks: [Aria2TaskStatus] = []
    private(set) var waitingTasks: [Aria2TaskStatus] = []
    private(set) var globalStat: Aria2GlobalStat?

    // MARK: - Selected Task Detail

    private(set) var selectedGID: String?
    private(set) var taskDetail: TaskDetailData?
    private var detailPollingTask: Task<Void, Never>?
    private var detailPollCount = 0

    // MARK: - Panel Lifecycle

    /// Set by ContentView when the flow panel is shown/hidden.
    /// When false, stops detail polling to avoid wasted RPC calls.
    var isPanelVisible: Bool = false {
        didSet {
            if !isPanelVisible {
                stopDetailPolling()
                selectedGID = nil
                taskDetail = nil
            }
        }
    }

    /// The fastest active task, used as "primary task" summary in overview.
    var primaryTask: Aria2TaskStatus? {
        activeTasks.max(by: { $0.speed < $1.speed })
    }

    /// Whether the panel should show the detail view.
    var isShowingDetail: Bool { selectedGID != nil }

    /// Speed buffer for the currently selected task.
    var selectedTaskSpeedBuffer: TimeSeriesBuffer? {
        guard let gid = selectedGID else { return nil }
        return taskSpeedBuffers[gid]
    }

    private let rpcClient: Aria2RPCClientProtocol

    init(rpcClient: Aria2RPCClientProtocol) {
        self.rpcClient = rpcClient
    }

    // MARK: - Snapshot Ingestion

    /// Called each time DownloadService receives a new poll snapshot.
    func ingestSnapshot(_ snapshot: Aria2PollSnapshot) {
        let ts = snapshot.timestamp

        globalDownloadSpeed.append(
            Double(snapshot.globalStat.currentDownloadSpeed), at: ts
        )
        globalUploadSpeed.append(
            Double(snapshot.globalStat.currentUploadSpeed), at: ts
        )

        activeTasks = snapshot.activeTasks
        waitingTasks = snapshot.waitingTasks
        globalStat = snapshot.globalStat

        let activeGIDs = Set(snapshot.activeTasks.map(\.gid))
        for task in snapshot.activeTasks {
            if taskSpeedBuffers[task.gid] == nil {
                taskSpeedBuffers[task.gid] = TimeSeriesBuffer(capacity: bufferCapacity)
            }
            taskSpeedBuffers[task.gid]?.append(Double(task.speed), at: ts)
        }

        let staleGIDs = Set(taskSpeedBuffers.keys).subtracting(activeGIDs)
        for gid in staleGIDs {
            taskSpeedBuffers.removeValue(forKey: gid)
        }

        // Auto-restart detail polling after reconnect if a task was selected
        if let gid = selectedGID, detailPollingTask == nil, isPanelVisible {
            startDetailPolling(gid: gid)
        }
    }

    /// Called when aria2 disconnects; clears live data but preserves
    /// `selectedGID` so the panel auto-recovers detail mode on reconnect.
    func handleDisconnect() {
        activeTasks = []
        waitingTasks = []
        globalStat = nil
        stopDetailPolling()
        taskDetail = nil
    }

    // MARK: - Task Selection / Detail Polling

    /// Select a task for detail view, or nil to return to global.
    /// Always processes the request (no early-return on same GID) so
    /// initial sync and panel re-show work correctly.
    func selectTask(gid: String?) {
        stopDetailPolling()
        selectedGID = gid
        taskDetail = nil
        detailPollCount = 0

        if let gid, isPanelVisible {
            startDetailPolling(gid: gid)
        }
    }

    // MARK: - Detail Polling

    private func startDetailPolling(gid: String) {
        detailPollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.fetchTaskDetail(gid: gid)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func stopDetailPolling() {
        detailPollingTask?.cancel()
        detailPollingTask = nil
    }

    private func fetchTaskDetail(gid: String) async {
        detailPollCount += 1

        let fetchedStatus = try? await rpcClient.tellStatus(gid: gid)

        // If GID is gone, stop polling
        if fetchedStatus == nil {
            stopDetailPolling()
            selectedGID = nil
            taskDetail = nil
            return
        }

        let fetchedFiles = (try? await rpcClient.getFiles(gid: gid)) ?? []
        let fetchedUris = (try? await rpcClient.getUris(gid: gid)) ?? []

        let fetchedServers: [Aria2ServerList]
        if detailPollCount % serverPollDivisor == 1 || taskDetail?.servers.isEmpty != false {
            fetchedServers = (try? await rpcClient.getServers(gid: gid)) ?? []
        } else {
            fetchedServers = taskDetail?.servers ?? []
        }

        guard selectedGID == gid else { return }

        taskDetail = TaskDetailData(
            files: fetchedFiles,
            uris: fetchedUris,
            servers: fetchedServers,
            status: fetchedStatus
        )
    }

    // MARK: - Lifecycle

    func tearDown() {
        stopDetailPolling()
    }
}
