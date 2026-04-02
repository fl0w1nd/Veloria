import Foundation

/// Single source of truth for real-time download state.
///
/// All UI reads for live download data flow through this store.
/// SwiftData is relegated to low-frequency persistence projection;
/// it no longer drives the main list refresh cadence.
///
/// Data flow:
///   aria2 poll -> EngineSessionCoordinator -> DownloadRuntimeStore -> UI
///   User intent -> CommandService -> RuntimeStore + Repository
@MainActor
@Observable
final class DownloadRuntimeStore {

    // MARK: - Task State

    /// Canonical task collection keyed by stable UUID.
    private(set) var tasks: [UUID: TaskRuntimeState] = [:]

    /// Reverse index from aria2 GID to task UUID for fast poll updates.
    private var gidIndex: [String: UUID] = [:]

    // MARK: - Engine State

    private(set) var globalStat: Aria2GlobalStat?
    private(set) var isConnected: Bool = false

    /// Monotonically increasing counter bumped on each snapshot ingestion.
    private(set) var snapshotVersion: UInt64 = 0

    // MARK: - Persistence Projection Tracking

    /// Task IDs whose status transitioned since last persistence flush.
    private(set) var dirtyTaskIDs: Set<UUID> = []

    /// Task IDs that completed or failed (immediate persistence needed).
    private(set) var urgentTaskIDs: Set<UUID> = []

    // MARK: - Derived Collections

    /// All tasks sorted by creation date (newest first), matching the old @Query sort.
    var sortedTasks: [TaskRuntimeState] {
        tasks.values.sorted { $0.createdAt > $1.createdAt }
    }

    /// Only actively downloading tasks.
    var activeTasks: [TaskRuntimeState] {
        tasks.values.filter { $0.status == .downloading }
    }

    /// Active + pending + queued tasks.
    var inProgressTasks: [TaskRuntimeState] {
        tasks.values.filter {
            $0.status == .downloading || $0.status == .pending || $0.status == .queued
        }
    }

    /// Tasks suitable for MenuBarExtra display.
    var menuBarTasks: [TaskRuntimeState] {
        tasks.values
            .filter { $0.status == .downloading || $0.status == .pending }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var taskCount: Int { tasks.count }

    // MARK: - Task Registration

    /// Register a new task (from addDownload or startup hydration).
    func register(_ task: TaskRuntimeState) {
        tasks[task.id] = task
        if let gid = task.aria2Gid {
            gidIndex[gid] = task.id
        }
        dirtyTaskIDs.insert(task.id)
    }

    /// Register multiple tasks at once (startup hydration).
    func registerBatch(_ batch: [TaskRuntimeState]) {
        for task in batch {
            tasks[task.id] = task
            if let gid = task.aria2Gid {
                gidIndex[gid] = task.id
            }
        }
    }

    /// Remove a task from the runtime store.
    func remove(id: UUID) {
        if let task = tasks.removeValue(forKey: id),
           let gid = task.aria2Gid {
            gidIndex.removeValue(forKey: gid)
        }
        dirtyTaskIDs.remove(id)
        urgentTaskIDs.remove(id)
    }

    /// Update a task's aria2 GID (e.g. after retry assigns a new GID).
    func updateGID(for taskID: UUID, newGID: String) {
        guard var task = tasks[taskID] else { return }
        if let oldGID = task.aria2Gid {
            gidIndex.removeValue(forKey: oldGID)
        }
        task.aria2Gid = newGID
        tasks[taskID] = task
        gidIndex[newGID] = taskID
    }

    // MARK: - Snapshot Ingestion

    /// Ingest a poll snapshot from aria2, updating all tracked tasks.
    func ingestSnapshot(_ snapshot: Aria2PollSnapshot) {
        globalStat = snapshot.globalStat
        snapshotVersion &+= 1

        for taskStatus in snapshot.allTasks {
            applyEngineStatus(taskStatus)
        }

        zeroSpeedForStaleTasks(liveGIDs: Set(snapshot.allTasks.map(\.gid)))
    }

    /// Apply a single aria2 task status update to the matching runtime task.
    private func applyEngineStatus(_ status: Aria2TaskStatus) {
        guard let taskID = gidIndex[status.gid],
              var task = tasks[taskID] else { return }

        let previousStatus = task.status
        let newStatus = status.downloadStatus
        task.status = newStatus
        task.downloadedBytes = mergedCompletedBytes(
            current: task.downloadedBytes,
            remote: status.completedBytes,
            status: newStatus
        )
        task.speed = status.speed
        if status.totalBytes > 0 {
            task.totalBytes = status.totalBytes
        }

        if let actualPath = status.files?.first?.path, !actualPath.isEmpty {
            let actualFileName = (actualPath as NSString).lastPathComponent
            let actualDirectory = (actualPath as NSString).deletingLastPathComponent
            if !actualFileName.isEmpty && actualFileName != task.fileName {
                task.fileName = actualFileName
                dirtyTaskIDs.insert(taskID)
            }
            if !actualDirectory.isEmpty && actualDirectory != task.saveDirectory {
                task.saveDirectory = actualDirectory
                dirtyTaskIDs.insert(taskID)
            }
        }

        if newStatus == .completed && task.completedAt == nil {
            task.completedAt = Date()
        }

        tasks[taskID] = task

        if previousStatus != newStatus {
            dirtyTaskIDs.insert(taskID)
            if newStatus == .completed || newStatus == .failed {
                urgentTaskIDs.insert(taskID)
            }
        }
    }

    /// Zero out speed for tasks that disappeared from the poll snapshot
    /// (e.g. removed externally) but are still tracked locally.
    private func zeroSpeedForStaleTasks(liveGIDs: Set<String>) {
        for (gid, taskID) in gidIndex where !liveGIDs.contains(gid) {
            guard var task = tasks[taskID], task.speed != 0 else { continue }
            task.speed = 0
            tasks[taskID] = task
        }
    }

    // MARK: - Connection State

    func setConnected(_ connected: Bool) {
        isConnected = connected
        if !connected {
            globalStat = nil
            snapshotVersion &+= 1
            for (id, var task) in tasks where task.speed != 0 {
                task.speed = 0
                tasks[id] = task
            }
        }
    }

    // MARK: - Persistence Flush

    /// Returns and clears the set of dirty task IDs for the persistence layer.
    func drainDirtyTaskIDs() -> Set<UUID> {
        let ids = dirtyTaskIDs
        dirtyTaskIDs.removeAll()
        return ids
    }

    /// Returns and clears the set of urgent task IDs.
    func drainUrgentTaskIDs() -> Set<UUID> {
        let ids = urgentTaskIDs
        urgentTaskIDs.removeAll()
        return ids
    }

    // MARK: - Lookup

    /// Find a task by its stable UUID.
    func task(for id: UUID) -> TaskRuntimeState? {
        tasks[id]
    }

    /// Find a task by its current aria2 GID.
    func task(forGID gid: String) -> TaskRuntimeState? {
        guard let id = gidIndex[gid] else { return nil }
        return tasks[id]
    }

    // MARK: - Helpers

    private func mergedCompletedBytes(
        current: Int64,
        remote: Int64,
        status: DownloadStatus
    ) -> Int64 {
        if status == .paused, remote == 0, current > 0 {
            return current
        }
        return remote
    }
}
