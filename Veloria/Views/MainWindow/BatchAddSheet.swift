import SwiftUI

/// Sheet for adding multiple download URLs at once (one per line).
struct BatchAddSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var urlText = ""
    @State private var saveDirectory: String = ""
    @State private var connectionCount = 8

    var onBatchDownload: (_ urls: [String], _ saveDirectory: String, _ connections: Int) -> Void

    private var validURLs: [String] {
        urlText
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { URLMetadataService.isValidURL($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            formContent
            Divider()
            footer
        }
        .frame(width: 560, height: 460)
        .task { loadDefaults() }
    }

    private func loadDefaults() {
        if let settings = try? AppSettings.current(in: modelContext) {
            saveDirectory = settings.defaultSaveDirectory
            connectionCount = settings.defaultConnectionCount
        } else {
            saveDirectory = FileManager.default.urls(
                for: .downloadsDirectory, in: .userDomainMask
            ).first?.path() ?? "~/Downloads"
        }

        if let clipboard = NSPasteboard.general.string(forType: .string) {
            let lines = clipboard.split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if lines.allSatisfy({ URLMetadataService.isValidURL($0) }), !lines.isEmpty {
                urlText = lines.joined(separator: "\n")
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "list.bullet.rectangle.fill")
                .font(.title)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "批量添加下载"))
                    .font(.headline)
                Text(String(localized: "每行一个链接地址"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !validURLs.isEmpty {
                Text(String(localized: "\(validURLs.count) 个有效链接"))
                    .font(.callout)
                    .foregroundStyle(.blue)
                    .monospacedDigit()
            }
        }
        .padding()
    }

    // MARK: - Form

    private var formContent: some View {
        VStack(spacing: 12) {
            TextEditor(text: $urlText)
                .font(.system(.body, design: .monospaced))
                .overlay(alignment: .topLeading) {
                    if urlText.isEmpty {
                        Text("https://example.com/file1.zip\nhttps://example.com/file2.zip")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.quaternary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(.quaternary, lineWidth: 1)
                )

            HStack {
                Image(systemName: "folder.fill")
                    .foregroundStyle(.blue)
                Text(abbreviatedPath(saveDirectory))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)

                Spacer()

                Button(String(localized: "选择…")) {
                    chooseDirectory()
                }
            }

            HStack {
                Text(String(localized: "每个下载连接数"))
                Spacer()
                Picker("", selection: $connectionCount) {
                    ForEach([1, 2, 4, 8, 16, 32], id: \.self) { n in
                        Text("\(n)").tag(n)
                    }
                }
                .frame(width: 80)
            }
        }
        .padding()
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Button(String(localized: "从剪贴板粘贴")) {
                if let text = NSPasteboard.general.string(forType: .string) {
                    if urlText.isEmpty {
                        urlText = text
                    } else {
                        urlText += "\n" + text
                    }
                }
            }
            .buttonStyle(.borderless)

            Spacer()

            Button(String(localized: "取消")) {
                dismiss()
            }
            .keyboardShortcut(.escape, modifiers: [])

            Button(String(localized: "添加 \(validURLs.count) 个下载")) {
                onBatchDownload(validURLs, saveDirectory, connectionCount)
                dismiss()
            }
            .keyboardShortcut(.return, modifiers: [])
            .buttonStyle(.borderedProminent)
            .disabled(validURLs.isEmpty)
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

        if panel.runModal() == .OK, let url = panel.url {
            saveDirectory = url.path()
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
