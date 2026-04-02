import SwiftUI

/// Unified sheet for adding downloads.
/// Link and batch are input-mode variants of URL download (toggled inline),
/// NOT top-level peers — keeping the top level free for future distinct types like BT.
struct AddDownloadSheet: View {
    @Environment(\.modelContext) private var modelContext
    @State private var inputMode: AddDownloadSheetMode
    @State private var vm: AddDownloadViewModel?
    @State private var batchURLText = ""

    private let onDownload: (
        _ url: String, _ fileName: String, _ saveDirectory: String,
        _ connections: Int, _ headers: [String: String]?,
        _ proxyURL: String?, _ proxyAlias: String?,
        _ minSplitSize: Int?, _ pieceSelectionAlgorithm: String?
    ) -> Void

    private let onBatchDownload: (
        _ urls: [String], _ saveDirectory: String,
        _ connections: Int, _ proxyURL: String?, _ proxyAlias: String?,
        _ minSplitSize: Int?, _ pieceSelectionAlgorithm: String?
    ) -> Void

    init(
        initialMode: AddDownloadSheetMode = .link,
        onDownload: @escaping (
            _ url: String, _ fileName: String, _ saveDirectory: String,
            _ connections: Int, _ headers: [String: String]?,
            _ proxyURL: String?, _ proxyAlias: String?,
            _ minSplitSize: Int?, _ pieceSelectionAlgorithm: String?
        ) -> Void,
        onBatchDownload: @escaping (
            _ urls: [String], _ saveDirectory: String,
            _ connections: Int, _ proxyURL: String?, _ proxyAlias: String?,
            _ minSplitSize: Int?, _ pieceSelectionAlgorithm: String?
        ) -> Void
    ) {
        let resolved = AddDownloadSheetMode.supportedModes.contains(initialMode)
            ? initialMode : .link
        _inputMode = State(initialValue: resolved)
        self.onDownload = onDownload
        self.onBatchDownload = onBatchDownload
    }

    private var sheetHeight: CGFloat {
        let advanced = vm?.showAdvancedOptions ?? false
        return switch inputMode {
        case .link:
            advanced ? 510 : 420
        case .batch:
            advanced ? 590 : 500
        case .torrent:
            300
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            sheetHeader
            Divider()
            if let vm {
                SheetFormContent(
                    vm: vm,
                    inputMode: $inputMode,
                    batchURLText: $batchURLText,
                    onDownload: onDownload,
                    onBatchDownload: onBatchDownload
                )
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 580, height: sheetHeight)
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: sheetHeight)
        .task { loadViewModel() }
    }

    // MARK: - Header

    private var sheetHeader: some View {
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

    // MARK: - Init

    private func loadViewModel() {
        guard vm == nil else { return }
        let settings = try? AppSettings.current(in: modelContext)
        let viewModel = AddDownloadViewModel(settings: settings)

        if inputMode == .link {
            viewModel.checkClipboard()
        } else {
            checkBatchClipboard()
        }

        vm = viewModel
    }

    private func checkBatchClipboard() {
        guard let clipboard = NSPasteboard.general.string(forType: .string) else { return }
        let lines = clipboard.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        if lines.count > 1,
           lines.allSatisfy({ URLMetadataService.isValidURL($0) })
        {
            batchURLText = lines.joined(separator: "\n")
        }
    }
}

// MARK: - Sheet Form Content

/// Inner form that owns a non-optional, bindable ViewModel.
private struct SheetFormContent: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var vm: AddDownloadViewModel
    @Binding var inputMode: AddDownloadSheetMode
    @Binding var batchURLText: String

    let onDownload: (
        _ url: String, _ fileName: String, _ saveDirectory: String,
        _ connections: Int, _ headers: [String: String]?,
        _ proxyURL: String?, _ proxyAlias: String?,
        _ minSplitSize: Int?, _ pieceSelectionAlgorithm: String?
    ) -> Void

    let onBatchDownload: (
        _ urls: [String], _ saveDirectory: String,
        _ connections: Int, _ proxyURL: String?, _ proxyAlias: String?,
        _ minSplitSize: Int?, _ pieceSelectionAlgorithm: String?
    ) -> Void

    private var batchValidURLs: [String] {
        batchURLText
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { URLMetadataService.isValidURL($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                urlInputSection
                if inputMode == .link {
                    fileInfoSection
                }
                saveDirectorySection
                connectionSection
                proxySection
                advancedSection
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: inputMode)

            Spacer(minLength: 0)
            Divider()
            footer
        }
    }

    // MARK: - URL Input

    private var urlInputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(String(localized: "下载链接"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: Binding(
                    get: { inputMode },
                    set: { newValue in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            inputMode = newValue
                        }
                    }
                )) {
                    Text(String(localized: "单个链接")).tag(AddDownloadSheetMode.link)
                    Text(String(localized: "批量链接")).tag(AddDownloadSheetMode.batch)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
            }

