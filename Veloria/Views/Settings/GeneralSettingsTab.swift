import SwiftUI
import SwiftData
import ServiceManagement

/// General preferences: save directory, launch at login, notifications.
struct GeneralSettingsTab: View {
    @Environment(\.modelContext) private var modelContext
    @State private var settings: AppSettings?
    @State private var launchAtLoginEnabled = false

    var body: some View {
        Form {
            if let settings {
                Section(String(localized: "默认保存位置")) {
                    HStack {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(.blue)
                        Text(abbreviatedPath(settings.defaultSaveDirectory))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)

                        Spacer()

                        Button(String(localized: "选择…")) {
                            chooseDirectory(settings)
                        }
                    }
                }

                Section(String(localized: "启动")) {
                    Toggle(String(localized: "登录时自动启动"), isOn: $launchAtLoginEnabled)
                        .onChange(of: launchAtLoginEnabled) {
                            setLaunchAtLogin(launchAtLoginEnabled)
                            settings.launchAtLogin = launchAtLoginEnabled
                        }

                    Toggle(
                        String(localized: "在 Dock 中显示应用图标"),
                        isOn: bindable(settings, \.showDockIcon)
                    )
                    .onChange(of: settings.showDockIcon) { _, newValue in
                        NotificationCenter.default.post(
                            name: .dockIconVisibilityChanged,
                            object: nil,
                            userInfo: ["isVisible": newValue]
                        )
                    }

                    if !settings.showDockIcon {
                        Text(String(localized: "关闭 Dock 图标会在下次关闭主窗口后生效。"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(String(localized: "通知")) {
                    Toggle(
                        String(localized: "下载完成时发送通知"),
                        isOn: bindable(settings, \.showNotificationOnComplete)
                    )

                    Toggle(
                        String(localized: "下载完成时播放提示音"),
                        isOn: bindable(settings, \.playSoundOnComplete)
                    )
                }
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .task { loadSettings() }
    }

    private func loadSettings() {
        settings = try? AppSettings.current(in: modelContext)
        launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            #if DEBUG
            print("[Veloria] SMAppService error: \(error)")
            #endif
            launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
        }
    }

    private func chooseDirectory(_ settings: AppSettings) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "选择")

        if panel.runModal() == .OK, let url = panel.url {
            settings.defaultSaveDirectory = url.path()
        }
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private func bindable<T>(_ settings: AppSettings, _ keyPath: ReferenceWritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { settings[keyPath: keyPath] = $0 }
        )
    }
}
