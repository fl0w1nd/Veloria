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

    @MainActor
    private final class FailingDownloadRepository: DownloadRepository {
        var insertError: Error?
        var saveError: Error?

        override func insert(_ item: DownloadItem) throws {
            if let insertError {
                throw insertError
            }
            try super.insert(item)
        }

        override func save() throws {
            if let saveError {
                throw saveError
            }
            try super.save()
        }
    }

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

    @Test("addDownload rolls back aria2 when persistence insert fails")
    func addDownloadRollsBackWhenInsertFails() async throws {
        let failingRepository = FailingDownloadRepository(modelContext: context)
        failingRepository.insertError = CocoaError(.validationMultipleErrors)
        let service = DownloadCommandService(
            rpcClient: mockClient,
            runtimeStore: runtimeStore,
            repository: failingRepository
        )

        await #expect(throws: Error.self) {
            _ = try await service.addDownload(
                url: "https://example.com/file.zip",
                fileName: "file.zip",
                saveDirectory: "/tmp"
            )
        }

        #expect(runtimeStore.tasks.isEmpty)
        #expect(mockClient.callLog.contains("addUri"))
        #expect(mockClient.callLog.contains("forceRemove"))
        #expect(mockClient.callLog.contains("removeDownloadResult"))
    }

    @Test("pauseAll returns failed task ids for RPC failures")
    func pauseAllReturnsFailedTaskIDs() async throws {
        let first = DownloadItem(
            url: "https://example.com/first.zip",
            fileName: "first.zip",
            saveDirectory: "/tmp"
        )
        first.aria2Gid = "gid-success"
        first.status = .downloading
        context.insert(first)

        let second = DownloadItem(
            url: "https://example.com/second.zip",
            fileName: "second.zip",
            saveDirectory: "/tmp"
        )
        second.aria2Gid = "gid-fail"
        second.status = .downloading
        context.insert(second)
        try context.save()

        runtimeStore.register(TaskRuntimeState(from: first))
        runtimeStore.register(TaskRuntimeState(from: second))

        mockClient.pauseHandler = { gid in
            if gid == "gid-fail" {
                throw Aria2Error.rpcConnectionFailed("offline")
            }
            return gid
        }

        let result = await service.pauseAll()

        #expect(result.failedTaskIDs == [second.id])
        #expect(runtimeStore.task(for: first.id)?.status == .paused)
        #expect(runtimeStore.task(for: second.id)?.status == .downloading)
    }
}
