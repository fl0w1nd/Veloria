import Foundation
import SwiftData

/// Holds per-task detail data fetched on demand (files, URIs, servers).
struct TaskDetailData: Sendable {
    var files: [Aria2File] = []
    var uris: [Aria2URI] = []
    var servers: [Aria2ServerList] = []
    var status: Aria2TaskStatus?
    var bitfield: String?
    var pieceCount: Int = 0
    var pieceLength: Int64 = 0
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
    private(set) var taskUploadSpeedBuffers: [String: TimeSeriesBuffer] = [:]

    // MARK: - Active Task Snapshots (latest poll data)

    private(set) var activeTasks: [Aria2TaskStatus] = []
    private(set) var waitingTasks: [Aria2TaskStatus] = []
    private(set) var globalStat: Aria2GlobalStat?

    // MARK: - Session Statistics

    /// Peak download speed observed during this session.
    private(set) var peakDownloadSpeed: Int64 = 0
    /// Peak upload speed observed during this session.
    private(set) var peakUploadSpeed: Int64 = 0
    /// Total bytes downloaded across all tasks during this session.
    private(set) var totalDownloadedSession: Int64 = 0
    /// Total bytes uploaded across all tasks during this session.
    private(set) var totalUploadedSession: Int64 = 0
    /// Session start time for calculating uptime.
    private(set) var sessionStartTime = Date()

    // MARK: - Selected Task Detail

    /// Panel navigation is driven by the selected item, not by aria2 detail availability.
    /// This prevents transient RPC failures from kicking the UI back to global mode.
    private(set) var selectedItemID: UUID?
    private(set) var selectedTaskTitle: String?
    /// Fallback data from DownloadItem for when aria2 reports 0 (e.g. paused tasks).
    private(set) var selectedItemTotalBytes: Int64?
    private(set) var selectedItemDownloadedBytes: Int64 = 0
    /// Last gid resolved from the selected item.
    /// Stored separately so repeated snapshot refreshes do not resurrect a stale detail session.
    private var selectedResolvedGID: String?
    /// Active gid for the current detail polling session only.
    private(set) var selectedGID: String?
    private(set) var taskDetail: TaskDetailData?
    private var detailPollingTask: Task<Void, Never>?
    private var detailPollCount = 0
    private var detailSessionID: UInt64 = 0

    /// Per-task peak download speed tracked across detail sessions.
    private(set) var selectedTaskPeakSpeed: Int64 = 0

    /// Debounce task for selection changes — absorbs transient empty
    /// states emitted by Table when @Query refreshes its data source.
    private var selectionTask: Task<Void, Never>?

    /// Per-GID cache of last-known non-empty server lists.
    /// Survives detail resets so paused tasks retain connection info.
    private var serverCache: [String: [Aria2ServerList]] = [:]

    /// Last observed completed bytes per task, used to compute session totals.
    private var lastKnownCompleted: [String: Int64] = [:]
    /// Accumulated uploaded bytes per task, used to compute session totals.
    private var lastKnownUploaded: [String: Int64] = [:]

    // MARK: - Panel Lifecycle

    /// Set by ContentView when the flow panel is shown/hidden.
    /// When false, stops detail polling to avoid wasted RPC calls.
    var isPanelVisible: Bool = false {
        didSet {
            if !isPanelVisible {
                stopDetailPolling()
            } else if let gid = selectedGID, detailPollingTask == nil {
                startDetailPolling(gid: gid, sessionID: detailSessionID)
            }
        }
    }

    /// The fastest active task, used as "primary task" summary in overview.
    var primaryTask: Aria2TaskStatus? {
        activeTasks.max(by: { $0.speed < $1.speed })
    }

    /// Speed buffer for the currently selected task.
    var selectedTaskSpeedBuffer: TimeSeriesBuffer? {
        guard let gid = selectedGID else { return nil }
        return taskSpeedBuffers[gid]
    }

    /// Upload speed buffer for the currently selected task.
    var selectedTaskUploadSpeedBuffer: TimeSeriesBuffer? {
        guard let gid = selectedGID else { return nil }
        return taskUploadSpeedBuffers[gid]
    }

