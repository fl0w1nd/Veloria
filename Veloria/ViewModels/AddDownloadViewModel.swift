import Foundation
import SwiftData

/// ViewModel for the Add Download sheet.
@MainActor
@Observable
final class AddDownloadViewModel {
    var urlString = ""
    var fileName = ""
    var saveDirectory: String
    var connectionCount: Int
    var showAdvancedOptions = false
    var customHeadersText = ""
    var proxyConfigs: [ProxyConfig] = []
    var globalProxyID: UUID?
    var selectedProxyID: UUID?

    private(set) var isValidURL = false
    private(set) var isFetchingMetadata = false
    private(set) var fileSizeText: String?
    private(set) var mimeType: String?

    /// Whether the form is ready to submit.
    var canDownload: Bool {
        isValidURL && !fileName.isEmpty && !saveDirectory.isEmpty
    }

    init(settings: AppSettings? = nil) {
        if let settings {
            self.saveDirectory = settings.defaultSaveDirectory
            self.connectionCount = settings.defaultConnectionCount
            self.proxyConfigs = settings.proxyConfigs
            self.globalProxyID = settings.globalProxyID
            self.selectedProxyID = settings.globalProxyID
        } else {
            let downloads = FileManager.default.urls(
                for: .downloadsDirectory, in: .userDomainMask
            ).first?.path() ?? "~/Downloads"
            self.saveDirectory = downloads
            self.connectionCount = 8
        }
    }

    /// Check clipboard for a URL and auto-fill.
    func checkClipboard() {
        if let url = URLMetadataService.clipboardURL() {
            urlString = url
            onURLChanged()
        }
    }

    /// Called when the URL text changes.
    func onURLChanged() {
        isValidURL = URLMetadataService.isValidURL(urlString)
        fileSizeText = nil
        mimeType = nil

        if isValidURL {
            fileName = URLMetadataService.extractFileName(from: urlString)
            fetchMetadata()
        } else {
            fileName = ""
        }
    }

    /// Parse custom headers from multiline text into a dictionary.
    func parsedHeaders() -> [String: String]? {
        let lines = customHeadersText
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return nil }

        var headers: [String: String] = [:]
        for line in lines {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        return headers.isEmpty ? nil : headers
    }

    // MARK: - Private

    private func fetchMetadata() {
        let url = urlString
        isFetchingMetadata = true

        Task {
            defer { isFetchingMetadata = false }

            guard let metadata = await URLMetadataService.fetchMetadata(from: url) else {
                return
            }

            // Only update if URL hasn't changed while we were fetching
            guard self.urlString == url else { return }

            if !metadata.fileName.isEmpty, metadata.fileName != "download" {
                self.fileName = metadata.fileName
            }

            if let size = metadata.fileSize {
                self.fileSizeText = ByteCountFormatter.formatted(size)
            }

            self.mimeType = metadata.mimeType
        }
    }
}
