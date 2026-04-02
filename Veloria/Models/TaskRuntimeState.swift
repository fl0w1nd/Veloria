import Foundation

/// In-memory representation of a download task's current state.
/// This is the UI-facing model that replaces direct `DownloadItem` reads
/// for real-time display. It merges persisted record data with live
/// aria2 poll data into a single, stable snapshot.
struct TaskRuntimeState: Identifiable, Sendable {
    let id: UUID
    var url: String
    var fileName: String
    var saveDirectory: String
    var status: DownloadStatus
    var totalBytes: Int64?
    var downloadedBytes: Int64
    var speed: Int64
    var aria2Gid: String?
    var categoryID: UUID?
    var categoryName: String?
    var connectionCount: Int
    var retryCount: Int
    var maxRetries: Int
    var createdAt: Date
    var completedAt: Date?
    var mimeType: String?
    var domain: String?
    var customHeaders: String?
    var engineProfileID: UUID?
    var activeProxyAlias: String?
    var activeProxyURL: String?
    var minSplitSize: Int?
    var pieceSelectionAlgorithm: String?

    var progress: Double {
        guard let total = totalBytes, total > 0 else { return 0 }
        return Double(downloadedBytes) / Double(total)
    }

    var filePath: String {
        (saveDirectory as NSString).appendingPathComponent(fileName)
    }
}

// MARK: - DownloadItem Bridging

extension TaskRuntimeState {
    /// Create runtime state from a persisted record (startup hydration).
    init(from item: DownloadItem) {
        self.id = item.id
        self.url = item.url
        self.fileName = item.fileName
        self.saveDirectory = item.saveDirectory
        self.status = item.status
        self.totalBytes = item.totalBytes
        self.downloadedBytes = item.downloadedBytes
        self.speed = item.speed
        self.aria2Gid = item.aria2Gid
        self.categoryID = item.category?.id
        self.categoryName = item.category?.name
        self.connectionCount = item.connectionCount
        self.retryCount = item.retryCount
        self.maxRetries = item.maxRetries
        self.createdAt = item.createdAt
        self.completedAt = item.completedAt
        self.mimeType = item.mimeType
        self.domain = item.domain
        self.customHeaders = item.customHeaders
        self.engineProfileID = item.engineProfileID
        self.activeProxyAlias = item.activeProxyAlias
        self.activeProxyURL = item.activeProxyURL
        self.minSplitSize = item.minSplitSize
        self.pieceSelectionAlgorithm = item.pieceSelectionAlgorithm
    }
}
