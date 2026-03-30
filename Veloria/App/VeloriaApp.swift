import SwiftUI
import SwiftData

@main
struct VeloriaApp: App {
    private let modelContainer: ModelContainer
    @State private var downloadService: DownloadService?

    init() {
        do {
            let schema = Schema([
                DownloadItem.self,
                DownloadCategory.self,
            ])
            let config = ModelConfiguration(
                "Veloria",
                schema: schema
            )
            modelContainer = try ModelContainer(
                for: schema,
                configurations: [config]
            )
        } catch {
            fatalError("Failed to initialize SwiftData: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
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
            }
        }

        Settings {
            Text(String(localized: "设置（开发中）"))
                .frame(width: 300, height: 200)
                .scenePadding()
        }

        MenuBarExtra {
            MenuBarView()
                .modelContainer(modelContainer)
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
        let context = modelContainer.mainContext
        try? CategoryManager.seedDefaultCategories(in: context)

        let processManager = Aria2ProcessManager()
        let secret = await processManager.secret
        let rpcClient = Aria2RPCClient(secret: secret)

        let service = DownloadService(
            rpcClient: rpcClient,
            processManager: processManager,
            modelContext: context
        )
        downloadService = service
        await service.start()
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let addURLRequested = Notification.Name("com.veloria.addURLRequested")
}