            if inputMode == .link {
                singleURLInput
            } else {
                batchURLInput
            }
        }
    }

    private var singleURLInput: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField(
                    String(localized: "下载链接"),
                    text: $vm.urlString,
                    prompt: Text("https://example.com/file.zip")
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
    }

    private var batchURLInput: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $batchURLText)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: 160)
                .background(Color(.textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(.quaternary, lineWidth: 1)
                )
                .overlay(alignment: .topLeading) {
                    if batchURLText.isEmpty {
                        Text("https://example.com/file1.zip\nhttps://example.com/file2.zip")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.quaternary)
                            .padding(6)
                            .allowsHitTesting(false)
                    }
                }

            HStack {
                if !batchValidURLs.isEmpty {
                    Text(String(localized: "\(batchValidURLs.count) 个有效链接"))
                        .font(.callout)
                        .foregroundStyle(.blue)
                        .monospacedDigit()
                }
                Spacer()
                Button(String(localized: "从剪贴板粘贴")) {
                    if let text = NSPasteboard.general.string(forType: .string) {
                        batchURLText = batchURLText.isEmpty ? text : batchURLText + "\n" + text
                    }
                }
                .buttonStyle(.borderless)
                .font(.callout)
            }
        }
    }

    // MARK: - File Info (single mode only)

    private var fileInfoSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "文件名"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            TextField(
                String(localized: "文件名"),
                text: $vm.fileName,
                prompt: Text(String(localized: "自动检测"))
            )
            .textFieldStyle(.roundedBorder)

            if vm.fileSizeText != nil || vm.mimeType != nil || vm.isFetchingMetadata {
                HStack(spacing: 12) {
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
        }
    }

    // MARK: - Save Directory

    private var saveDirectorySection: some View {
        HStack {
            Image(systemName: "folder.fill")
                .foregroundStyle(.blue)
            Text(abbreviatedPath(vm.saveDirectory))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(.secondary)
            Spacer()
            Button(String(localized: "选择…")) { chooseDirectory() }
        }
    }

    // MARK: - Proxy

    private var proxySection: some View {
        HStack {
            Text(String(localized: "代理设置"))
                .foregroundStyle(.secondary)
            Spacer()
            Picker("", selection: $vm.selectedProxyID) {
                Text(String(localized: "不使用代理")).tag(UUID?.none)
                Divider()
                ForEach(vm.proxyConfigs) { proxy in
                    let label = proxy.id == vm.globalProxyID
                        ? "\(proxy.alias) (\(String(localized: "全局")))" : proxy.alias
                    Text(label).tag(UUID?.some(proxy.id))
                }
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    // MARK: - Connection Count

    private var connectionSection: some View {
        HStack {
            Text(String(localized: "连接数"))
                .foregroundStyle(.secondary)
            Spacer()
            Picker("", selection: $vm.connectionCount) {
                ForEach([1, 2, 4, 8, 16, 32], id: \.self) { n in
                    Text("\(n)").tag(n)
                }
            }
            .labelsHidden()
            .frame(width: 80)
        }
    }

    // MARK: - Advanced Options

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    vm.showAdvancedOptions.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .rotationEffect(.degrees(vm.showAdvancedOptions ? 90 : 0))
                        .animation(
                            .spring(response: 0.3, dampingFraction: 0.85),
                            value: vm.showAdvancedOptions
                        )
                    Text(String(localized: "高级选项"))
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if vm.showAdvancedOptions {
                VStack(spacing: 10) {
                    HStack {
                        Text(String(localized: "最小分片大小"))
                        Spacer()
                        Picker("", selection: $vm.minSplitSize) {
                            ForEach([1, 2, 4, 8, 16, 20, 32, 64, 128, 256, 512, 1024], id: \.self) { n in
                                Text("\(n) MB").tag(n)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 100)
                    }
                    .help(String(localized: "文件不会被分割为小于此值两倍的分片。较小的值可以利用更多连接，较大的值可以减少连接开销。范围：1–1024 MB"))

                    HStack {
                        Text(String(localized: "分片选择算法"))
                        Spacer()
                        Picker("", selection: pieceAlgorithmBinding) {
                            ForEach(PieceSelectionAlgorithm.allCases, id: \.self) { algo in
                                Text(algo.displayName).tag(algo)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 100)
                    }
                    .help(String(localized: "控制下载时分片的选取顺序。「顺序」和「几何」模式适合边下边播视频"))
                }
                .padding(.leading, 20)
                .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
    }

    private var pieceAlgorithmBinding: Binding<PieceSelectionAlgorithm> {
        Binding(
            get: { PieceSelectionAlgorithm(rawValue: vm.pieceSelectionAlgorithm) ?? .default },
            set: { vm.pieceSelectionAlgorithm = $0.rawValue }
        )
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Spacer()
            Button(String(localized: "取消")) { dismiss() }
                .keyboardShortcut(.escape, modifiers: [])

            if inputMode == .link {
                Button(String(localized: "下载")) {
                    let proxy = vm.proxyConfigs.first { $0.id == vm.selectedProxyID }
                    onDownload(
                        vm.urlString, vm.fileName, vm.saveDirectory,
                        vm.connectionCount, vm.parsedHeaders(),
                        proxy?.url, proxy?.alias,
                        vm.minSplitSize, vm.pieceSelectionAlgorithm
                    )
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: [])
                .buttonStyle(.borderedProminent)
                .disabled(!vm.canDownload)
            } else {
                Button(String(localized: "添加 \(batchValidURLs.count) 个下载")) {
                    let proxy = vm.proxyConfigs.first { $0.id == vm.selectedProxyID }
                    onBatchDownload(
                        batchValidURLs, vm.saveDirectory, vm.connectionCount,
                        proxy?.url, proxy?.alias,
                        vm.minSplitSize, vm.pieceSelectionAlgorithm
                    )
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: [])
                .buttonStyle(.borderedProminent)
                .disabled(batchValidURLs.isEmpty)
            }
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
}

// MARK: - Shared Helpers

private func abbreviatedPath(_ path: String) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path()
    if path.hasPrefix(home) {
        return "~" + path.dropFirst(home.count)
    }
    return path
}
