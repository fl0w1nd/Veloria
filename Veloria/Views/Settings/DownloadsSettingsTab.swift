import SwiftUI
import SwiftData

/// Download preferences: concurrency, connections, retries.
struct DownloadsSettingsTab: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(EngineSessionCoordinator.self) private var coordinator
    @State private var settings: AppSettings?

    var body: some View {
        Form {
            if let settings {
                Section(String(localized: "并发")) {
                    HStack {
                        Text(String(localized: "最大同时下载数"))
                        Spacer()
                        Picker("", selection: bindable(settings, \.maxConcurrentDownloads)) {
                            ForEach([1, 2, 3, 5, 8, 10], id: \.self) { n in
                                Text("\(n)").tag(n)
                            }
                        }
                        .frame(width: 80)
                        .onChange(of: settings.maxConcurrentDownloads) {
                            Task {
                                await coordinator.applySettingsChange([
                                    "max-concurrent-downloads": String(settings.maxConcurrentDownloads)
                                ])
                            }
                        }
                    }

                    HStack {
                        Text(String(localized: "每个下载默认连接数"))
                        Spacer()
                        Picker("", selection: bindable(settings, \.defaultConnectionCount)) {
                            ForEach([1, 2, 4, 8, 16, 32], id: \.self) { n in
                                Text("\(n)").tag(n)
                            }
                        }
                        .frame(width: 80)
                    }
                }

                Section(String(localized: "重试")) {
                    HStack {
                        Text(String(localized: "失败自动重试次数"))
                        Spacer()
                        Picker("", selection: bindable(settings, \.autoRetryCount)) {
                            ForEach([0, 1, 2, 3, 5, 10], id: \.self) { n in
                                Text("\(n)").tag(n)
                            }
                        }
                        .frame(width: 80)
                    }
                }
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .task { settings = try? AppSettings.current(in: modelContext) }
    }

    private func bindable<T>(_ settings: AppSettings, _ keyPath: ReferenceWritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { settings[keyPath: keyPath] = $0 }
        )
    }
}
