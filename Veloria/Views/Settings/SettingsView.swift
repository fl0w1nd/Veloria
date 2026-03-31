import SwiftUI
import SwiftData

/// Root Settings view with tab navigation.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem {
                    Label(String(localized: "通用"), systemImage: "gearshape")
                }

            DownloadsSettingsTab()
                .tabItem {
                    Label(String(localized: "下载"), systemImage: "arrow.down.circle")
                }

            SpeedSettingsTab()
                .tabItem {
                    Label(String(localized: "速度"), systemImage: "gauge.with.needle")
                }

            AdvancedSettingsTab()
                .tabItem {
                    Label(String(localized: "高级"), systemImage: "wrench.and.screwdriver")
                }

            ProxySettingsTab()
                .tabItem {
                    Label(String(localized: "代理"), systemImage: "network.badge.shield.half.filled")
                }

            AboutSettingsTab()
                .tabItem {
                    Label(String(localized: "关于"), systemImage: "info.circle")
                }
        }
        .frame(width: 520, height: 400)
    }
}
