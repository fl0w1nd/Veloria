import SwiftUI
import SwiftData

/// Speed limit preferences.
struct SpeedSettingsTab: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(DownloadService.self) private var downloadService
    @State private var settings: AppSettings?
    @State private var downloadSpeedMBs: Double = 0
    @State private var uploadSpeedMBs: Double = 0

    private static let mbFactor: Double = 1_048_576

    var body: some View {
        Form {
            if let settings {
                Section(String(localized: "下载速度限制")) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(speedLabel(downloadSpeedMBs))
                                .monospacedDigit()
                            Spacer()
                        }
                        Slider(value: $downloadSpeedMBs, in: 0...100, step: 0.5) {
                            Text(String(localized: "下载速度"))
                        }
                        .onChange(of: downloadSpeedMBs) {
                            let bytes = Int64(downloadSpeedMBs * Self.mbFactor)
                            settings.maxDownloadSpeed = bytes
                            Task {
                                await downloadService.applySettingsChange([
                                    "max-overall-download-limit": String(bytes)
                                ])
                            }
                        }

                        Text(String(localized: "0 MB/s 表示不限速"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(String(localized: "上传速度限制")) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(speedLabel(uploadSpeedMBs))
                                .monospacedDigit()
                            Spacer()
                        }
                        Slider(value: $uploadSpeedMBs, in: 0...100, step: 0.5) {
                            Text(String(localized: "上传速度"))
                        }
                        .onChange(of: uploadSpeedMBs) {
                            let bytes = Int64(uploadSpeedMBs * Self.mbFactor)
                            settings.maxUploadSpeed = bytes
                            Task {
                                await downloadService.applySettingsChange([
                                    "max-overall-upload-limit": String(bytes)
                                ])
                            }
                        }

                        Text(String(localized: "0 MB/s 表示不限速"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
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
    }

    private func speedLabel(_ mbPerSec: Double) -> String {
        if mbPerSec < 0.01 {
            return String(localized: "无限制")
        }
        return String(format: "%.1f MB/s", mbPerSec)
    }
}
