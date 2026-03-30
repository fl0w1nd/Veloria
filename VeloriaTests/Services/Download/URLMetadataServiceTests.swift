import Testing
import Foundation
@testable import Veloria

@Suite("URLMetadataService")
struct URLMetadataServiceTests {
    @Test("extracts file name from simple URL")
    func extractSimple() {
        let name = URLMetadataService.extractFileName(from: "https://example.com/file.zip")
        #expect(name == "file.zip")
    }

    @Test("extracts file name from URL with query params")
    func extractWithQuery() {
        let name = URLMetadataService.extractFileName(from: "https://cdn.example.com/files/app-v2.dmg?token=abc")
        #expect(name == "app-v2.dmg")
    }

    @Test("decodes percent-encoded file name")
    func extractPercentEncoded() {
        let name = URLMetadataService.extractFileName(from: "https://example.com/%E6%96%87%E4%BB%B6.pdf")
        #expect(name == "文件.pdf")
    }

    @Test("returns default for URL without path")
    func extractNoPath() {
        let name = URLMetadataService.extractFileName(from: "https://example.com/")
        #expect(name == "download")
    }

    @Test("returns default for invalid URL")
    func extractInvalid() {
        let name = URLMetadataService.extractFileName(from: "not a url")
        #expect(name == "download")
    }

    @Test("validates HTTP URLs")
    func validateHTTP() {
        #expect(URLMetadataService.isValidURL("https://example.com/file.zip"))
        #expect(URLMetadataService.isValidURL("http://cdn.example.org/path/to/file"))
        #expect(URLMetadataService.isValidURL("ftp://files.example.com/pub/file.tar.gz"))
    }

    @Test("rejects invalid URLs")
    func validateInvalid() {
        #expect(!URLMetadataService.isValidURL(""))
        #expect(!URLMetadataService.isValidURL("not a url"))
        #expect(!URLMetadataService.isValidURL("file:///local/path"))
        #expect(!URLMetadataService.isValidURL("mailto:test@example.com"))
        #expect(!URLMetadataService.isValidURL("javascript:alert(1)"))
    }

    @Test("validates URL with complex path")
    func validateComplex() {
        #expect(URLMetadataService.isValidURL(
            "https://github.com/user/repo/releases/download/v1.0/app.dmg"
        ))
    }
}
