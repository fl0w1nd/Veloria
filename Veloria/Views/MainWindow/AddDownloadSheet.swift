import SwiftUI

/// Sheet for adding a new download URL.
struct AddDownloadSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var vm: AddDownloadViewModel?

    var onDownload: (
        _ url: String,
        _ fileName: String,
        _ saveDirectory: String,
        _ connections: Int,
        _ headers: [String: String]?,
        _ proxyURL: String?,
        _ proxyAlias: String?
    ) -> Void

    var body: some View {
        if let vm {
            SheetBody(vm: vm, onDownload: onDownload)
        } else {
            ProgressView()
                .frame(width: 520, height: 200)
                .task { loadViewModel() }
        }
    }

    private func loadViewModel() {
        let settings = try? AppSettings.current(in: modelContext)
        let viewModel = AddDownloadViewModel(settings: settings)
        viewModel.checkClipboard()
        vm = viewModel
    }
}

// MARK: - Sheet Body

private struct SheetBody: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var vm: AddDownloadViewModel

    var onDownload: (
        _ url: String,
        _ fileName: String,
        _ saveDirectory: String,
        _ connections: Int,
        _ headers: [String: String]?,
        _ proxyURL: String?,
        _ proxyAlias: String?
    ) -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            formContent
            Divider()
            footer
        }
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.title)
                .foregroundStyle(.blue)

            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "新建下载"))
                    .font(.headline)
                Text(String(localized: "输入链接地址开始下载"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding()
    }

    // MARK: - Form

    private var formContent: some View {
        Form {
            Section {
                HStack {
                    TextField(
                        String(localized: "下载链接"),
                        text: $vm.urlString,
                        prompt: Text("https://")
                    )
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { vm.onURLChanged() }
                    .onChange(of: vm.urlString) { vm.onURLChanged() }

                    Button {
                        if let url = URLMetadataService.clipboardURL() {
                            vm.urlString = url
                            vm.onURLChanged()
                        }
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                    }
                    .help(String(localized: "从剪贴板粘贴"))
                    .buttonStyle(.borderless)
                }

                if !vm.isValidURL && !vm.urlString.isEmpty {
                    Label(
                        String(localized: "请输入有效的 HTTP/HTTPS 链接"),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.red)
                }
            }

            Section {
                TextField(
                    String(localized: "文件名"),
                    text: $vm.fileName,
                    prompt: Text(String(localized: "自动检测"))
                )
                .textFieldStyle(.roundedBorder)

                HStack {
                    if let size = vm.fileSizeText {
                        Label(size, systemImage: "doc.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let mime = vm.mimeType {
                        Label(mime, systemImage: "tag.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if vm.isFetchingMetadata {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }

            Section {
                HStack {
                    Image(systemName: "folder.fill")
                        .foregroundStyle(.blue)
                    Text(abbreviatedPath(vm.saveDirectory))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button(String(localized: "选择…")) {
                        chooseDirectory()
                    }
                }
            }

            Section {
                HStack {
                    Text(String(localized: "代理设置"))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $vm.selectedProxyID) {
                        Text(String(localized: "不使用代理")).tag(UUID?.none)
                        Divider()
                        ForEach(vm.proxyConfigs) { proxy in
                            let text = proxy.id == vm.globalProxyID ? "\(proxy.alias) (全局)" : proxy.alias
                            Text(text).tag(UUID?.some(proxy.id))
                        }
                    }
                    .frame(width: 160)
                }
            }

            Section {
                DisclosureGroup(
                    String(localized: "高级选项"),
                    isExpanded: $vm.showAdvancedOptions
                ) {
                    HStack {
                        Text(String(localized: "连接数"))
                        Spacer()
                        Picker("", selection: $vm.connectionCount) {
                            ForEach([1, 2, 4, 8, 16, 32], id: \.self) { n in
                                Text("\(n)").tag(n)
                            }
                        }
                        .frame(width: 80)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "自定义请求头"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextEditor(text: $vm.customHeadersText)
                            .font(.system(.caption, design: .monospaced))
                            .frame(height: 60)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(.quaternary, lineWidth: 1)
                            )
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Spacer()

            Button(String(localized: "取消")) {
                dismiss()
            }
            .keyboardShortcut(.escape, modifiers: [])

            Button(String(localized: "下载")) {
                onDownload(
                    vm.urlString,
                    vm.fileName,
                    vm.saveDirectory,
                    vm.connectionCount,
                    vm.parsedHeaders(),
                    vm.proxyConfigs.first(where: { $0.id == vm.selectedProxyID })?.url,
                    vm.proxyConfigs.first(where: { $0.id == vm.selectedProxyID })?.alias
                )
                dismiss()
            }
            .keyboardShortcut(.return, modifiers: [])
            .buttonStyle(.borderedProminent)
            .disabled(!vm.canDownload)
        }
        .padding()
    }

    // MARK: - Helpers

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "选择")
        panel.message = String(localized: "选择下载保存目录")

        if panel.runModal() == .OK, let url = panel.url {
            vm.saveDirectory = url.path()
        }
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
