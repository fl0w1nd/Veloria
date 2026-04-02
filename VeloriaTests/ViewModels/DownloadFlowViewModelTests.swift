import Foundation
import SwiftData
import Testing
@testable import Veloria

@Suite("DownloadFlowViewModel")
@MainActor
struct DownloadFlowViewModelTests {
    private let container: ModelContainer
    private let context: ModelContext
    private let runtimeStore: DownloadRuntimeStore

    init() throws {
        let schema = Schema([DownloadItem.self, DownloadCategory.self, AppSettings.self])
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [configuration])
        context = container.mainContext
        runtimeStore = DownloadRuntimeStore()
    }

    private func makeSnapshot(
        downloadSpeed: Int64 = 1000,
        uploadSpeed: Int64 = 200,
        activeTasks: [Aria2TaskStatus] = [],
        waitingTasks: [Aria2TaskStatus] = [],
        stoppedTasks: [Aria2TaskStatus] = []
    ) -> Aria2PollSnapshot {
        Aria2PollSnapshot(
            timestamp: Date(),
            activeTasks: activeTasks,
            waitingTasks: waitingTasks,
            stoppedTasks: stoppedTasks,
            globalStat: Aria2GlobalStat(
                downloadSpeed: String(downloadSpeed),
                uploadSpeed: String(uploadSpeed),
                numActive: String(activeTasks.count),
                numWaiting: String(waitingTasks.count),
                numStopped: String(stoppedTasks.count),
                numStoppedTotal: String(stoppedTasks.count)
            )
        )
    }

    private func makeStatus(
        gid: String,
        speed: Int64 = 500,
        uploadSpeed: Int64 = 0,
        completedBytes: Int64 = 500_000,
        uploadedBytes: Int64 = 0,
        status: String = "active"
    ) -> Aria2TaskStatus {
        Aria2TaskStatus(
            gid: gid,
            status: status,
            totalLength: "1000000",
            completedLength: String(completedBytes),
            downloadSpeed: String(speed),
            uploadSpeed: String(uploadSpeed),
            uploadLength: String(uploadedBytes),
            connections: "4",
            numPieces: "10",
            pieceLength: nil,
            bitfield: nil,
            dir: "/tmp",
            files: nil,
            errorCode: nil,
            errorMessage: nil,
            bittorrent: nil,
            infoHash: nil,
            numSeeders: nil,
            seeder: nil,
            verifiedLength: nil,
            followedBy: nil,
            following: nil,
            belongsTo: nil
        )
    }

    /// Insert a DownloadItem into SwiftData and register it in the runtime store.
    @discardableResult
    private func insertItem(
        id: UUID = UUID(),
        gid: String?,
        fileName: String = "example.zip",
        totalBytes: Int64? = nil,
        downloadedBytes: Int64 = 0,
        status: DownloadStatus = .pending
    ) throws -> TaskRuntimeState {
        let item = DownloadItem(
            url: "https://example.com/\(fileName)",
            fileName: fileName,
            saveDirectory: "/tmp"
        )
        item.id = id
        item.aria2Gid = gid
        item.totalBytes = totalBytes
        item.downloadedBytes = downloadedBytes
        item.status = status
        context.insert(item)
        try context.save()

        let runtimeTask = TaskRuntimeState(from: item)
        runtimeStore.register(runtimeTask)
        return runtimeTask
    }

    @Test("Ingest snapshot updates global buffers")
    func ingestSnapshotUpdatesBuffers() {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )

        vm.ingestSnapshot(makeSnapshot(downloadSpeed: 5000, uploadSpeed: 1000))

        #expect(vm.globalDownloadSpeed.latest?.value == 5000)
        #expect(vm.globalUploadSpeed.latest?.value == 1000)
    }

    @Test("Session transfer totals use per-task deltas")
    func sessionTransferTotalsUsePerTaskDeltas() {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )

        vm.ingestSnapshot(
            makeSnapshot(
                activeTasks: [
                    makeStatus(
                        gid: "gid-a",
                        speed: 1_000,
                        uploadSpeed: 100,
                        completedBytes: 1_000,
                        uploadedBytes: 200
                    )
                ]
            )
        )

        #expect(vm.totalDownloadedSession == 0)
        #expect(vm.totalUploadedSession == 0)

        vm.ingestSnapshot(
            makeSnapshot(
                activeTasks: [
                    makeStatus(
                        gid: "gid-a",
                        speed: 1_200,
                        uploadSpeed: 150,
                        completedBytes: 1_600,
                        uploadedBytes: 320
                    )
                ]
            )
        )

        #expect(vm.totalDownloadedSession == 600)
        #expect(vm.totalUploadedSession == 120)
    }

    @Test("Session download totals keep final chunk after task moves to stopped")
    func sessionTotalsIncludeFinalStoppedChunk() {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )

        vm.ingestSnapshot(
            makeSnapshot(
                activeTasks: [
                    makeStatus(gid: "gid-a", completedBytes: 4_000, status: "active")
                ]
            )
        )

        vm.ingestSnapshot(
            makeSnapshot(
                stoppedTasks: [
                    makeStatus(gid: "gid-a", completedBytes: 5_000, status: "complete")
                ]
            )
        )

        #expect(vm.totalDownloadedSession == 1_000)
    }

    @Test("Session upload totals do not re-add cumulative upload length")
    func sessionUploadTotalsDoNotReAddCumulativeValues() {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )

        vm.ingestSnapshot(
            makeSnapshot(
                activeTasks: [
                    makeStatus(gid: "gid-a", uploadSpeed: 80, uploadedBytes: 256)
                ]
            )
        )

        vm.ingestSnapshot(
            makeSnapshot(
                activeTasks: [
                    makeStatus(gid: "gid-a", uploadSpeed: 90, uploadedBytes: 256)
                ]
            )
        )

        vm.ingestSnapshot(
            makeSnapshot(
                activeTasks: [
                    makeStatus(gid: "gid-a", uploadSpeed: 100, uploadedBytes: 300)
                ]
            )
        )

        #expect(vm.totalUploadedSession == 44)
    }

    @Test("Selected task chart stays visible and falls to zero after pause")
    func selectedTaskChartFallsToZeroAfterPause() throws {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )
        let task = try insertItem(gid: "gid-a", fileName: "paused.zip")

        vm.showTask(for: task.id)

        vm.ingestSnapshot(
            makeSnapshot(
                activeTasks: [
                    makeStatus(gid: "gid-a", speed: 1_500, status: "active")
                ]
            )
        )

        vm.ingestSnapshot(
            makeSnapshot(
                waitingTasks: [
                    makeStatus(gid: "gid-a", speed: 0, status: "paused")
                ]
            )
        )

        #expect(vm.selectedTaskSpeedBuffer?.points.count == 2)
        #expect(vm.selectedTaskSpeedBuffer?.latest?.value == 0)
    }

    @Test("Selecting one item immediately enters task mode")
    func selectingItemImmediatelyEntersTaskMode() throws {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )
        let task = try insertItem(gid: nil, fileName: "instant.pkg")

        vm.handleSelectionChange([task.id])

        #expect(vm.isShowingTaskDetail)
        #expect(vm.selectedItemID == task.id)
        #expect(vm.selectedTaskTitle == "instant.pkg")
        #expect(vm.selectedGID == nil)
    }

    @Test("Deselection clears task mode")
    func deselectionClearsTaskMode() throws {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )
        let task = try insertItem(gid: "gid-a")

        vm.handleSelectionChange([task.id])
        #expect(vm.isShowingTaskDetail)

        vm.handleSelectionChange([])
        #expect(vm.selectedItemID == nil)
        #expect(vm.isShowingTaskDetail == false)
    }

    @Test("Disconnect clears live detail but preserves current task mode")
    func disconnectPreservesTaskMode() async throws {
        let client = MockAria2RPCClient()
        client.tellStatusResult = makeStatus(gid: "gid-a")
        let vm = DownloadFlowViewModel(rpcClient: client, runtimeStore: runtimeStore)
        let task = try insertItem(gid: "gid-a")

        vm.isPanelVisible = true
        vm.ingestSnapshot(makeSnapshot(activeTasks: [makeStatus(gid: "gid-a")]))
        vm.handleSelectionChange([task.id])
        try await Task.sleep(for: .milliseconds(50))

        vm.handleDisconnect()

        #expect(vm.activeTasks.isEmpty)
        #expect(vm.globalStat == nil)
        #expect(vm.selectedItemID == task.id)
        #expect(vm.isShowingTaskDetail)
        #expect(vm.selectedGID == nil)
        #expect(vm.taskDetail == nil)
    }

    @Test("refreshSelection follows aria2 gid changes without leaving task mode")
    func refreshSelectionFollowsGIDChanges() throws {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )
        let task = try insertItem(gid: "gid-a", fileName: "sample.iso")

        vm.handleSelectionChange([task.id])
        #expect(vm.selectedGID == "gid-a")

        var updated = task
        updated.aria2Gid = "gid-b"
        runtimeStore.register(updated)
        runtimeStore.updateGID(for: task.id, newGID: "gid-b")

        vm.refreshSelection()

        #expect(vm.selectedItemID == task.id)
        #expect(vm.selectedTaskTitle == "sample.iso")
        #expect(vm.selectedGID == "gid-b")
    }

    @Test("refreshSelection updates persisted fallback bytes")
    func refreshSelectionUpdatesPersistedFallbackBytes() throws {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )
        let task = try insertItem(
            gid: "gid-a",
            fileName: "sample.iso",
            totalBytes: 1_000,
            downloadedBytes: 250
        )

        vm.handleSelectionChange([task.id])
        #expect(vm.selectedItemTotalBytes == 1_000)
        #expect(vm.selectedItemDownloadedBytes == 250)

        var updated = task
        updated.downloadedBytes = 600
        runtimeStore.register(updated)

        vm.refreshSelection()

        #expect(vm.selectedItemDownloadedBytes == 600)
    }

    @Test("paused single file detail falls back to persisted bytes")
    func pausedSingleFileDetailFallsBackToPersistedBytes() throws {
        let vm = DownloadFlowViewModel(
            rpcClient: MockAria2RPCClient(),
            runtimeStore: runtimeStore
        )
        _ = try insertItem(
            gid: "gid-a",
            fileName: "sample.iso",
            totalBytes: 1_000,
            downloadedBytes: 250,
            status: .paused
        )
        let taskID = runtimeStore.tasks.values.first(where: { $0.aria2Gid == "gid-a" })!.id

        vm.handleSelectionChange([taskID])

        #expect(vm.effectiveSelectedTotalBytes(liveTotal: 0, status: .paused) == 1_000)
        #expect(vm.effectiveSelectedCompletedBytes(liveCompleted: 0, status: .paused) == 250)
        #expect(vm.effectiveFileTotalBytes(liveTotal: 0, fileCount: 1, status: .paused) == 1_000)
        #expect(vm.effectiveFileCompletedBytes(liveCompleted: 0, fileCount: 1, status: .paused) == 250)
        #expect(vm.effectiveFileCompletedBytes(liveCompleted: 0, fileCount: 2, status: .paused) == 0)
    }

    @Test("Late response from old selection cannot clear newer task mode")
    func lateResponseCannotClearNewSelection() async throws {
        let client = MockAria2RPCClient()
        client.tellStatusHandler = { gid in
            if gid == "gid-a" {
                try await Task.sleep(for: .milliseconds(200))
                throw Aria2Error.rpcRequestFailed(code: 1, message: "GID gid-a is not found")
            }
            return Aria2TaskStatus(
                gid: gid,
                status: "active",
                totalLength: "1000000",
                completedLength: "500000",
                downloadSpeed: "800",
                uploadSpeed: "0",
                uploadLength: nil,
                connections: "4",
                numPieces: "10",
                pieceLength: nil,
                bitfield: nil,
                dir: "/tmp",
                files: nil,
                errorCode: nil,
                errorMessage: nil,
                bittorrent: nil,
                infoHash: nil,
                numSeeders: nil,
                seeder: nil,
                verifiedLength: nil,
                followedBy: nil,
                following: nil,
                belongsTo: nil
            )
        }

        let vm = DownloadFlowViewModel(rpcClient: client, runtimeStore: runtimeStore)
        let taskA = try insertItem(gid: "gid-a", fileName: "a.iso")
        let taskB = try insertItem(gid: "gid-b", fileName: "b.iso")

        vm.isPanelVisible = true
        vm.handleSelectionChange([taskA.id])
        try await Task.sleep(for: .milliseconds(20))
        vm.handleSelectionChange([taskB.id])
        try await Task.sleep(for: .milliseconds(280))

        #expect(vm.selectedItemID == taskB.id)
        #expect(vm.selectedTaskTitle == "b.iso")
        #expect(vm.selectedGID == "gid-b")
        #expect(vm.taskDetail?.status?.gid == "gid-b")
    }

    @Test("detail polling keeps previous values when secondary RPCs fail")
    func detailPollingKeepsPreviousValuesOnSecondaryFailures() async throws {
        let client = MockAria2RPCClient()
        client.tellStatusResult = makeStatus(gid: "gid-a")
        client.getFilesResult = [
            Aria2File(
                index: "1",
                path: "/tmp/original.iso",
                length: "1000000",
                completedLength: "500000",
                selected: "true",
                uris: []
            )
        ]
        client.getUrisResult = [Aria2URI(uri: "https://example.com/original.iso", status: "used")]
        client.getServersResult = [
            Aria2ServerList(
                index: "1",
                servers: [
                    Aria2ServerInfo(
                        uri: "https://example.com/original.iso",
                        currentUri: "https://cdn.example.com/original.iso",
                        downloadSpeed: "1024"
                    )
                ]
            )
        ]

        let vm = DownloadFlowViewModel(rpcClient: client, runtimeStore: runtimeStore)
        let task = try insertItem(gid: "gid-a", fileName: "original.iso")

        vm.isPanelVisible = true
        vm.handleSelectionChange([task.id])
        try await Task.sleep(for: .milliseconds(50))

        #expect(vm.taskDetail?.files.count == 1)
        #expect(vm.taskDetail?.uris.count == 1)
        #expect(vm.taskDetail?.servers.count == 1)

        client.getFilesHandler = { _ in throw Aria2Error.rpcConnectionFailed("files offline") }
        client.getUrisHandler = { _ in throw Aria2Error.rpcConnectionFailed("uris offline") }
        client.getServersHandler = { _ in throw Aria2Error.rpcConnectionFailed("servers offline") }

        vm.ingestSnapshot(makeSnapshot(activeTasks: [makeStatus(gid: "gid-a")]))
        try await Task.sleep(for: .milliseconds(50))

        #expect(vm.taskDetail?.files.count == 1)
        #expect(vm.taskDetail?.uris.count == 1)
        #expect(vm.taskDetail?.servers.count == 1)
    }
}
