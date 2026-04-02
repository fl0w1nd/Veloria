import SwiftUI
import SwiftData

/// Speed limit preferences with preset support.
struct SpeedSettingsTab: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(EngineSessionCoordinator.self) private var coordinator
    @State private var settings: AppSettings?
    @State private var downloadSpeedMBs: Double = 0
    @State private var uploadSpeedMBs: Double = 0
    @State private var editingPresetID: UUID?
    @State private var editingPresetName: String = ""
    @State private var editingPresetDownload: Double = 0
    @State private var editingPresetUpload: Double = 0
    @State private var showAddPreset = false

    private static let mbFactor = AppSettings.speedDisplayMegabyteFactor

    var body: some View {
        Form {
            if let settings {
                // MARK: - Default Speed Limits
                Section {
                    speedInputRow(
                        label: String(localized: "下载速度"),
                        icon: "arrow.down.circle.fill",
                        iconColor: .blue,
                        value: $downloadSpeedMBs,
                        onChange: { newValue in
                            let bytes = Int64(newValue * Self.mbFactor)
                            settings.maxDownloadSpeed = bytes
                            settings.activeSpeedPresetID = nil
                            Task {
                                await coordinator.applySettingsChange([
                                    "max-overall-download-limit": String(bytes)
                                ])
                            }
                        }
                    )

                    speedInputRow(
                        label: String(localized: "上传速度"),
                        icon: "arrow.up.circle.fill",
                        iconColor: .green,
                        value: $uploadSpeedMBs,
                        onChange: { newValue in
                            let bytes = Int64(newValue * Self.mbFactor)
                            settings.maxUploadSpeed = bytes
                            settings.activeSpeedPresetID = nil
                            Task {
                                await coordinator.applySettingsChange([
                                    "max-overall-upload-limit": String(bytes)
                                ])
                            }
                        }
                    )
                } header: {
                    Text(String(localized: "默认限速"))
                } footer: {
                    Text(String(localized: "设为 0 表示不限速"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // MARK: - Speed Presets
                Section {
                    if settings.speedPresets.isEmpty {
                        HStack {
                            Spacer()
                            VStack(spacing: 6) {
                                Image(systemName: "gauge.with.dots.needle.33percent")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                                Text(String(localized: "暂无备用限速"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 8)
                            Spacer()
                        }
                    } else {
                        ForEach(settings.speedPresets) { preset in
                            presetRow(preset, settings: settings)
                        }
                    }

                    Button {
                        showAddPreset = true
                        editingPresetID = nil
                        editingPresetName = ""
                        editingPresetDownload = 0
                        editingPresetUpload = 0
                    } label: {
                        Label(String(localized: "添加备用限速"), systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.blue)
                } header: {
                    Text(String(localized: "备用限速"))
                } footer: {
                    Text(String(localized: "可快速切换不同的限速方案"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .task {
            if let s = try? AppSettings.current(in: modelContext) {
                settings = s
                downloadSpeedMBs = Double(s.maxDownloadSpeed) / Self.mbFactor
                uploadSpeedMBs = Double(s.maxUploadSpeed) / Self.mbFactor
            }
        }
        .sheet(isPresented: $showAddPreset) {
            presetEditorSheet
        }
    }

    // MARK: - Speed Input Row

    private func speedInputRow(
        label: String,
        icon: String,
        iconColor: Color,
        value: Binding<Double>,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField(
                    "",
                    value: value,
                    format: .number.precision(.fractionLength(1))
                )
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .onSubmit { onChange(value.wrappedValue) }

                Text("MB/s")
                    .foregroundStyle(.secondary)
                    .font(.caption)

                Stepper("", value: value, in: 0...1000, step: 0.5)
                    .labelsHidden()
                    .onChange(of: value.wrappedValue) { _, newVal in
                        onChange(newVal)
                    }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundStyle(iconColor)
                    .font(.body)
                Text(label)
            }
        }
    }

    // MARK: - Preset Row

    private func presetRow(_ preset: SpeedPreset, settings: AppSettings) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(preset.name)
                HStack(spacing: 8) {
                    Label(formatSpeed(preset.maxDownloadSpeed), systemImage: "arrow.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Label(formatSpeed(preset.maxUploadSpeed), systemImage: "arrow.up")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                editingPresetID = preset.id
                editingPresetName = preset.name
                editingPresetDownload = Double(preset.maxDownloadSpeed) / Self.mbFactor
                editingPresetUpload = Double(preset.maxUploadSpeed) / Self.mbFactor
                showAddPreset = true
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)

            Button {
                if settings.activeSpeedPresetID == preset.id {
                    settings.activeSpeedPresetID = nil
                }
                settings.speedPresets.removeAll { $0.id == preset.id }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red.opacity(0.7))
        }
    }

    // MARK: - Preset Editor Sheet

    private var presetEditorSheet: some View {
        VStack(spacing: 16) {
            Text(editingPresetID == nil ? String(localized: "添加备用限速") : String(localized: "编辑备用限速"))
                .font(.headline)

            Form {
                TextField(String(localized: "名称"), text: $editingPresetName)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.blue)
                    Text(String(localized: "下载速度"))
                    Spacer()
                    HStack(spacing: 4) {
                        TextField("", value: $editingPresetDownload, format: .number.precision(.fractionLength(1)))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                        Text("MB/s")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                    Stepper("", value: $editingPresetDownload, in: 0...1000, step: 0.5)
                        .labelsHidden()
                }

                HStack {
                    Image(systemName: "arrow.up.circle.fill")
                        .foregroundStyle(.green)
                    Text(String(localized: "上传速度"))
                    Spacer()
                    HStack(spacing: 4) {
                        TextField("", value: $editingPresetUpload, format: .number.precision(.fractionLength(1)))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                        Text("MB/s")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                    Stepper("", value: $editingPresetUpload, in: 0...1000, step: 0.5)
                        .labelsHidden()
                }
            }
            .formStyle(.grouped)

            HStack {
                Button(String(localized: "取消"), role: .cancel) {
                    showAddPreset = false
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(editingPresetID == nil ? String(localized: "添加") : String(localized: "保存")) {
                    savePreset()
                    showAddPreset = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(editingPresetName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    private func savePreset() {
        guard let settings else { return }
        let name = editingPresetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }

        let dlBytes = Int64(editingPresetDownload * Self.mbFactor)
        let ulBytes = Int64(editingPresetUpload * Self.mbFactor)

        if let existingID = editingPresetID,
           let index = settings.speedPresets.firstIndex(where: { $0.id == existingID }) {
            settings.speedPresets[index].name = name
            settings.speedPresets[index].maxDownloadSpeed = dlBytes
            settings.speedPresets[index].maxUploadSpeed = ulBytes
            if settings.activeSpeedPresetID == existingID {
                Task {
                    await coordinator.applySettingsChange([
                        "max-overall-download-limit": String(dlBytes),
                        "max-overall-upload-limit": String(ulBytes),
                    ])
                }
            }
        } else {
            let preset = SpeedPreset(
                name: name,
                maxDownloadSpeed: dlBytes,
                maxUploadSpeed: ulBytes
            )
            settings.speedPresets.append(preset)
        }
    }

    // MARK: - Helpers

    private func formatSpeed(_ bytesPerSec: Int64) -> String {
        if bytesPerSec == 0 {
            return String(localized: "无限制")
        }
        let mb = Double(bytesPerSec) / Self.mbFactor
        return String(format: "%.1f MB/s", mb)
    }
}
