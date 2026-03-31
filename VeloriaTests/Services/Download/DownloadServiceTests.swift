import Testing
import Foundation
import SwiftData
@testable import Veloria

@Suite("DownloadService")
@MainActor
struct DownloadServiceTests {
    private let container: ModelContainer
    private let context: ModelContext
    private let mockClient: MockAria2RPCClient
    private let service: DownloadService

    init() throws {
        let schema = Schema([DownloadItem.self, DownloadCategory.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [config])
        context = container.mainContext
        mockClient = MockAria2RPCClient()

        let manager = Aria2ProcessManager(rpcPort: 9999, rpcSecret: "test")
        service = DownloadService(
            rpcClient: mockClient,
            processManager: manager,
            modelContext: context
        )
    }

    @Test("addDownload creates item with GID and correct status")
    func addDownload() async throws {
        mockClient.addUriResult = "gid-abc-123"

        let item = try await service.addDownload(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp"
        )

        #expect(item.aria2Gid == "gid-abc-123")
        #expect(item.status == .downloading)
        #expect(item.fileName == "file.zip")
        #expect(mockClient.callLog.contains("addUri"))
    }

    @Test("pauseDownload calls RPC and updates status")
    func pauseDownload() async throws {
        let item = DownloadItem(
            url: "https://example.com/f.zip",
            fileName: "f.zip",
            saveDirectory: "/tmp"
        )
        item.aria2Gid = "gid-pause-test"
        item.status = .downloading
        context.insert(item)
        try context.save()

        try await service.pauseDownload(item)

        #expect(item.status == .paused)
        #expect(mockClient.callLog.contains("pause"))
    }

    @Test("resumeDownload calls RPC and updates status")
    func resumeDownload() async throws {
        let item = DownloadItem(
            url: "https://example.com/f.zip",
            fileName: "f.zip",
            saveDirectory: "/tmp"
        )
        item.aria2Gid = "gid-resume-test"
        item.status = .paused
        context.insert(item)
        try context.save()

        try await service.resumeDownload(item)

        #expect(item.status == .downloading)
        #expect(mockClient.callLog.contains("unpause"))
    }

    @Test("removeDownload deletes from context and calls RPC")
    func removeDownload() async throws {
        let item = DownloadItem(
            url: "https://example.com/f.zip",
            fileName: "f.zip",
            saveDirectory: "/tmp"
        )
        item.aria2Gid = "gid-remove-test"
        context.insert(item)
        try context.save()

        try await service.removeDownload(item)

        let descriptor = FetchDescriptor<DownloadItem>()
        let remaining = try context.fetch(descriptor)
        #expect(remaining.isEmpty)
        #expect(mockClient.callLog.contains("forceRemove"))
    }

    @Test("retryDownload increments retry count and gets new GID")
    func retryDownload() async throws {
        mockClient.addUriResult = "gid-retry-new"

        let item = DownloadItem(
            url: "https://example.com/f.zip",
            fileName: "f.zip",
            saveDirectory: "/tmp"
        )
        item.status = .failed
        item.retryCount = 0
        item.aria2Gid = "gid-old"
        context.insert(item)
        try context.save()

        try await service.retryDownload(item)

        #expect(item.status == .downloading)
        #expect(item.aria2Gid == "gid-retry-new")
        #expect(item.retryCount == 1)
    }

    @Test("applySettingsChange sends correct options to aria2")
    func settingsChange() async throws {
        await service.applySettingsChange(["max-overall-download-limit": "1048576"])
        #expect(mockClient.changedOptions["max-overall-download-limit"] == "1048576")
    }

    @Test("mergedCompletedBytes keeps paused progress when aria2 reports zero")
    func mergedCompletedBytesKeepsPausedProgress() {
        #expect(service.mergedCompletedBytes(current: 123, remote: 0, status: .paused) == 123)
        #expect(service.mergedCompletedBytes(current: 123, remote: 0, status: .downloading) == 0)
        #expect(service.mergedCompletedBytes(current: 123, remote: 456, status: .paused) == 456)
    }
}
