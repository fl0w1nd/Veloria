import SwiftUI
import SwiftData

@main
struct VeloriaApp: App {
    private let modelContainer: ModelContainer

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
        }
        .modelContainer(modelContainer)

        MenuBarExtra {
            MenuBarView()
                .modelContainer(modelContainer)
        } label: {
            Label(
                String(localized: "Veloria"),
                systemImage: "arrow.down.circle.fill"
            )
        }
    }
}
