import SwiftUI
import SwiftData

/// Advanced settings: aria2 configuration, proxy, user agent.
struct AdvancedSettingsTab: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(DownloadService.self) private var downloadService
    @State private var settings: AppSettings?
    @State private var showRestartHint = false

    var body: some View {
        Form {
            if let settings {
                Section("aria2") {
                    HStack {
                        Text(String(localized: "RPC 端口"))
                        Spacer()
                        TextField(
                            "6800",
                            value: bindable(settings, \.rpcPort),
                            format: .number
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .multilineTextAlignment(.trailing)
                        .onChange(of: settings.rpcPort) { showRestartHint = true }
                    }
                    if showRestartHint {
                        Label(
                            String(localized: "RPC 端口变更需要重启应用后生效"),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                }

                Section(String(localized: "网络")) {
                    HStack {
                        Text(String(localized: "代理服务器"))
                        Spacer()
                        TextField(
                            String(localized: "无"),
                            text: proxyBinding(settings)
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                        .onSubmit {
                            Task {
                                await downloadService.applySettingsChange([
                                    "all-proxy": settings.proxyURL ?? ""
                                ])
                            }
                        }
                    }

                    HStack {
                        Text("User-Agent")
                        Spacer()
                        TextField(
                            "Veloria/1.0",
                            text: bindable(settings, \.userAgent)
                        )
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                        .onSubmit {
                            Task {
                                await downloadService.applySettingsChange([
                                    "user-agent": settings.userAgent
                                ])
                            }
                        }
                    }
                }

                Section {
                    Button(String(localized: "重置所有设置"), role: .destructive) {
                        resetSettings(settings)
                    }
                }
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .task { settings = try? AppSettings.current(in: modelContext) }
    }

    private func resetSettings(_ settings: AppSettings) {
        let defaults = AppSettings()
        settings.defaultSaveDirectory = defaults.defaultSaveDirectory
        settings.launchAtLogin = defaults.launchAtLogin
        settings.showNotificationOnComplete = defaults.showNotificationOnComplete
        settings.playSoundOnComplete = defaults.playSoundOnComplete
        settings.maxConcurrentDownloads = defaults.maxConcurrentDownloads
        settings.defaultConnectionCount = defaults.defaultConnectionCount
        settings.autoRetryCount = defaults.autoRetryCount
        settings.maxDownloadSpeed = defaults.maxDownloadSpeed
        settings.maxUploadSpeed = defaults.maxUploadSpeed
        settings.rpcPort = defaults.rpcPort
        settings.proxyURL = nil
        settings.userAgent = defaults.userAgent
    }

    private func proxyBinding(_ settings: AppSettings) -> Binding<String> {
        Binding(
            get: { settings.proxyURL ?? "" },
            set: { settings.proxyURL = $0.isEmpty ? nil : $0 }
        )
    }

    private func bindable<T>(_ settings: AppSettings, _ keyPath: ReferenceWritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { settings[keyPath: keyPath] = $0 }
        )
    }
}
