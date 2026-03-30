import Foundation
import SwiftData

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

    /// Panel navigation is driven by the selected item, not by aria2 detail availability.
    /// This prevents transient RPC failures from kicking the UI back to global mode.
    private(set) var selectedItemID: UUID?
    private(set) var selectedTaskTitle: String?
    /// Last gid resolved from the selected item.
    /// Stored separately so repeated snapshot refreshes do not resurrect a stale detail session.
    private var selectedResolvedGID: String?
    /// Active gid for the current detail polling session only.
    private(set) var selectedGID: String?
    private(set) var taskDetail: TaskDetailData?
    private var detailPollingTask: Task<Void, Never>?
    private var detailPollCount = 0
    private var detailSessionID: UInt64 = 0

    /// Debounce task for selection changes — absorbs transient empty
    /// states emitted by Table when @Query refreshes its data source.
    private var selectionTask: Task<Void, Never>?

    /// Per-GID cache of last-known non-empty server lists.
    /// Survives detail resets so paused tasks retain connection info.
    private var serverCache: [String: [Aria2ServerList]] = [:]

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

    var isShowingTaskDetail: Bool {
        selectedItemID != nil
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
            status: fetchedStatus
        )
    }

    // MARK: - Lifecycle

    func tearDown() {
        selectionTask?.cancel()
        stopDetailPolling()
    }
}
