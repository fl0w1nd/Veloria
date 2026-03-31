import SwiftUI
import SwiftData

/// Settings tab for managing proxy configurations.
struct ProxySettingsTab: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(EngineSessionCoordinator.self) private var coordinator
    @State private var settings: AppSettings?
    @State private var showProxyForm = false
    @State private var draftProxy: ProxyConfig?
    @State private var draftAlias = ""
    @State private var draftURL = ""

    var body: some View {
        Form {
            if let settings {
                Section {
                    Picker(String(localized: "全局代理"), selection: bindable(settings, \.globalProxyID)) {
                        Text(String(localized: "不使用")).tag(UUID?.none)
                        Divider()
                        ForEach(settings.proxyConfigs) { proxy in
                            Text(proxy.alias).tag(UUID?.some(proxy.id))
                        }
                    }
                    .onChange(of: settings.globalProxyID) { _, newValue in
                        updateGlobalProxy(newValue, configs: settings.proxyConfigs)
                    }
                } footer: {
                    Text(String(localized: "全局代理将作为所有新任务的默认选择。"))
                }

                Section {
                    if settings.proxyConfigs.isEmpty {
                        Text(String(localized: "暂无配置的代理"))
                            .foregroundStyle(.secondary)
                    } else {
                        List {
                            ForEach(settings.proxyConfigs) { proxy in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(proxy.alias).font(.headline)
                                        Text(proxy.url).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button {
                                        draftProxy = proxy
                                        draftAlias = proxy.alias
                                        draftURL = proxy.url
                                        showProxyForm = true
                                    } label: {
                                        Image(systemName: "pencil")
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        deleteProxy(proxy, from: settings)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                    Button(String(localized: "添加代理配置…")) {
                        draftProxy = nil
                        draftAlias = ""
                        draftURL = ""
                        showProxyForm = true
                    }
                } header: {
                    Text(String(localized: "代理服务器列表"))
                }
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .task { settings = try? AppSettings.current(in: modelContext) }
        .sheet(isPresented: $showProxyForm) {
            proxyFormSheet
        }
    }

    private var proxyFormSheet: some View {
        NavigationStack {
            Form {
                TextField(String(localized: "别名"), text: $draftAlias, prompt: Text(String(localized: "例如：我的代理")))
                TextField(String(localized: "代理 URL"), text: $draftURL, prompt: Text("http://user:pass@127.0.0.1:7890"))
            }
            .formStyle(.grouped)
            .navigationTitle(draftProxy == nil ? String(localized: "添加代理") : String(localized: "编辑代理"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "取消")) { showProxyForm = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "保存")) { saveDraft() }
                        .disabled(draftAlias.isEmpty || draftURL.isEmpty)
                }
            }
            .frame(width: 350, height: 200)
        }
    }

    private func saveDraft() {
        guard let settings else { return }
        if let proxy = draftProxy {
            if let index = settings.proxyConfigs.firstIndex(where: { $0.id == proxy.id }) {
                settings.proxyConfigs[index].alias = draftAlias
                settings.proxyConfigs[index].url = draftURL
                if settings.globalProxyID == proxy.id {
                    updateGlobalProxy(proxy.id, configs: settings.proxyConfigs)
                }
            }
        } else {
            let newProxy = ProxyConfig(alias: draftAlias, url: draftURL)
            settings.proxyConfigs.append(newProxy)
        }
        showProxyForm = false
    }

    private func deleteProxy(_ proxy: ProxyConfig, from settings: AppSettings) {
        settings.proxyConfigs.removeAll { $0.id == proxy.id }
        if settings.globalProxyID == proxy.id {
            settings.globalProxyID = nil
            updateGlobalProxy(nil, configs: settings.proxyConfigs)
        }
    }

    private func updateGlobalProxy(_ id: UUID?, configs: [ProxyConfig]) {
        let options: [String: String]
        if let id, let proxy = configs.first(where: { $0.id == id }) {
            options = ["all-proxy": proxy.url]
        } else {
            options = ["all-proxy": ""]
        }
        Task {
            await coordinator.applySettingsChange(options)
        }
    }

    private func bindable<T>(_ settings: AppSettings, _ keyPath: ReferenceWritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { settings[keyPath: keyPath] = $0 }
        )
    }
}
