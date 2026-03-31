import Foundation
import SwiftData
import Testing
@testable import Veloria

@Suite("EngineSessionCoordinator")
@MainActor
struct EngineSessionCoordinatorTests {
    private let container: ModelContainer
    private let runtimeStore: DownloadRuntimeStore
    private let repository: DownloadRepository
    private let coordinator: EngineSessionCoordinator

    init() throws {
        let schema = Schema([
            DownloadItem.self,
            DownloadCategory.self,
            AppSettings.self,
        ])
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [configuration])
        runtimeStore = DownloadRuntimeStore()
        repository = DownloadRepository(modelContext: container.mainContext)
        coordinator = EngineSessionCoordinator(
            rpcClient: MockAria2RPCClient(),
            processManager: Aria2ProcessManager(rpcPort: 9999, rpcSecret: "test"),
            runtimeStore: runtimeStore,
            repository: repository
        )
    }

    @Test("recoverOrphanedTasks imports missing waiting task")
    func recoverOrphanedTasksImportsMissingWaitingTask() throws {
        let status = Aria2TaskStatus(
            gid: "gid-paused-1",
            status: "paused",
            totalLength: "2048",
            completedLength: "1024",
            downloadSpeed: "0",
            uploadSpeed: "0",
            uploadLength: "0",
            connections: "2",
            numPieces: nil,
            pieceLength: nil,
            bitfield: nil,
            dir: "/tmp/downloads",
            files: [
                Aria2File(
                    index: "1",
                    path: "/tmp/downloads/archive.zip",
                    length: "2048",
                    completedLength: "1024",
                    selected: "true",
                    uris: [Aria2URI(uri: "https://example.com/archive.zip", status: "used")]
                )
            ],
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
        let snapshot = Aria2PollSnapshot(
            timestamp: Date(),
            activeTasks: [],
            waitingTasks: [status],
            stoppedTasks: [],
            globalStat: Aria2GlobalStat(
                downloadSpeed: "0",
                uploadSpeed: "0",
                numActive: "0",
                numWaiting: "1",
                numStopped: "0",
                numStoppedTotal: "0"
            )
        )

        coordinator.recoverOrphanedTasks(from: snapshot)

        let items = try repository.loadAll()
        #expect(items.count == 1)
        #expect(items[0].aria2Gid == "gid-paused-1")
        #expect(items[0].status == .paused)
        #expect(items[0].fileName == "archive.zip")
        #expect(items[0].url == "https://example.com/archive.zip")

        let runtimeTask = runtimeStore.task(forGID: "gid-paused-1")
        #expect(runtimeTask != nil)
        #expect(runtimeTask?.status == .paused)
        #expect(runtimeTask?.downloadedBytes == 1024)
    }
}
