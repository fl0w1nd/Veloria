import Foundation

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

/// Manages time-series data and detail polling for the flow visualization panel.
///
/// After refactoring, this view model:
/// - Reads selection state from `DownloadRuntimeStore` (no more ModelContext lookups)
/// - Keeps ownership of time-series buffers and detail polling (its core value)
/// - No longer coordinates selection debouncing (the AppKit bridge + RuntimeStore
///   eliminate the root cause of transient empty selections)
@MainActor
@Observable
final class DownloadFlowViewModel {
    // MARK: - Configuration

    private let bufferCapacity = 240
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

    private(set) var peakDownloadSpeed: Int64 = 0
    private(set) var peakUploadSpeed: Int64 = 0
    private(set) var totalDownloadedSession: Int64 = 0
    private(set) var totalUploadedSession: Int64 = 0
    private(set) var sessionStartTime = Date()

    /// Accumulated seconds where download speed was > 0.
    private var activeDownloadSeconds: TimeInterval = 0
    private var lastSnapshotTime: Date?

    // MARK: - Cumulative Statistics

    /// Baseline cumulative bytes loaded from AppSettings at startup.
    private var cumulativeDownloadedBase: Int64 = 0
    private var cumulativeUploadedBase: Int64 = 0

    /// How much of the session total has already been flushed to persistence.
    private var lastFlushedDownloaded: Int64 = 0
    private var lastFlushedUploaded: Int64 = 0

    /// All-time cumulative downloaded bytes (persisted base + current session).
    var cumulativeDownloadedTotal: Int64 {
        cumulativeDownloadedBase + totalDownloadedSession
    }

    /// All-time cumulative uploaded bytes (persisted base + current session).
    var cumulativeUploadedTotal: Int64 {
        cumulativeUploadedBase + totalUploadedSession
    }

    /// Load cumulative baseline from persisted settings.
    func loadCumulativeBaseline(downloaded: Int64, uploaded: Int64) {
        cumulativeDownloadedBase = downloaded
        cumulativeUploadedBase = uploaded
    }

    /// Returns the unflushed session delta and advances the flush watermark.
    func drainSessionDelta() -> (downloaded: Int64, uploaded: Int64) {
        let dlDelta = totalDownloadedSession - lastFlushedDownloaded
        let ulDelta = totalUploadedSession - lastFlushedUploaded
        lastFlushedDownloaded = totalDownloadedSession
        lastFlushedUploaded = totalUploadedSession
        return (dlDelta, ulDelta)
    }

    // MARK: - Selected Task Detail

    /// Panel navigation driven by the selected item, not by aria2 detail availability.
    private(set) var selectedItemID: UUID?
    private(set) var selectedTaskTitle: String?
    private(set) var selectedItemTotalBytes: Int64?
    private(set) var selectedItemDownloadedBytes: Int64 = 0
    private(set) var selectedTaskProxyAlias: String?
    private var selectedResolvedGID: String?
    private(set) var selectedGID: String?
    private(set) var taskDetail: TaskDetailData?
    private var detailPollingTask: Task<Void, Never>?
    private var detailPollCount = 0
    private var detailSessionID: UInt64 = 0

    private(set) var selectedTaskPeakSpeed: Int64 = 0

    private var serverCache: [String: [Aria2ServerList]] = [:]
    private var lastKnownCompleted: [String: Int64] = [:]
    private var lastKnownUploaded: [String: Int64] = [:]

    // MARK: - Panel Lifecycle

    var isPanelVisible: Bool = false {
        didSet {
            if !isPanelVisible {
                stopDetailPolling()
            } else if let gid = selectedGID, detailPollingTask == nil {
                startDetailPolling(gid: gid, sessionID: detailSessionID)
            }
        }
    }

    var primaryTask: Aria2TaskStatus? {
        activeTasks.max(by: { $0.speed < $1.speed })
    }

    var selectedTaskSpeedBuffer: TimeSeriesBuffer? {
        guard let gid = selectedGID else { return nil }
        return taskSpeedBuffers[gid]
    }

    var selectedTaskUploadSpeedBuffer: TimeSeriesBuffer? {
        guard let gid = selectedGID else { return nil }
        return taskUploadSpeedBuffers[gid]
    }

    var isShowingTaskDetail: Bool {
        selectedItemID != nil
    }

