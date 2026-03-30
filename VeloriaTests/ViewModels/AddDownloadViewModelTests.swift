import Testing
import Foundation
@testable import Veloria

@Suite("AddDownloadViewModel")
@MainActor
struct AddDownloadViewModelTests {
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
}