    var isShowingTaskDetail: Bool {
        selectedItemID != nil
    }

    /// Formatted session uptime string.
    var sessionUptime: String {
        let elapsed = Int(Date().timeIntervalSince(sessionStartTime))
        if elapsed < 60 { return "\(elapsed)s" }
        if elapsed < 3600 { return "\(elapsed / 60)m \(elapsed % 60)s" }
        return "\(elapsed / 3600)h \((elapsed % 3600) / 60)m"
    }

    private let rpcClient: Aria2RPCClientProtocol

    init(rpcClient: Aria2RPCClientProtocol) {
        self.rpcClient = rpcClient
    }

    // MARK: - Snapshot Ingestion

    /// Called each time DownloadService receives a new poll snapshot.
    func ingestSnapshot(_ snapshot: Aria2PollSnapshot) {
        let ts = snapshot.timestamp

        let dlSpeed = snapshot.globalStat.currentDownloadSpeed
        let ulSpeed = snapshot.globalStat.currentUploadSpeed

        globalDownloadSpeed.append(Double(dlSpeed), at: ts)
        globalUploadSpeed.append(Double(ulSpeed), at: ts)

        // Track peak speeds
        if dlSpeed > peakDownloadSpeed { peakDownloadSpeed = dlSpeed }
        if ulSpeed > peakUploadSpeed { peakUploadSpeed = ulSpeed }

        // Track session transfer totals via per-task delta accumulation.
        // Use all visible tasks so tasks that move from active -> stopped
        // still contribute their final chunk during the transition poll.
        for task in snapshot.allTasks {
            let prev = lastKnownCompleted[task.gid] ?? task.completedBytes
            let completedDelta = task.completedBytes - prev
            if completedDelta > 0 {
                totalDownloadedSession += completedDelta
            }
            lastKnownCompleted[task.gid] = task.completedBytes

            let previousUploaded = lastKnownUploaded[task.gid] ?? task.uploadedBytes
            let uploadedDelta = task.uploadedBytes - previousUploaded
            if uploadedDelta > 0 {
                totalUploadedSession += uploadedDelta
            }
            lastKnownUploaded[task.gid] = task.uploadedBytes
        }

        activeTasks = snapshot.activeTasks
        waitingTasks = snapshot.waitingTasks
        globalStat = snapshot.globalStat

        var trackedSpeedTasks = snapshot.activeTasks
        if let selectedGID,
           let selectedTask = snapshot.allTasks.first(where: { $0.gid == selectedGID }),
           trackedSpeedTasks.contains(where: { $0.gid == selectedGID }) == false
        {
            // Keep the selected task's chart alive even after pause/queue/complete
            // by continuing to append its current speed (usually 0) into the buffer.
            trackedSpeedTasks.append(selectedTask)
        }

        let trackedSpeedGIDs = Set(trackedSpeedTasks.map(\.gid))
        for task in trackedSpeedTasks {
            if taskSpeedBuffers[task.gid] == nil {
                taskSpeedBuffers[task.gid] = TimeSeriesBuffer(capacity: bufferCapacity)
            }
            taskSpeedBuffers[task.gid]?.append(Double(task.speed), at: ts)

            if taskUploadSpeedBuffers[task.gid] == nil {
                taskUploadSpeedBuffers[task.gid] = TimeSeriesBuffer(capacity: bufferCapacity)
            }
            taskUploadSpeedBuffers[task.gid]?.append(Double(task.uploadSpeedValue), at: ts)
        }

        let staleGIDs = Set(taskSpeedBuffers.keys).subtracting(trackedSpeedGIDs)
        for gid in staleGIDs {
            taskSpeedBuffers.removeValue(forKey: gid)
            taskUploadSpeedBuffers.removeValue(forKey: gid)
        }

        let visibleTaskGIDs = Set(snapshot.allTasks.map(\.gid))
        let staleTransferGIDs = Set(lastKnownCompleted.keys).subtracting(visibleTaskGIDs)
        for gid in staleTransferGIDs {
            lastKnownCompleted.removeValue(forKey: gid)
            lastKnownUploaded.removeValue(forKey: gid)
        }

        // Auto-restart detail polling after reconnect if a task was selected
        if let gid = selectedGID, detailPollingTask == nil, isPanelVisible {
            startDetailPolling(gid: gid, sessionID: detailSessionID)
        }
    }

