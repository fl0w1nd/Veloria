import Foundation
import SwiftData

/// Represents the current state of a download task.
@Model
final class DownloadItem {
    /// Unique identifier for this download
    @Attribute(.unique)
    var id: UUID

    /// Original download URL
    var url: String

    /// Display name for the file
    var fileName: String

    /// Total file size in bytes (nil if unknown)
    var totalBytes: Int64?

    /// Bytes downloaded so far
    var downloadedBytes: Int64

    /// Current download status
    var statusRawValue: String

    /// File category (auto-detected or user-assigned)
    var category: DownloadCategory?

    /// Directory where the file will be saved
    var saveDirectory: String

    /// Current download speed in bytes/sec (transient, not persisted meaningfully)
    var speed: Int64

    /// aria2 GID for tracking in the aria2 engine
    var aria2Gid: String?

    /// Number of connections/threads for this download
    var connectionCount: Int

    /// Number of retry attempts made
    var retryCount: Int

    /// Maximum allowed retries
    var maxRetries: Int

    /// When the download was created
    var createdAt: Date

    /// When the download completed (nil if not yet)
    var completedAt: Date?

    /// MIME type reported by server
    var mimeType: String?

    /// Domain extracted from URL
    var domain: String?

    /// Custom HTTP headers (JSON-encoded)
    var customHeaders: String?

    /// ID of the EngineProfile this task belongs to (for multi-instance support).
    var engineProfileID: UUID?

    /// The alias of the proxy used for this task (if any).
    var activeProxyAlias: String?

    /// The actual proxy URL used for this task.
    var activeProxyURL: String?

    /// Per-task minimum split size in MB, nil = follow global setting.
    var minSplitSize: Int?

    /// Per-task piece selection algorithm raw value, nil = follow global setting.
    var pieceSelectionAlgorithm: String?

    var status: DownloadStatus {
        get { DownloadStatus(rawValue: statusRawValue) ?? .pending }
        set { statusRawValue = newValue.rawValue }
    }

    var progress: Double {
        guard let total = totalBytes, total > 0 else { return 0 }
        return Double(downloadedBytes) / Double(total)
    }

    init(
        url: String,
        fileName: String,
        saveDirectory: String,
        totalBytes: Int64? = nil,
        connectionCount: Int = 8,
        maxRetries: Int = 3,
        mimeType: String? = nil,
        customHeaders: String? = nil,
        activeProxyAlias: String? = nil,
        activeProxyURL: String? = nil,
        minSplitSize: Int? = nil,
        pieceSelectionAlgorithm: String? = nil
    ) {
        self.id = UUID()
        self.url = url
        self.fileName = fileName
        self.saveDirectory = saveDirectory
        self.totalBytes = totalBytes
        self.downloadedBytes = 0
        self.statusRawValue = DownloadStatus.pending.rawValue
        self.speed = 0
        self.connectionCount = connectionCount
        self.retryCount = 0
        self.maxRetries = maxRetries
        self.createdAt = Date()
        self.mimeType = mimeType
        self.customHeaders = customHeaders
        self.activeProxyAlias = activeProxyAlias
        self.activeProxyURL = activeProxyURL
        self.minSplitSize = minSplitSize
        self.pieceSelectionAlgorithm = pieceSelectionAlgorithm
        self.domain = Self.extractDomain(from: url)
    }

    private static func extractDomain(from urlString: String) -> String? {
        URL(string: urlString)?.host()
    }
}

// MARK: - DownloadStatus

enum DownloadStatus: String, Codable, CaseIterable, Sendable {
    case pending
    case downloading
    case paused
    case completed
    case failed
    case queued

    var displayName: String {
        switch self {
        case .pending: String(localized: "等待中")
        case .downloading: String(localized: "下载中")
        case .paused: String(localized: "已暂停")
        case .completed: String(localized: "已完成")
        case .failed: String(localized: "失败")
        case .queued: String(localized: "排队中")
        }
    }

    var iconName: String {
        switch self {
        case .pending: "clock"
        case .downloading: "arrow.down.circle.fill"
        case .paused: "pause.circle.fill"
        case .completed: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .queued: "list.number"
        }
    }

    /// Whether the task is still in progress (not a terminal state).
    var isActive: Bool {
        switch self {
        case .downloading, .paused, .queued, .pending:
            true
        case .completed, .failed:
            false
        }
    }
}
