import Foundation
import SwiftData
import Testing
@testable import Veloria

@Suite("DownloadFlowViewModel")
@MainActor
struct DownloadFlowViewModelTests {
    private func makeSnapshot(
        downloadSpeed: Int64 = 1000,
        uploadSpeed: Int64 = 200,
        activeTasks: [Aria2TaskStatus] = []
    ) -> Aria2PollSnapshot {
        Aria2PollSnapshot(
            timestamp: Date(),
            activeTasks: activeTasks,
            waitingTasks: [],
            stoppedTasks: [],
            globalStat: Aria2GlobalStat(
                downloadSpeed: String(downloadSpeed),
                uploadSpeed: String(uploadSpeed),
                numActive: String(activeTasks.count),
                numWaiting: "0",
                numStopped: "0",
                numStoppedTotal: "0"
            )
        )
    }

    private func makeStatus(gid: String, speed: Int64 = 500, status: String = "active") -> Aria2TaskStatus {
        Aria2TaskStatus(
            gid: gid,
            status: status,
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

    private func makeModelContext() throws -> ModelContext {
        let schema = Schema([DownloadItem.self, DownloadCategory.self, AppSettings.self])
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return container.mainContext
    }

    @discardableResult
    private func insertItem(
        id: UUID = UUID(),
        gid: String?,
        fileName: String = "example.zip",
        context: ModelContext
    ) throws -> DownloadItem {
        let item = DownloadItem(
            url: "https://example.com/\(fileName)",
            fileName: fileName,
            saveDirectory: "/tmp"
        )
        item.id = id
        item.aria2Gid = gid
        context.insert(item)
        try context.save()
        return item
    }

    @Test("Ingest snapshot updates global buffers")
    func ingestSnapshotUpdatesBuffers() {
        let vm = DownloadFlowViewModel(rpcClient: MockAria2RPCClient())

        vm.ingestSnapshot(makeSnapshot(downloadSpeed: 5000, uploadSpeed: 1000))

        #expect(vm.globalDownloadSpeed.latest?.value == 5000)
        #expect(vm.globalUploadSpeed.latest?.value == 1000)
    }

    @Test("Selecting one item immediately enters task mode")
    func selectingItemImmediatelyEntersTaskMode() throws {
        let vm = DownloadFlowViewModel(rpcClient: MockAria2RPCClient())
        let context = try makeModelContext()
        let item = try insertItem(gid: nil, fileName: "instant.pkg", context: context)

        vm.handleSelectionChange([item.id], modelContext: context)

        #expect(vm.isShowingTaskDetail)
        #expect(vm.selectedItemID == item.id)
        #expect(vm.selectedTaskTitle == "instant.pkg")
        #expect(vm.selectedGID == nil)
    }

    @Test("Deselection is delayed to ignore transient empty selection")
    func deselectionIsDelayed() async throws {
        let vm = DownloadFlowViewModel(rpcClient: MockAria2RPCClient())
        let context = try makeModelContext()
        let item = try insertItem(gid: "gid-a", context: context)

        vm.handleSelectionChange([item.id], modelContext: context)
        vm.handleSelectionChange([], modelContext: context)

        #expect(vm.selectedItemID == item.id)
        #expect(vm.isShowingTaskDetail)

        try await Task.sleep(for: .milliseconds(220))

        #expect(vm.selectedItemID == nil)
        #expect(vm.selectedGID == nil)
        #expect(vm.isShowingTaskDetail == false)
    }

    @Test("Disconnect clears live detail but preserves current task mode")
    func disconnectPreservesTaskMode() async throws {
        let client = MockAria2RPCClient()
        client.tellStatusResult = makeStatus(gid: "gid-a")
        let vm = DownloadFlowViewModel(rpcClient: client)
        let context = try makeModelContext()
        let item = try insertItem(gid: "gid-a", context: context)

        vm.isPanelVisible = true
        vm.ingestSnapshot(makeSnapshot(activeTasks: [makeStatus(gid: "gid-a")]))
        vm.handleSelectionChange([item.id], modelContext: context)
        try await Task.sleep(for: .milliseconds(50))

        vm.handleDisconnect()

        #expect(vm.activeTasks.isEmpty)
        #expect(vm.globalStat == nil)
        #expect(vm.selectedItemID == item.id)
        #expect(vm.isShowingTaskDetail)
        #expect(vm.selectedGID == nil)
        #expect(vm.taskDetail == nil)
    }

    @Test("refreshSelection follows aria2 gid changes without leaving task mode")
    func refreshSelectionFollowsGIDChanges() throws {
        let vm = DownloadFlowViewModel(rpcClient: MockAria2RPCClient())
        let context = try makeModelContext()
        let item = try insertItem(gid: "gid-a", fileName: "sample.iso", context: context)

        vm.handleSelectionChange([item.id], modelContext: context)
        #expect(vm.selectedGID == "gid-a")

        item.aria2Gid = "gid-b"
        try context.save()

        vm.refreshSelection(modelContext: context)

        #expect(vm.selectedItemID == item.id)
        #expect(vm.selectedTaskTitle == "sample.iso")
        #expect(vm.selectedGID == "gid-b")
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
                connections: "4",
                numPieces: "10",
                dir: "/tmp",
                files: nil,
                errorCode: nil,
                errorMessage: nil,
                bittorrent: nil
            )
        }

        let vm = DownloadFlowViewModel(rpcClient: client)
        let context = try makeModelContext()
        let itemA = try insertItem(gid: "gid-a", fileName: "a.iso", context: context)
        let itemB = try insertItem(gid: "gid-b", fileName: "b.iso", context: context)

        vm.isPanelVisible = true
        vm.handleSelectionChange([itemA.id], modelContext: context)
        try await Task.sleep(for: .milliseconds(20))
        vm.handleSelectionChange([itemB.id], modelContext: context)
        try await Task.sleep(for: .milliseconds(280))

        #expect(vm.selectedItemID == itemB.id)
        #expect(vm.selectedTaskTitle == "b.iso")
        #expect(vm.selectedGID == "gid-b")
        #expect(vm.taskDetail?.status?.gid == "gid-b")
    }
}
