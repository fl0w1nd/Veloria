import Foundation
import SwiftData

/// Singleton model storing all application preferences.
@Model
final class AppSettings {
    /// Shared decimal megabyte factor for user-configured speed limits.
    static let speedDisplayMegabyteFactor: Double = 1_000_000

    // MARK: - General

    /// Default directory to save downloads.
    var defaultSaveDirectory: String

    /// Whether the app should launch at system login.
    var launchAtLogin: Bool = false

    /// Whether the app should appear in the Dock.
    var showDockIcon: Bool = true

    /// Show macOS notification when a download completes.
    var showNotificationOnComplete: Bool = true

    /// Play sound when download completes.
    var playSoundOnComplete: Bool = true

    // MARK: - Downloads

    /// Maximum number of concurrent downloads (aria2 --max-concurrent-downloads).
    var maxConcurrentDownloads: Int = 5

    /// Default number of connections per download (aria2 --split).
    var defaultConnectionCount: Int = 8

    /// Number of automatic retry attempts on failure.
    var autoRetryCount: Int = 3

    // MARK: - Speed

    /// Global max download speed in bytes/sec. 0 = unlimited.
    var maxDownloadSpeed: Int64 = 0

    /// Global max upload speed in bytes/sec. 0 = unlimited.
    var maxUploadSpeed: Int64 = 0

    /// User-defined speed limit presets.
    var speedPresets: [SpeedPreset] = []

    /// ID of the currently active speed preset, or nil for custom values.
    var activeSpeedPresetID: UUID? = nil

    // MARK: - Cumulative Statistics

    /// Total bytes downloaded across all app sessions.
    var cumulativeDownloadedBytes: Int64 = 0

    /// Total bytes uploaded across all app sessions.
    var cumulativeUploadedBytes: Int64 = 0

    // MARK: - Advanced / aria2

    /// aria2 RPC port.
    var rpcPort: Int = 6800

    /// Configured proxy profiles.
    var proxyConfigs: [ProxyConfig] = []

    /// ID of the currently selected global proxy.
    var globalProxyID: UUID? = nil

    /// User-Agent string for downloads.
    var userAgent: String = "Veloria/1.0"

    init() {
        let downloads = FileManager.default.urls(
            for: .downloadsDirectory, in: .userDomainMask
        ).first?.path() ?? NSHomeDirectory() + "/Downloads"

        self.defaultSaveDirectory = downloads
    }

    /// Fetch or create the singleton settings instance.
    @MainActor
    static func current(in context: ModelContext) throws -> AppSettings {
        let descriptor = FetchDescriptor<AppSettings>()
        if let existing = try context.fetch(descriptor).first {
            return existing
        }
        let settings = AppSettings()
        context.insert(settings)
        try context.save()
        return settings
    }

    /// Format a speed value for display.
    @MainActor
    static func formatSpeed(_ bytesPerSec: Int64) -> String {
        if bytesPerSec == 0 {
            return String(localized: "无限制")
        }
        let mbPerSec = Double(bytesPerSec) / speedDisplayMegabyteFactor
        return String(format: "%.1f MB/s", mbPerSec)
    }
}
