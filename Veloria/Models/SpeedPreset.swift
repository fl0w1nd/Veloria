import Foundation

/// Represents a user-defined speed limit preset.
struct SpeedPreset: Codable, Hashable, Identifiable, Sendable {
    /// Unique identifier for this preset.
    var id: UUID

    /// User-defined display name for this preset.
    var name: String

    /// Max download speed in bytes/sec. 0 = unlimited.
    var maxDownloadSpeed: Int64

    /// Max upload speed in bytes/sec. 0 = unlimited.
    var maxUploadSpeed: Int64

    init(
        id: UUID = UUID(),
        name: String,
        maxDownloadSpeed: Int64 = 0,
        maxUploadSpeed: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.maxDownloadSpeed = maxDownloadSpeed
        self.maxUploadSpeed = maxUploadSpeed
    }
}
