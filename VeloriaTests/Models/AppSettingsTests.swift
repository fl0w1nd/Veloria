import Testing
import Foundation
import SwiftData
@testable import Veloria

@Suite("AppSettings")
@MainActor
struct AppSettingsTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        let schema = Schema([AppSettings.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)
    }

    @Test("default values are sensible")
    func defaults() {
        let settings = AppSettings()
        #expect(settings.maxConcurrentDownloads == 5)
        #expect(settings.defaultConnectionCount == 8)
        #expect(settings.autoRetryCount == 3)
        #expect(settings.maxDownloadSpeed == 0)
        #expect(settings.maxUploadSpeed == 0)
        #expect(!settings.launchAtLogin)
        #expect(settings.showDockIcon)
        #expect(settings.showNotificationOnComplete)
        #expect(!settings.defaultSaveDirectory.isEmpty)
        #expect(settings.rpcPort == 6800)
    }

    @Test("can persist and retrieve settings")
    func persistence() throws {
        let settings = AppSettings()
        let proxy = ProxyConfig(alias: "Test Proxy", url: "http://127.0.0.1:7890")
        settings.maxConcurrentDownloads = 3
        settings.defaultConnectionCount = 16
        settings.maxDownloadSpeed = 1_000_000
        settings.launchAtLogin = true
        settings.showDockIcon = false
        settings.proxyConfigs = [proxy]
        settings.globalProxyID = proxy.id

        context.insert(settings)
        try context.save()

        let descriptor = FetchDescriptor<AppSettings>()
        let fetched = try context.fetch(descriptor)
        #expect(fetched.count == 1)

        let s = fetched[0]
        #expect(s.maxConcurrentDownloads == 3)
        #expect(s.defaultConnectionCount == 16)
        #expect(s.maxDownloadSpeed == 1_000_000)
        #expect(s.launchAtLogin)
        #expect(!s.showDockIcon)
        #expect(s.globalProxyID == proxy.id)
        #expect(s.proxyConfigs.first?.url == "http://127.0.0.1:7890")
    }

    @Test("singleton getter creates settings if none exist")
    func singletonCreation() throws {
        let settings = try AppSettings.current(in: context)
        #expect(settings.maxConcurrentDownloads == 5)

        let descriptor = FetchDescriptor<AppSettings>()
        let count = try context.fetchCount(descriptor)
        #expect(count == 1)
    }

    @Test("singleton getter returns existing settings")
    func singletonReuse() throws {
        let first = try AppSettings.current(in: context)
        first.maxConcurrentDownloads = 10
        try context.save()

        let second = try AppSettings.current(in: context)
        #expect(second.maxConcurrentDownloads == 10)
    }

    @Test("speed limit display formatting")
    func speedFormatting() {
        #expect(AppSettings.formatSpeed(0) == "无限制")
        #expect(AppSettings.formatSpeed(1_000_000) == "1.0 MB/s")
        #expect(AppSettings.formatSpeed(10 * 1_000_000) == "10.0 MB/s")
    }

    @Test("add download sheet modes leave room for future types")
    func addDownloadSheetModes() {
        #expect(AddDownloadSheetMode.supportedModes == [.link, .batch])
        #expect(AddDownloadSheetMode.allCases.contains(.torrent))
    }

    @Test("add download sheet notification keeps selected mode")
    func addDownloadSheetNotification() {
        let notification = Notification.addDownloadSheetRequest(mode: .batch)

        #expect(notification.name == .addDownloadSheetRequested)
        #expect(notification.addDownloadSheetMode == .batch)
    }
}