    var sessionUptime: String {
        let elapsed = Int(Date().timeIntervalSince(sessionStartTime))
        if elapsed < 60 { return "\(elapsed)s" }
        if elapsed < 3600 { return "\(elapsed / 60)m \(elapsed % 60)s" }
        return "\(elapsed / 3600)h \((elapsed % 3600) / 60)m"
    }

    // MARK: - Global Aggregate Stats

    /// Total connections across all active tasks.
    var totalConnections: Int {
        activeTasks.reduce(0) { $0 + $1.connectionCount }
    }

    /// Aggregate bytes completed across all active downloads.
    var globalCompletedBytes: Int64 {
        activeTasks.reduce(0) { $0 + $1.completedBytes }
    }

    /// Aggregate total bytes across all active downloads.
    var globalTotalBytes: Int64 {
        activeTasks.reduce(0) { $0 + $1.totalBytes }
    }

    /// Overall progress fraction (0.0–1.0) for all active downloads.
    var globalProgress: Double {
        guard globalTotalBytes > 0 else { return 0 }
        return Double(globalCompletedBytes) / Double(globalTotalBytes)
    }

    /// Average download speed — only counts time where downloads were active.
    var averageDownloadSpeed: Int64 {
        guard activeDownloadSeconds > 0, totalDownloadedSession > 0 else { return 0 }
        return Int64(Double(totalDownloadedSession) / activeDownloadSeconds)
    }

    private let rpcClient: Aria2RPCClientProtocol
    private weak var runtimeStore: DownloadRuntimeStore?

    init(rpcClient: Aria2RPCClientProtocol, runtimeStore: DownloadRuntimeStore) {
        self.rpcClient = rpcClient
        self.runtimeStore = runtimeStore
    }

    // MARK: - Snapshot Ingestion

    /// Called each time the coordinator receives a new poll snapshot.
    func ingestSnapshot(_ snapshot: Aria2PollSnapshot) {
        let ts = snapshot.timestamp

        let dlSpeed = snapshot.globalStat.currentDownloadSpeed
        let ulSpeed = snapshot.globalStat.currentUploadSpeed

        globalDownloadSpeed.append(Double(dlSpeed), at: ts)
        globalUploadSpeed.append(Double(ulSpeed), at: ts)

        if dlSpeed > peakDownloadSpeed { peakDownloadSpeed = dlSpeed }
        if ulSpeed > peakUploadSpeed { peakUploadSpeed = ulSpeed }

        // Track actual active download time
        if let lastTime = lastSnapshotTime, dlSpeed > 0 {
            activeDownloadSeconds += ts.timeIntervalSince(lastTime)
        }
        lastSnapshotTime = ts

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

        if let gid = selectedGID, detailPollingTask == nil, isPanelVisible {
            startDetailPolling(gid: gid, sessionID: detailSessionID)
        }
    }

    func handleDisconnect() {
        activeTasks = []
        waitingTasks = []
        globalStat = nil
        stopDetailPolling()
        selectedResolvedGID = nil
        selectedGID = nil
        selectedTaskProxyAlias = nil
        taskDetail = nil
    }

    // MARK: - Selection (reads from RuntimeStore, no ModelContext needed)

    /// Called when the user selects an item in the table.
    func handleSelectionChange(_ ids: Set<UUID>) {
        let newID = ids.count == 1 ? ids.first : nil
        commitSelection(itemID: newID)
    }

    /// Refresh the resolved GID for the current selection (e.g. after retry).
    func refreshSelection() {
        guard let selectedItemID else { return }
        resolveSelection(for: selectedItemID, preserveItemSelection: true)
    }

    func effectiveSelectedTotalBytes(
        liveTotal: Int64,
        status: DownloadStatus?
    ) -> Int64 {
        if liveTotal > 0 { return liveTotal }
        if status == .paused, let selectedItemTotalBytes, selectedItemTotalBytes > 0 {
            return selectedItemTotalBytes
        }
        return 0
    }

    func effectiveSelectedCompletedBytes(
        liveCompleted: Int64,
        status: DownloadStatus?
    ) -> Int64 {
        if liveCompleted > 0 { return liveCompleted }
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
        if liveTotal > 0 { return liveTotal }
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
        if liveCompleted > 0 { return liveCompleted }
        if fileCount == 1, status == .paused, selectedItemDownloadedBytes > 0 {
            return selectedItemDownloadedBytes
        }
        return 0
    }

