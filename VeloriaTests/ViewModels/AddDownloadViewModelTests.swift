import Testing
import Foundation
@testable import Veloria

@Suite("AddDownloadViewModel")
@MainActor
struct AddDownloadViewModelTests {
    actor MetadataFetcherProbe {
        private(set) var callCount = 0
        private var continuations: [CheckedContinuation<URLMetadata?, Never>] = []

        func fetch(_ url: String) async -> URLMetadata? {
            callCount += 1
            return await withCheckedContinuation { continuation in
                continuations.append(continuation)
            }
        }

        func recordedCallCount() -> Int {
            callCount
        }

        func resolveNext(with metadata: URLMetadata?) {
            guard !continuations.isEmpty else { return }
            let continuation = continuations.removeFirst()
            continuation.resume(returning: metadata)
        }
    }

    @Test("initial state has empty URL and default save directory")
    func initialState() {
        let vm = AddDownloadViewModel()
        #expect(vm.urlString.isEmpty)
        #expect(vm.fileName.isEmpty)
        #expect(!vm.saveDirectory.isEmpty)
        #expect(!vm.canDownload)
        #expect(vm.connectionCount == 8)
    }

    @Test("validates and extracts filename on URL change")
    func urlChanged() {
        let vm = AddDownloadViewModel()
        vm.urlString = "https://example.com/test-file.zip"
        vm.onURLChanged()

        #expect(vm.isValidURL)
        #expect(vm.fileName == "test-file.zip")
        #expect(vm.canDownload)
    }

    @Test("invalid URL clears filename and blocks download")
    func invalidURL() {
        let vm = AddDownloadViewModel()
        vm.urlString = "not-a-url"
        vm.onURLChanged()

        #expect(!vm.isValidURL)
        #expect(vm.fileName.isEmpty)
        #expect(!vm.canDownload)
    }

    @Test("parses custom headers correctly")
    func parseHeaders() {
        let vm = AddDownloadViewModel()
        vm.customHeadersText = """
        Authorization: Bearer token123
        Accept: application/json
        """

        let headers = vm.parsedHeaders()
        #expect(headers?["Authorization"] == "Bearer token123")
        #expect(headers?["Accept"] == "application/json")
    }

    @Test("empty headers text returns nil")
    func parseEmptyHeaders() {
        let vm = AddDownloadViewModel()
        vm.customHeadersText = ""
        #expect(vm.parsedHeaders() == nil)
    }

    @Test("canDownload requires all fields")
    func canDownloadValidation() {
        let vm = AddDownloadViewModel()

        vm.urlString = "https://example.com/file.zip"
        vm.onURLChanged()
        #expect(vm.canDownload)

        vm.fileName = ""
        #expect(!vm.canDownload)

        vm.fileName = "file.zip"
        vm.saveDirectory = ""
        #expect(!vm.canDownload)
    }

    @Test("metadata debounce delays fetch until typing settles")
    func metadataDebounceDelaysFetch() async throws {
        let probe = MetadataFetcherProbe()
        let vm = AddDownloadViewModel(
            metadataFetcher: { await probe.fetch($0) },
            metadataDebounce: .milliseconds(80)
        )

        vm.urlString = "https://example.com/file.zip"
        vm.onURLChanged()

        try await Task.sleep(for: .milliseconds(20))
        #expect(await probe.recordedCallCount() == 0)

        try await Task.sleep(for: .milliseconds(80))
        #expect(await probe.recordedCallCount() == 1)
        await probe.resolveNext(with: nil)
    }

    @Test("stale metadata request does not clear loading for newer request")
    func staleMetadataRequestDoesNotClearLoading() async throws {
        let probe = MetadataFetcherProbe()
        let vm = AddDownloadViewModel(
            metadataFetcher: { await probe.fetch($0) },
            metadataDebounce: .zero
        )

        vm.urlString = "https://example.com/first.zip"
        vm.onURLChanged()
        try await Task.sleep(for: .milliseconds(10))
        #expect(vm.isFetchingMetadata)

        vm.urlString = "https://example.com/second.zip"
        vm.onURLChanged()
        try await Task.sleep(for: .milliseconds(10))
        #expect(vm.isFetchingMetadata)

        await probe.resolveNext(with: URLMetadata(
            fileName: "first.zip",
            fileSize: 100,
            mimeType: "application/zip",
            supportsResume: true
        ))
        try await Task.sleep(for: .milliseconds(10))
        #expect(vm.isFetchingMetadata)

        await probe.resolveNext(with: URLMetadata(
            fileName: "second.zip",
            fileSize: 200,
            mimeType: "application/zip",
            supportsResume: true
        ))
        try await Task.sleep(for: .milliseconds(10))

        #expect(!vm.isFetchingMetadata)
        #expect(vm.fileName == "second.zip")
    }
}
