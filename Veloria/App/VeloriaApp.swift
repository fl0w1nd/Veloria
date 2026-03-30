import SwiftUI
import SwiftData

@main
struct VeloriaApp: App {
    private let modelContainer: ModelContainer
    @State private var downloadService: DownloadService

    init() {
        do {
            let schema = Schema([
                DownloadItem.self,
                DownloadCategory.self,
                AppSettings.self,
            ])
            let config = ModelConfiguration(
                "Veloria",
                schema: schema
            )
            let container = try ModelContainer(
                for: schema,
                configurations: [config]
            )
            modelContainer = container

            let processManager = Aria2ProcessManager()
            let rpcClient = Aria2RPCClient(secret: "")
            downloadService = DownloadService(
                rpcClient: rpcClient,
                processManager: processManager,
                modelContext: container.mainContext
            )
        } catch {
            fatalError("Failed to initialize SwiftData: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(downloadService)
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
                        name: .addURLRequested, object: nil
                    )
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button(String(localized: "批量添加…")) {
                    NotificationCenter.default.post(
                        name: .batchAddRequested, object: nil
                    )
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
                .modelContainer(modelContainer)
        }

        MenuBarExtra {
            MenuBarView()
                .modelContainer(modelContainer)
                .environment(downloadService)
        } label: {
            Label(
                String(localized: "Veloria"),
                systemImage: "arrow.down.circle.fill"
            )
        }
        .menuBarExtraStyle(.window)
    }

    @MainActor
    private func bootstrapServices() async {
        NotificationService.requestPermission()

        let context = modelContainer.mainContext
        try? CategoryManager.seedDefaultCategories(in: context)

        let processManager = downloadService.processManager
        let secret = await processManager.secret
        let rpcClient = Aria2RPCClient(secret: secret)

        downloadService.reconfigure(rpcClient: rpcClient)
        await downloadService.start()
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let addURLRequested = Notification.Name("com.veloria.addURLRequested")
    static let batchAddRequested = Notification.Name("com.veloria.batchAddRequested")
}
