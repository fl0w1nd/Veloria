import Testing
import Foundation
@testable import Veloria

@Suite("DownloadItem")
struct DownloadItemTests {
    @Test("initializes with correct defaults")
    func initialization() {
        let item = DownloadItem(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp"
        )

        #expect(item.url == "https://example.com/file.zip")
        #expect(item.fileName == "file.zip")
        #expect(item.saveDirectory == "/tmp")
        #expect(item.downloadedBytes == 0)
        #expect(item.status == .pending)
        #expect(item.speed == 0)
        #expect(item.retryCount == 0)
        #expect(item.maxRetries == 3)
        #expect(item.connectionCount == 8)
        #expect(item.domain == "example.com")
        #expect(item.aria2Gid == nil)
        #expect(item.completedAt == nil)
    }

    @Test("calculates progress correctly")
    func progress() {
        let item = DownloadItem(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp",
            totalBytes: 1000
        )
        item.downloadedBytes = 500

        #expect(item.progress == 0.5)
    }

    @Test("returns zero progress when total is unknown")
    func progressUnknownTotal() {
        let item = DownloadItem(
            url: "https://example.com/file.zip",
            fileName: "file.zip",
            saveDirectory: "/tmp"
        )
        item.downloadedBytes = 500

        #expect(item.progress == 0.0)
    }

    @Test("extracts domain from URL")
    func domainExtraction() {
        let item = DownloadItem(
            url: "https://cdn.example.org/path/to/file.dmg",
            fileName: "file.dmg",
            saveDirectory: "/tmp"
        )

        #expect(item.domain == "cdn.example.org")
    }

    @Test("status round-trips via rawValue")
    func statusRoundTrip() {
        let item = DownloadItem(
            url: "https://example.com/f.zip",
            fileName: "f.zip",
            saveDirectory: "/tmp"
        )

        for status in DownloadStatus.allCases {
            item.status = status
            #expect(item.status == status)
            #expect(item.statusRawValue == status.rawValue)
        }
    }
}
