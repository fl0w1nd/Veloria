import Foundation
import SwiftData

/// Singleton model storing all application preferences.
@Model
final class AppSettings {
    // MARK: - General

    /// Default directory to save downloads.
    var defaultSaveDirectory: String

    /// Whether the app should launch at system login.
    var launchAtLogin: Bool

    /// Show macOS notification when a download completes.
    var showNotificationOnComplete: Bool

    /// Play sound when download completes.
    var playSoundOnComplete: Bool

    // MARK: - Downloads

    /// Maximum number of concurrent downloads (aria2 --max-concurrent-downloads).
    var maxConcurrentDownloads: Int

    /// Default number of connections per download (aria2 --split).
    var defaultConnectionCount: Int

    /// Number of automatic retry attempts on failure.
    var autoRetryCount: Int

    // MARK: - Speed

    /// Global max download speed in bytes/sec. 0 = unlimited.
    var maxDownloadSpeed: Int64

    /// Global max upload speed in bytes/sec. 0 = unlimited.
    var maxUploadSpeed: Int64

    // MARK: - Advanced / aria2

    /// aria2 RPC port.
    var rpcPort: Int

    /// Configured proxy profiles.
    var proxyConfigs: [ProxyConfig]

    /// ID of the currently selected global proxy.
    var globalProxyID: UUID?

    /// User-Agent string for downloads.
    var userAgent: String

    init() {
        let downloads = FileManager.default.urls(
            for: .downloadsDirectory, in: .userDomainMask
        ).first?.path() ?? NSHomeDirectory() + "/Downloads"

        self.defaultSaveDirectory = downloads
        self.launchAtLogin = false
        self.showNotificationOnComplete = true
        self.playSoundOnComplete = true
        self.maxConcurrentDownloads = 5
        self.defaultConnectionCount = 8
        self.autoRetryCount = 3
        self.maxDownloadSpeed = 0
        self.maxUploadSpeed = 0
        self.rpcPort = 6800
        self.userAgent = "Veloria/1.0"
        self.proxyConfigs = []
        self.globalProxyID = nil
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
        return ByteCountFormatter.formattedSpeed(bytesPerSec)
    }
}
