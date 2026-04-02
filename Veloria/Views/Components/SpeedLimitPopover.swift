import SwiftUI
import SwiftData

/// Popover for quick speed limit adjustment from the status bar.
struct SpeedLimitPopover: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(EngineSessionCoordinator.self) private var coordinator
    @State private var settings: AppSettings?
    @State private var downloadSpeedMBs: Double = 0
    @State private var uploadSpeedMBs: Double = 0
    @State private var isSwitchingPreset = false

    private static let mbFactor = AppSettings.speedDisplayMegabyteFactor

    /// Current mode label for external display.
    var currentModeLabel: String {
        guard let settings else { return String(localized: "默认") }
        if let presetID = settings.activeSpeedPresetID,
           let preset = settings.speedPresets.first(where: { $0.id == presetID }) {
            return preset.name
        }
        return String(localized: "默认")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let settings {
                currentSpeedSection(settings)

                Divider()

                presetsSection(settings)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(12)
        .frame(width: 280)
        .task {
            if let s = try? AppSettings.current(in: modelContext) {
                settings = s
                if let presetID = s.activeSpeedPresetID,
                   let preset = s.speedPresets.first(where: { $0.id == presetID }) {
                    downloadSpeedMBs = Double(preset.maxDownloadSpeed) / Self.mbFactor
                    uploadSpeedMBs = Double(preset.maxUploadSpeed) / Self.mbFactor
                } else {
                    downloadSpeedMBs = Double(s.maxDownloadSpeed) / Self.mbFactor
                    uploadSpeedMBs = Double(s.maxUploadSpeed) / Self.mbFactor
                }
            }
        }
    }

    // MARK: - Current Speed Section

    private func currentSpeedSection(_ settings: AppSettings) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(String(localized: "速度限制"))
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                if let presetID = settings.activeSpeedPresetID,
                   let preset = settings.speedPresets.first(where: { $0.id == presetID }) {
                    Text(preset.name)
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.blue.opacity(0.15))
                        .foregroundStyle(.blue)
                        .clipShape(Capsule())
                }
            }

            speedRow(
                icon: "arrow.down.circle.fill",
                iconColor: .blue,
                label: String(localized: "下载"),
                value: $downloadSpeedMBs,
                onChange: { newValue in
                    let bytes = Int64(newValue * Self.mbFactor)
                    updateSpeed(\.maxDownloadSpeed, bytes: bytes, settings: settings)
                    Task {
                        await coordinator.applySettingsChange([
                            "max-overall-download-limit": String(bytes)
                        ])
                    }
                }
            )

            speedRow(
                icon: "arrow.up.circle.fill",
                iconColor: .green,
                label: String(localized: "上传"),
                value: $uploadSpeedMBs,
                onChange: { newValue in
                    let bytes = Int64(newValue * Self.mbFactor)
                    updateSpeed(\.maxUploadSpeed, bytes: bytes, settings: settings)
                    Task {
                        await coordinator.applySettingsChange([
                            "max-overall-upload-limit": String(bytes)
                        ])
                    }
                }
            )

            if downloadSpeedMBs == 0 && uploadSpeedMBs == 0 {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                    Text(String(localized: "当前不限速"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Speed Row

    private func speedRow(
        icon: String,
        iconColor: Color,
        label: String,
        value: Binding<Double>,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(iconColor)
                .font(.caption)

            Text(label)
                .font(.caption)
                .frame(width: 28, alignment: .leading)

            HStack(spacing: 2) {
                TextField(
                    "",
                    value: value,
                    format: .number.precision(.fractionLength(1))
                )
                .textFieldStyle(.roundedBorder)
                .frame(width: 60)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .font(.caption)
                .onSubmit { onChange(value.wrappedValue) }

                Text("MB/s")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }

            Stepper("", value: value, in: 0...1000, step: 0.5)
                .labelsHidden()
                .scaleEffect(0.85)
                .onChange(of: value.wrappedValue) { _, newVal in
                    guard !isSwitchingPreset else { return }
                    onChange(newVal)
                }
        }
    }

    // MARK: - Presets Section

    private func presetsSection(_ settings: AppSettings) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "快速切换"))
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            defaultRow(settings)

            ForEach(settings.speedPresets) { preset in
                presetButton(preset, settings: settings)
            }

            if settings.speedPresets.isEmpty {
                HStack {
                    Spacer()
                    Text(String(localized: "在设置中添加备用限速"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func defaultRow(_ settings: AppSettings) -> some View {
        let isDefault = settings.activeSpeedPresetID == nil

        return Button {
            guard !isDefault else { return }
            isSwitchingPreset = true
            settings.activeSpeedPresetID = nil
            downloadSpeedMBs = Double(settings.maxDownloadSpeed) / Self.mbFactor
            uploadSpeedMBs = Double(settings.maxUploadSpeed) / Self.mbFactor
            Task { @MainActor in isSwitchingPreset = false }
            Task {
                await coordinator.applySettingsChange([
                    "max-overall-download-limit": String(settings.maxDownloadSpeed),
                    "max-overall-upload-limit": String(settings.maxUploadSpeed),
                ])
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isDefault ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isDefault ? .green : .secondary)
                    .font(.caption)

                Image(systemName: "gearshape.fill")
                    .foregroundStyle(.blue)
                    .font(.caption)

                Text(String(localized: "默认"))
                    .font(.caption)

                Spacer()

                if settings.maxDownloadSpeed > 0 || settings.maxUploadSpeed > 0 {
                    HStack(spacing: 6) {
                        Label(formatCompactSpeed(settings.maxDownloadSpeed), systemImage: "arrow.down")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Label(formatCompactSpeed(settings.maxUploadSpeed), systemImage: "arrow.up")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(String(localized: "不限速"))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(isDefault ? Color.accentColor.opacity(0.08) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func presetButton(_ preset: SpeedPreset, settings: AppSettings) -> some View {
        let isActive = settings.activeSpeedPresetID == preset.id

        return Button {
            guard !isActive else { return }
            activatePreset(preset, settings: settings)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isActive ? .green : .secondary)
                    .font(.caption)

                Text(preset.name)
                    .font(.caption)
                    .lineLimit(1)

                Spacer()

                HStack(spacing: 6) {
                    Label(formatCompactSpeed(preset.maxDownloadSpeed), systemImage: "arrow.down")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Label(formatCompactSpeed(preset.maxUploadSpeed), systemImage: "arrow.up")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(isActive ? Color.accentColor.opacity(0.08) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    /// Write to the active preset if one exists, otherwise to the defaults.
    private func updateSpeed(
        _ keyPath: WritableKeyPath<SpeedPreset, Int64>,
        bytes: Int64,
        settings: AppSettings
    ) {
        if let presetID = settings.activeSpeedPresetID,
           let index = settings.speedPresets.firstIndex(where: { $0.id == presetID }) {
            settings.speedPresets[index][keyPath: keyPath] = bytes
        } else {
            switch keyPath {
            case \.maxDownloadSpeed: settings.maxDownloadSpeed = bytes
            case \.maxUploadSpeed: settings.maxUploadSpeed = bytes
            default: break
            }
        }
    }

    private func activatePreset(_ preset: SpeedPreset, settings: AppSettings) {
        isSwitchingPreset = true
        settings.activeSpeedPresetID = preset.id
        downloadSpeedMBs = Double(preset.maxDownloadSpeed) / Self.mbFactor
        uploadSpeedMBs = Double(preset.maxUploadSpeed) / Self.mbFactor
        Task { @MainActor in isSwitchingPreset = false }
        Task {
            await coordinator.applySettingsChange([
                "max-overall-download-limit": String(preset.maxDownloadSpeed),
                "max-overall-upload-limit": String(preset.maxUploadSpeed),
            ])
        }
    }

    // MARK: - Helpers

    private func formatCompactSpeed(_ bytesPerSec: Int64) -> String {
        if bytesPerSec == 0 {
            return String(localized: "∞")
        }
        let mb = Double(bytesPerSec) / Self.mbFactor
        return String(format: "%.1f MB/s", mb)
    }
}
