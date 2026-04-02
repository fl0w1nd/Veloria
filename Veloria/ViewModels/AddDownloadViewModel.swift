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
    var minSplitSize: Int
    var pieceSelectionAlgorithm: String
    var showAdvancedOptions = false
    var customHeadersText = ""
    var proxyConfigs: [ProxyConfig] = []
    var globalProxyID: UUID?
    var selectedProxyID: UUID?

    private(set) var isValidURL = false
    private(set) var isFetchingMetadata = false
    private(set) var fileSizeText: String?
    private(set) var mimeType: String?

    private let metadataFetcher: @Sendable (String) async -> URLMetadata?
    private let metadataDebounce: Duration
    private var metadataTask: Task<Void, Never>?
    private var metadataRequestID: UInt64 = 0

    /// Whether the form is ready to submit.
    var canDownload: Bool {
        isValidURL && !fileName.isEmpty && !saveDirectory.isEmpty
    }

    init(
        settings: AppSettings? = nil,
        metadataFetcher: @escaping @Sendable (String) async -> URLMetadata? = URLMetadataService.fetchMetadata,
        metadataDebounce: Duration = .milliseconds(350)
    ) {
        self.metadataFetcher = metadataFetcher
        self.metadataDebounce = metadataDebounce
        if let settings {
            self.saveDirectory = settings.defaultSaveDirectory
            self.connectionCount = settings.defaultConnectionCount
            self.minSplitSize = settings.minSplitSize
            self.pieceSelectionAlgorithm = settings.pieceSelectionAlgorithm
            self.proxyConfigs = settings.proxyConfigs
            self.globalProxyID = settings.globalProxyID
            self.selectedProxyID = settings.globalProxyID
        } else {
            let downloads = FileManager.default.urls(
                for: .downloadsDirectory, in: .userDomainMask
            ).first?.path() ?? "~/Downloads"
            self.saveDirectory = downloads
            self.connectionCount = 8
            self.minSplitSize = 4
            self.pieceSelectionAlgorithm = PieceSelectionAlgorithm.default.rawValue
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
            metadataTask?.cancel()
            metadataTask = nil
            isFetchingMetadata = false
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
        let debounce = metadataDebounce
        metadataTask?.cancel()
        metadataRequestID &+= 1
        let requestID = metadataRequestID
        isFetchingMetadata = true

        metadataTask = Task { [weak self, url, requestID] in
            do {
                try await Task.sleep(for: debounce)
            } catch {
                return
            }

            guard let self else { return }
            let metadata = await self.metadataFetcher(url)

            guard !Task.isCancelled, self.metadataRequestID == requestID else {
                return
            }

            self.isFetchingMetadata = false

            guard let metadata else { return }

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
