import Foundation
import Testing
@testable import Veloria

@Suite("DownloadFlowViewModel")
@MainActor
struct DownloadFlowViewModelTests {
    private let mockClient = MockAria2RPCClient()

    private func makeSnapshot(
        downloadSpeed: Int64 = 1000,
        uploadSpeed: Int64 = 200,
        activeTasks: [Aria2TaskStatus] = [],
        waitingTasks: [Aria2TaskStatus] = []
    ) -> Aria2PollSnapshot {
        Aria2PollSnapshot(
            timestamp: Date(),
            activeTasks: activeTasks,
            waitingTasks: waitingTasks,
            stoppedTasks: [],
            globalStat: Aria2GlobalStat(
                downloadSpeed: String(downloadSpeed),
                uploadSpeed: String(uploadSpeed),
                numActive: String(activeTasks.count),
                numWaiting: String(waitingTasks.count),
                numStopped: "0",
                numStoppedTotal: "0"
            )
        )
    }

    private func makeTaskStatus(gid: String, speed: Int64 = 500) -> Aria2TaskStatus {
        Aria2TaskStatus(
            gid: gid,
            status: "active",
            totalLength: "1000000",
            completedLength: "500000",
            downloadSpeed: String(speed),
            uploadSpeed: "0",
            connections: "4",
            numPieces: "10",
            dir: "/tmp",
            files: nil,
            errorCode: nil,
            errorMessage: nil,
            bittorrent: nil
        )
    }

    @Test("Ingest snapshot updates global speed buffers")
    func ingestUpdatesGlobalSpeed() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)

        let snap = makeSnapshot(downloadSpeed: 5000, uploadSpeed: 1000)
        vm.ingestSnapshot(snap)

        #expect(vm.globalDownloadSpeed.latest?.value == 5000)
        #expect(vm.globalUploadSpeed.latest?.value == 1000)
    }

    @Test("Ingest snapshot populates active tasks")
    func ingestPopulatesActiveTasks() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)

        let task = makeTaskStatus(gid: "abc123", speed: 2000)
        let snap = makeSnapshot(activeTasks: [task])
        vm.ingestSnapshot(snap)

        #expect(vm.activeTasks.count == 1)
        #expect(vm.activeTasks.first?.gid == "abc123")
    }

    @Test("Per-task speed buffer created and updated")
    func perTaskSpeedBuffer() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)

        let task1 = makeTaskStatus(gid: "gid-1", speed: 1000)
        let task2 = makeTaskStatus(gid: "gid-2", speed: 2000)
        vm.ingestSnapshot(makeSnapshot(activeTasks: [task1, task2]))

        #expect(vm.taskSpeedBuffers["gid-1"]?.latest?.value == 1000)
        #expect(vm.taskSpeedBuffers["gid-2"]?.latest?.value == 2000)
    }

    @Test("Stale task buffers pruned when no longer active")
    func staleBufferPruning() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)

        let task = makeTaskStatus(gid: "temp-gid", speed: 500)
        vm.ingestSnapshot(makeSnapshot(activeTasks: [task]))
        #expect(vm.taskSpeedBuffers["temp-gid"] != nil)

        vm.ingestSnapshot(makeSnapshot(activeTasks: []))
        #expect(vm.taskSpeedBuffers["temp-gid"] == nil)
    }

    @Test("Select task sets detail mode")
    func selectTaskSetsDetail() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)
        vm.isPanelVisible = true
        #expect(!vm.isShowingDetail)

        vm.selectTask(gid: "some-gid")
        #expect(vm.isShowingDetail)
        #expect(vm.selectedGID == "some-gid")

        vm.selectTask(gid: nil)
        #expect(!vm.isShowingDetail)
    }

    @Test("Global stat forwarded from snapshot")
    func globalStatForwarded() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)
        let snap = makeSnapshot(downloadSpeed: 9999)
        vm.ingestSnapshot(snap)

        #expect(vm.globalStat?.currentDownloadSpeed == 9999)
    }

    @Test("Multiple snapshots accumulate in buffers")
    func multipleSnapshots() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)

        for i in 1...5 {
            let snap = makeSnapshot(downloadSpeed: Int64(i * 1000))
            vm.ingestSnapshot(snap)
        }

        #expect(vm.globalDownloadSpeed.points.count == 5)
        #expect(vm.globalDownloadSpeed.latest?.value == 5000)
    }

    // MARK: - New tests for redesign

    @Test("handleDisconnect clears live data but preserves selectedGID")
    func disconnectClearsLiveData() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)
        vm.isPanelVisible = true

        let task = makeTaskStatus(gid: "x", speed: 1000)
        vm.ingestSnapshot(makeSnapshot(activeTasks: [task]))
        vm.selectTask(gid: "x")
        #expect(vm.activeTasks.count == 1)
        #expect(vm.globalStat != nil)
        #expect(vm.selectedGID == "x")

        vm.handleDisconnect()

        #expect(vm.activeTasks.isEmpty)
        #expect(vm.waitingTasks.isEmpty)
        #expect(vm.globalStat == nil)
        #expect(vm.selectedGID == "x")
        #expect(vm.taskDetail == nil)
    }

    @Test("panelVisible=false stops detail polling and clears selection")
    func panelHiddenStopsPolling() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)
        vm.isPanelVisible = true
        vm.selectTask(gid: "gid-abc")
        #expect(vm.selectedGID == "gid-abc")

        vm.isPanelVisible = false
        #expect(vm.selectedGID == nil)
        #expect(vm.taskDetail == nil)
    }

    @Test("selectTask always processes even same GID")
    func selectSameGIDProcesses() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)
        vm.isPanelVisible = true

        vm.selectTask(gid: "gid-1")
        #expect(vm.selectedGID == "gid-1")

        vm.selectTask(gid: "gid-1")
        #expect(vm.selectedGID == "gid-1")
    }

    @Test("primaryTask returns fastest active task")
    func primaryTaskReturnsFastest() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)

        let slow = makeTaskStatus(gid: "slow", speed: 100)
        let fast = makeTaskStatus(gid: "fast", speed: 9000)
        vm.ingestSnapshot(makeSnapshot(activeTasks: [slow, fast]))

        #expect(vm.primaryTask?.gid == "fast")
    }

    @Test("primaryTask is nil when no active tasks")
    func primaryTaskNilWhenEmpty() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)
        vm.ingestSnapshot(makeSnapshot(activeTasks: []))
        #expect(vm.primaryTask == nil)
    }

    @Test("selectTask with nil GID when panel hidden does not crash")
    func selectNilWhenPanelHidden() {
        let vm = DownloadFlowViewModel(rpcClient: mockClient)
        vm.isPanelVisible = false
        vm.selectTask(gid: nil)
        #expect(vm.selectedGID == nil)
    }
}
