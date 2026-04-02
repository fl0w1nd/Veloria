import SwiftUI
import SwiftData

/// Root Settings view with tab navigation and adaptive height.
struct SettingsView: View {
    @State private var selectedTab: SettingsTab = .general

    var body: some View {
        TabView(selection: $selectedTab) {
            GeneralSettingsTab()
                .tabItem {
                    Label(String(localized: "通用"), systemImage: "gearshape")
                }
                .tag(SettingsTab.general)

            DownloadsSettingsTab()
                .tabItem {
                    Label(String(localized: "下载"), systemImage: "arrow.down.circle")
                }
                .tag(SettingsTab.downloads)

            SpeedSettingsTab()
                .tabItem {
                    Label(String(localized: "速度"), systemImage: "gauge.with.needle")
                }
                .tag(SettingsTab.speed)

            AdvancedSettingsTab()
                .tabItem {
                    Label(String(localized: "高级"), systemImage: "wrench.and.screwdriver")
                }
                .tag(SettingsTab.advanced)

            ProxySettingsTab()
                .tabItem {
                    Label(String(localized: "代理"), systemImage: "network.badge.shield.half.filled")
                }
                .tag(SettingsTab.proxy)

            AboutSettingsTab()
                .tabItem {
                    Label(String(localized: "关于"), systemImage: "info.circle")
                }
                .tag(SettingsTab.about)
        }
        .frame(width: 520, height: selectedTab.preferredHeight)
        .animation(.spring(duration: 0.35, bounce: 0.15), value: selectedTab)
    }
}

// MARK: - Settings Tab Enum

private enum SettingsTab: Hashable {
    case general
    case downloads
    case speed
    case advanced
    case proxy
    case about

    var preferredHeight: CGFloat {
        switch self {
        case .general: 420
        case .downloads: 300
        case .speed: 460
        case .advanced: 300
        case .proxy: 420
        case .about: 340
        }
    }
}