    func showTask(for itemID: UUID) {
        commitSelection(itemID: itemID)
    }

    func showGlobal() {
        selectedItemID = nil
        selectedTaskTitle = nil
        selectedTaskProxyAlias = nil
        selectedResolvedGID = nil
        updateDetailSelection(gid: nil)
    }

    // MARK: - Task Selection / Detail Polling

    private func commitSelection(itemID: UUID?) {
        guard itemID != selectedItemID else {
            if let itemID {
                resolveSelection(for: itemID, preserveItemSelection: true)
            }
            return
        }

        selectedItemID = itemID
        guard let itemID else {
            selectedTaskTitle = nil
            selectedTaskProxyAlias = nil
            selectedResolvedGID = nil
            updateDetailSelection(gid: nil)
            return
        }

        resolveSelection(for: itemID, preserveItemSelection: false)
    }

    /// Resolve task details from the RuntimeStore (no ModelContext needed).
    private func resolveSelection(
        for itemID: UUID,
        preserveItemSelection: Bool
    ) {
        guard let task = runtimeStore?.task(for: itemID) else {
            if !preserveItemSelection {
                selectedItemID = nil
                selectedTaskTitle = nil
                selectedTaskProxyAlias = nil
                selectedResolvedGID = nil
                updateDetailSelection(gid: nil)
            }
            return
        }

        selectedTaskTitle = task.fileName
        selectedItemTotalBytes = task.totalBytes
        selectedItemDownloadedBytes = task.downloadedBytes
        selectedTaskProxyAlias = task.activeProxyAlias
        let resolvedGID = task.aria2Gid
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
        let previousDetail = taskDetail

        let fetchedStatus: Aria2TaskStatus
        do {
            fetchedStatus = try await rpcClient.tellStatus(gid: gid)
        } catch let error as Aria2Error where error.isGidNotFound {
            guard selectedGID == gid, detailSessionID == sessionID else { return }
            stopDetailPolling()
            selectedGID = nil
            taskDetail = nil
            return
        } catch {
            debugLog("fetchTaskDetail tellStatus failed for \(gid): \(error)")
            return
        }

        if fetchedStatus.speed > selectedTaskPeakSpeed {
            selectedTaskPeakSpeed = fetchedStatus.speed
        }

        async let filesTask = rpcClient.getFiles(gid: gid)
        async let urisTask = rpcClient.getUris(gid: gid)

        let fetchedFiles: [Aria2File]
        do {
            fetchedFiles = try await filesTask
        } catch {
            debugLog("fetchTaskDetail getFiles failed for \(gid): \(error)")
            fetchedFiles = previousDetail?.files ?? []
        }

        let fetchedUris: [Aria2URI]
        do {
            fetchedUris = try await urisTask
        } catch {
            debugLog("fetchTaskDetail getUris failed for \(gid): \(error)")
            fetchedUris = previousDetail?.uris ?? []
        }

        let fetchedServers: [Aria2ServerList]
        let cachedServers = serverCache[gid] ?? previousDetail?.servers ?? []
        if fetchedStatus.downloadStatus == .downloading {
            let shouldRefreshServers =
                detailPollCount % serverPollDivisor == 1 || cachedServers.isEmpty
            if shouldRefreshServers {
                do {
                    let servers = try await rpcClient.getServers(gid: gid)
                    fetchedServers = servers.isEmpty ? cachedServers : servers
                } catch {
                    debugLog("fetchTaskDetail getServers failed for \(gid): \(error)")
                    fetchedServers = cachedServers
                }
            } else {
                fetchedServers = cachedServers
            }
        } else if cachedServers.isEmpty, detailPollCount == 1 {
            do {
                fetchedServers = try await rpcClient.getServers(gid: gid)
            } catch {
                debugLog("fetchTaskDetail initial getServers failed for \(gid): \(error)")
                fetchedServers = previousDetail?.servers ?? []
            }
        } else {
            fetchedServers = cachedServers
        }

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
        stopDetailPolling()
    }

    private func debugLog(_ message: String) {
        #if DEBUG
        print("[Veloria] \(message)")
        #endif
    }
}
