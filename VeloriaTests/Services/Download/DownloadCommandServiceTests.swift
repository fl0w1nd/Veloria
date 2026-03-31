import Foundation
import SwiftData
import Testing
@testable import Veloria

@Suite("DownloadCommandService")
@MainActor
struct DownloadCommandServiceTests {
    private let container: ModelContainer
    private let context: ModelContext
    private let runtimeStore: DownloadRuntimeStore
    private let repository: DownloadRepository
    private let mockClient: MockAria2RPCClient
    private let service: DownloadCommandService

    init() throws {
        let schema = Schema([
            DownloadItem.self,
            DownloadCategory.self,
            AppSettings.self,
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [config])
        context = container.mainContext
        runtimeStore = DownloadRuntimeStore()
        repository = DownloadRepository(modelContext: context)
        mockClient = MockAria2RPCClient()
        service = DownloadCommandService(
            rpcClient: mockClient,
            runtimeStore: runtimeStore,
            repository: repository
        )
    }

    @Test("hasActiveDownloads only counts downloading tasks")
    func hasActiveDownloadsOnlyCountsDownloadingTasks() throws {
        var pausedTask = TaskRuntimeState(from: DownloadItem(
            url: "https://example.com/paused.zip",
            fileName: "paused.zip",
            saveDirectory: "/tmp"
        ))
        pausedTask.status = .paused
        runtimeStore.register(pausedTask)

        #expect(!service.hasActiveDownloads)

        var downloadingTask = TaskRuntimeState(from: DownloadItem(
            url: "https://example.com/live.zip",
            fileName: "live.zip",
            saveDirectory: "/tmp"
        ))
        downloadingTask.status = .downloading
        runtimeStore.register(downloadingTask)

        #expect(service.hasActiveDownloads)
    }

    @Test("prepareForTermination pauses active downloads silently")
    func prepareForTerminationPausesActiveDownloadsSilently() async throws {
        let item = DownloadItem(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp"
        )
        item.aria2Gid = "gid-live-1"
        item.status = .downloading
        context.insert(item)
        try context.save()
        runtimeStore.register(TaskRuntimeState(from: item))

        await service.prepareForTermination()

        let persisted = try repository.fetchItem(id: item.id)
        #expect(persisted?.status == .paused)
        #expect(runtimeStore.task(for: item.id)?.status == .paused)
        #expect(mockClient.callLog.filter { $0 == "pause" }.count == 1)
    }
}