    /// Called when aria2 disconnects; clears live detail data but preserves
    /// the user's current task selection.
    func handleDisconnect() {
        activeTasks = []
        waitingTasks = []
        globalStat = nil
        stopDetailPolling()
        selectedResolvedGID = nil
        selectedGID = nil
        taskDetail = nil
    }

    // MARK: - Selection (debounced, called by Views)

    /// Called by ContentView when Table selection changes.
    /// Debounces internally to absorb transient empty states caused by
    /// @Query refreshing the Table's data source every ~500ms.
    func handleSelectionChange(_ ids: Set<UUID>, modelContext: ModelContext) {
        selectionTask?.cancel()

        let newID = ids.count == 1 ? ids.first : nil
        // Promote non-empty selections immediately so real user clicks win over
        // the transient empty selection events emitted during Table refreshes.
        if let newID {
            commitSelection(itemID: newID, modelContext: modelContext)
            return
        }

        selectionTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }

            commitSelection(itemID: nil, modelContext: modelContext)
        }
    }

    func refreshSelection(modelContext: ModelContext) {
        guard let selectedItemID else { return }
        resolveSelection(for: selectedItemID, modelContext: modelContext, preserveItemSelection: true)
    }

    func effectiveSelectedTotalBytes(
        liveTotal: Int64,
        status: DownloadStatus?
    ) -> Int64 {
        if liveTotal > 0 {
            return liveTotal
        }
        if status == .paused, let selectedItemTotalBytes, selectedItemTotalBytes > 0 {
            return selectedItemTotalBytes
        }
        return 0
    }

    func effectiveSelectedCompletedBytes(
        liveCompleted: Int64,
        status: DownloadStatus?
    ) -> Int64 {
        if liveCompleted > 0 {
            return liveCompleted
        }
        if status == .paused, selectedItemDownloadedBytes > 0 {
            return selectedItemDownloadedBytes
        }
        return 0
    }

    func effectiveFileTotalBytes(
        liveTotal: Int64,
        fileCount: Int,
        status: DownloadStatus?
    ) -> Int64 {
        if liveTotal > 0 {
            return liveTotal
        }
        if fileCount == 1, status == .paused, let selectedItemTotalBytes, selectedItemTotalBytes > 0 {
            return selectedItemTotalBytes
        }
        return 0
    }

    func effectiveFileCompletedBytes(
        liveCompleted: Int64,
        fileCount: Int,
        status: DownloadStatus?
    ) -> Int64 {
        if liveCompleted > 0 {
            return liveCompleted
        }
        if fileCount == 1, status == .paused, selectedItemDownloadedBytes > 0 {
            return selectedItemDownloadedBytes
        }
        return 0
    }

    func showTask(for itemID: UUID, modelContext: ModelContext) {
        selectionTask?.cancel()
        commitSelection(itemID: itemID, modelContext: modelContext)
    }

    func showGlobal() {
        selectionTask?.cancel()
        selectedItemID = nil
        selectedTaskTitle = nil
        selectedResolvedGID = nil
        updateDetailSelection(gid: nil)
    }

    // MARK: - Task Selection / Detail Polling

    private func commitSelection(itemID: UUID?, modelContext: ModelContext) {
        guard itemID != selectedItemID else {
            if let itemID {
                resolveSelection(for: itemID, modelContext: modelContext, preserveItemSelection: true)
            }
            return
        }

        selectedItemID = itemID
        guard let itemID else {
            selectedTaskTitle = nil
            selectedResolvedGID = nil
            updateDetailSelection(gid: nil)
            return
        }

        resolveSelection(for: itemID, modelContext: modelContext, preserveItemSelection: false)
    }

    private func resolveSelection(
        for itemID: UUID,
        modelContext: ModelContext,
        preserveItemSelection: Bool
    ) {
        let descriptor = FetchDescriptor<DownloadItem>(
            predicate: #Predicate { $0.id == itemID }
        )

        guard let item = (try? modelContext.fetch(descriptor))?.first else {
            if !preserveItemSelection {
                selectedItemID = nil
                selectedTaskTitle = nil
                selectedResolvedGID = nil
                updateDetailSelection(gid: nil)
            }
            return
        }

        selectedTaskTitle = item.fileName
        selectedItemTotalBytes = item.totalBytes
        selectedItemDownloadedBytes = item.downloadedBytes
        let resolvedGID = item.aria2Gid
        let didChangeResolvedGID = resolvedGID != selectedResolvedGID
        selectedResolvedGID = resolvedGID

        if didChangeResolvedGID || !preserveItemSelection {
            updateDetailSelection(gid: resolvedGID)
        }
    }

    private func updateDetailSelection(gid: String?) {
        if gid == selectedGID {
            if let gid, isPanelVisible, detailPollingTask == nil {
                startDetailPolling(gid: gid, sessionID: detailSessionID)
            }
            return
        }

        stopDetailPolling()
        detailSessionID &+= 1
        selectedGID = gid
        detailPollCount = 0
        selectedTaskPeakSpeed = 0

        taskDetail = nil

        if let gid, isPanelVisible {
            startDetailPolling(gid: gid, sessionID: detailSessionID)
        }
    }

    // MARK: - Detail Polling

    private func startDetailPolling(gid: String, sessionID: UInt64) {
        detailPollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.fetchTaskDetail(gid: gid, sessionID: sessionID)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func stopDetailPolling() {
        detailPollingTask?.cancel()
        detailPollingTask = nil
    }

    private func fetchTaskDetail(gid: String, sessionID: UInt64) async {
        detailPollCount += 1

        let fetchedStatus: Aria2TaskStatus
        do {
            fetchedStatus = try await rpcClient.tellStatus(gid: gid)
        } catch let error as Aria2Error where error.isGidNotFound {
            // Only the live detail session may tear itself down.
            // Late responses from an old selection must be ignored.
            guard selectedGID == gid, detailSessionID == sessionID else { return }
            stopDetailPolling()
            selectedGID = nil
            taskDetail = nil
            return
        } catch {
            return
        }

        // Track per-task peak speed
        if fetchedStatus.speed > selectedTaskPeakSpeed {
            selectedTaskPeakSpeed = fetchedStatus.speed
        }

        let fetchedFiles = (try? await rpcClient.getFiles(gid: gid)) ?? []
        let fetchedUris = (try? await rpcClient.getUris(gid: gid)) ?? []

        let fetchedServers: [Aria2ServerList]
        // Use only the per-GID cache (not taskDetail which may belong to a different task)
        let cachedServers = serverCache[gid] ?? []
        if fetchedStatus.downloadStatus == .downloading {
            let shouldRefreshServers =
                detailPollCount % serverPollDivisor == 1 || cachedServers.isEmpty
            if shouldRefreshServers {
                fetchedServers = (try? await rpcClient.getServers(gid: gid))
                    ?? cachedServers
            } else {
                fetchedServers = cachedServers
            }
        } else if cachedServers.isEmpty, detailPollCount == 1 {
            // First poll for a non-active task with no cache: try once
            // (aria2 usually returns [] for paused tasks, but worth trying)
            fetchedServers = (try? await rpcClient.getServers(gid: gid)) ?? []
        } else {
            fetchedServers = cachedServers
        }

        // Cache non-empty server data so it survives taskDetail resets
        if !fetchedServers.isEmpty {
            serverCache[gid] = fetchedServers
        }

        guard selectedGID == gid, detailSessionID == sessionID else { return }

        taskDetail = TaskDetailData(
            files: fetchedFiles,
            uris: fetchedUris,
            servers: fetchedServers,
            status: fetchedStatus,
            bitfield: fetchedStatus.bitfield,
            pieceCount: fetchedStatus.numPiecesValue,
            pieceLength: fetchedStatus.pieceLengthValue
        )
    }

    // MARK: - Lifecycle

    func tearDown() {
        selectionTask?.cancel()
        stopDetailPolling()
    }
}
