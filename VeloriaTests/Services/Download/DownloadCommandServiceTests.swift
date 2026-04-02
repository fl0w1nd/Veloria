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

    @Test("removeDownload deletes completed task via removeDownloadResult only")
    func removeCompletedDownloadUsesRemoveDownloadResult() async throws {
        let item = DownloadItem(
            url: "https://example.com/completed.zip",
            fileName: "completed.zip",
            saveDirectory: "/tmp"
        )
        item.aria2Gid = "gid-completed"
        item.status = .completed
        context.insert(item)
        try context.save()
        runtimeStore.register(TaskRuntimeState(from: item))

        try await service.removeDownload(id: item.id)

        #expect(mockClient.callLog.contains("removeDownloadResult"))
        #expect(mockClient.callLog.contains("forceRemove") == false)
        #expect(runtimeStore.task(for: item.id) == nil)
        #expect(try repository.fetchItem(id: item.id) == nil)
    }

    @Test("removeDownload force removes active task before deleting result")
    func removeActiveDownloadForceRemovesThenDeletesResult() async throws {
        let item = DownloadItem(
            url: "https://example.com/active.zip",
            fileName: "active.zip",
            saveDirectory: "/tmp"
        )
        item.aria2Gid = "gid-active"
        item.status = .downloading
        context.insert(item)
        try context.save()
        runtimeStore.register(TaskRuntimeState(from: item))

        try await service.removeDownload(id: item.id)

        #expect(mockClient.callLog == ["forceRemove", "removeDownloadResult"])
        #expect(runtimeStore.task(for: item.id) == nil)
        #expect(try repository.fetchItem(id: item.id) == nil)
    }

    @Test("removeDownload falls back to removeDownloadResult when active gid is already gone")
    func removeDownloadFallsBackWhenActiveGIDIsGone() async throws {
        let item = DownloadItem(
            url: "https://example.com/stale.zip",
            fileName: "stale.zip",
            saveDirectory: "/tmp"
        )
        item.aria2Gid = "gid-stale"
        item.status = .paused
        context.insert(item)
        try context.save()
        runtimeStore.register(TaskRuntimeState(from: item))

        mockClient.forceRemoveError = Aria2Error.rpcRequestFailed(
            code: 1,
            message: "Active Download not found for GID#gid-stale"
        )

        try await service.removeDownload(id: item.id)

        #expect(mockClient.callLog == ["forceRemove", "removeDownloadResult"])
        #expect(runtimeStore.task(for: item.id) == nil)
        #expect(try repository.fetchItem(id: item.id) == nil)
    }

    @Test("removeDownload treats missing stopped result as already deleted")
    func removeDownloadIgnoresMissingStoppedResult() async throws {
        let item = DownloadItem(
            url: "https://example.com/history.zip",
            fileName: "history.zip",
            saveDirectory: "/tmp"
        )
        item.aria2Gid = "gid-history"
        item.status = .failed
        context.insert(item)
        try context.save()
        runtimeStore.register(TaskRuntimeState(from: item))

        mockClient.removeDownloadResultError = Aria2Error.rpcRequestFailed(
            code: 1,
            message: "Download result not found for GID#gid-history"
        )

        try await service.removeDownload(id: item.id)

        #expect(mockClient.callLog == ["removeDownloadResult"])
        #expect(runtimeStore.task(for: item.id) == nil)
        #expect(try repository.fetchItem(id: item.id) == nil)
    }

    @Test("purgeHistory deletes completed and failed records only")
    func purgeHistoryDeletesCompletedAndFailedRecordsOnly() async throws {
        let completed = DownloadItem(
            url: "https://example.com/completed.zip",
            fileName: "completed.zip",
            saveDirectory: "/tmp"
        )
        completed.status = .completed

        let failed = DownloadItem(
            url: "https://example.com/failed.zip",
            fileName: "failed.zip",
            saveDirectory: "/tmp"
        )
        failed.status = .failed

        let active = DownloadItem(
            url: "https://example.com/active.zip",
            fileName: "active.zip",
            saveDirectory: "/tmp"
        )
        active.status = .downloading
        active.aria2Gid = "gid-active"

        context.insert(completed)
        context.insert(failed)
        context.insert(active)
        try context.save()

        runtimeStore.register(TaskRuntimeState(from: completed))
        runtimeStore.register(TaskRuntimeState(from: failed))
        runtimeStore.register(TaskRuntimeState(from: active))

        try await service.purgeHistory()

        #expect(mockClient.callLog == ["purgeDownloadResult"])
        #expect(runtimeStore.task(for: completed.id) == nil)
        #expect(runtimeStore.task(for: failed.id) == nil)
        #expect(runtimeStore.task(for: active.id) != nil)
        #expect(try repository.fetchItem(id: completed.id) == nil)
        #expect(try repository.fetchItem(id: failed.id) == nil)
        #expect(try repository.fetchItem(id: active.id) != nil)
    }

    @Test("findExistingTask returns active task with same URL")
    func findExistingTaskReturnsActiveTask() {
        var task = TaskRuntimeState(from: DownloadItem(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp"
        ))
        task.status = .downloading
        runtimeStore.register(task)

        let found = service.findExistingTask(url: "https://example.com/file.zip")
        #expect(found?.id == task.id)
    }

    @Test("findExistingTask returns paused task with same URL")
    func findExistingTaskReturnsPausedTask() {
        var task = TaskRuntimeState(from: DownloadItem(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp"
        ))
        task.status = .paused
        runtimeStore.register(task)

        let found = service.findExistingTask(url: "https://example.com/file.zip")
        #expect(found?.id == task.id)
    }

    @Test("findExistingTask ignores completed tasks")
    func findExistingTaskIgnoresCompletedTasks() {
        var task = TaskRuntimeState(from: DownloadItem(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp"
        ))
        task.status = .completed
        runtimeStore.register(task)

        #expect(service.findExistingTask(url: "https://example.com/file.zip") == nil)
    }

    @Test("findExistingTask ignores failed tasks")
    func findExistingTaskIgnoresFailedTasks() {
        var task = TaskRuntimeState(from: DownloadItem(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp"
        ))
        task.status = .failed
        runtimeStore.register(task)

        #expect(service.findExistingTask(url: "https://example.com/file.zip") == nil)
    }

    @Test("findExistingTask returns nil for different URL")
    func findExistingTaskReturnsNilForDifferentURL() {
        var task = TaskRuntimeState(from: DownloadItem(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp"
        ))
        task.status = .downloading
        runtimeStore.register(task)

        #expect(service.findExistingTask(url: "https://other.com/file.zip") == nil)
    }
}
