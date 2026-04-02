import AppKit
import SwiftUI
import SwiftData

@main
struct VeloriaApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycleController.self)
    private var appLifecycleController

    private let modelContainer: ModelContainer

    // New layered architecture:
    // RuntimeStore -> EngineSessionCoordinator -> DownloadCommandService -> UI
    @State private var runtimeStore: DownloadRuntimeStore
    @State private var coordinator: EngineSessionCoordinator
    @State private var commandService: DownloadCommandService
    @State private var flowViewModel: DownloadFlowViewModel

    init() {
        do {
            let schema = Schema([
                DownloadItem.self,
                DownloadCategory.self,
                AppSettings.self,
                EngineProfile.self,
            ])
            let modelConfig = ModelConfiguration(
                "Veloria",
                schema: schema
            )
            let container = try ModelContainer(
                for: schema,
                configurations: [modelConfig]
            )
            modelContainer = container

            let settings = try? AppSettings.current(in: container.mainContext)
            let secret = Self.generateRPCSecret()
            let port = settings?.rpcPort ?? 6800

            let aria2Config = Aria2Config(
                rpcPort: port,
                rpcSecret: secret,
                maxConcurrentDownloads: settings?.maxConcurrentDownloads ?? 5,
                maxConnectionPerServer: settings?.defaultConnectionCount ?? 16,
                maxDownloadSpeed: settings?.maxDownloadSpeed ?? 0,
                maxUploadSpeed: settings?.maxUploadSpeed ?? 0,
                proxy: {
                    if let id = settings?.globalProxyID, let proxy = settings?.proxyConfigs.first(where: { $0.id == id }) {
                        return proxy.url
                    }
                    return nil
                }(),
                userAgent: settings?.userAgent ?? "Veloria/1.0",
                sessionFilePath: Self.aria2SessionPath(),
                minSplitSize: settings?.minSplitSize ?? 4,
                pieceSelectionAlgorithm: settings?.pieceSelectionAlgorithm ?? PieceSelectionAlgorithm.default.rawValue
            )
            let processManager = Aria2ProcessManager(config: aria2Config)
            let rpcURL = URL(string: "http://localhost:\(port)/jsonrpc")!
            let rpcClient = Aria2RPCClient(rpcURL: rpcURL, secret: secret)

            let store = DownloadRuntimeStore()
            let repository = DownloadRepository(modelContext: container.mainContext)

            let coord = EngineSessionCoordinator(
                rpcClient: rpcClient,
                processManager: processManager,
                runtimeStore: store,
                repository: repository
            )

            let cmdService = DownloadCommandService(
                rpcClient: rpcClient,
                runtimeStore: store,
                repository: repository
            )

            // Wire auto-retry from coordinator to command service
            coord.onAutoRetryNeeded = { [weak cmdService] taskID, maxRetries in
                try? await cmdService?.retryDownload(
                    id: taskID,
                    effectiveMaxRetries: maxRetries
                )
            }

            runtimeStore = store
            coordinator = coord
            commandService = cmdService
            flowViewModel = DownloadFlowViewModel(
                rpcClient: rpcClient,
                runtimeStore: store
            )
        } catch {
            fatalError("Failed to initialize SwiftData: \(error)")
        }
    }

    var body: some Scene {
        Window(String(localized: "Veloria"), id: "main-window") {
            ContentView()
                .background(
                    MainWindowAccessor { window in
                        appLifecycleController.registerMainWindow(window)
                    }
                )
                .environment(runtimeStore)
                .environment(coordinator)
                .environment(commandService)
                .environment(flowViewModel)
                .task {
                    await bootstrapServices()
                }
        }
        .modelContainer(modelContainer)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 960, height: 640)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .newItem) {
                Button(String(localized: "添加链接…")) {
                    NotificationCenter.default.post(
                        .addDownloadSheetRequest(mode: .link)
                    )
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button(String(localized: "批量添加…")) {
                    NotificationCenter.default.post(
                        .addDownloadSheetRequest(mode: .batch)
                    )
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandGroup(after: .toolbar) {
                Button(String(localized: "切换动态流面板")) {
                    NotificationCenter.default.post(
                        name: .toggleFlowPanel, object: nil
                    )
                }
                .keyboardShortcut("j", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .modelContainer(modelContainer)
                .environment(coordinator)
        }

        MenuBarExtra {
            MenuBarView(appLifecycleController: appLifecycleController)
                .environment(runtimeStore)
        } label: {
            Label {
                Text(String(localized: "Veloria"))
            } icon: {
                if let menuBarIcon {
                    Image(nsImage: menuBarIcon)
                }
            }
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarIcon: NSImage? {
        guard let image = NSImage(named: "MenubarIcon") else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    @MainActor
    private func bootstrapServices() async {
        appLifecycleController.configure(
            runtimeStore: runtimeStore,
            coordinator: coordinator,
            commandService: commandService
        )
        NotificationService.requestPermission()
        try? coordinator.repository.seedDefaultCategories()
        await coordinator.start()
    }

    private static func generateRPCSecret() -> String {
        let bytes = (0..<16).map { _ in UInt8.random(in: 0...255) }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func aria2SessionPath() -> String {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first!.appendingPathComponent("Veloria")
        try? FileManager.default.createDirectory(
            at: appSupport, withIntermediateDirectories: true
        )
        return appSupport.appendingPathComponent("aria2.session").path
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let addDownloadSheetRequested = Notification.Name("com.veloria.addDownloadSheetRequested")
    static let toggleFlowPanel = Notification.Name("com.veloria.toggleFlowPanel")
    static let dockIconVisibilityChanged = Notification.Name("com.veloria.dockIconVisibilityChanged")
}

/// Selectable modes inside the unified add-download sheet.
enum AddDownloadSheetMode: String, CaseIterable, Identifiable, Sendable {
    case link
    case batch
    case torrent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .link:
            String(localized: "链接下载")
        case .batch:
            String(localized: "批量添加")
        case .torrent:
            String(localized: "BT 下载")
        }
    }

    var systemImage: String {
        switch self {
        case .link:
            "link"
        case .batch:
            "list.bullet.rectangle"
        case .torrent:
            "waveform.badge.magnifyingglass"
        }
    }

    /// Modes currently available in the UI. Future download types plug in here.
    static var supportedModes: [AddDownloadSheetMode] {
        [.link, .batch]
    }
}

extension Notification {
    static func addDownloadSheetRequest(mode: AddDownloadSheetMode) -> Notification {
        Notification(name: .addDownloadSheetRequested, object: mode.rawValue)
    }

    var addDownloadSheetMode: AddDownloadSheetMode? {
        guard let rawValue = object as? String else { return nil }
        return AddDownloadSheetMode(rawValue: rawValue)
    }
}
