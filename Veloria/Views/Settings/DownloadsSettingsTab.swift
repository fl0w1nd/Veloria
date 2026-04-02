import SwiftUI
import SwiftData

/// Download preferences: concurrency, connections, retries.
struct DownloadsSettingsTab: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(EngineSessionCoordinator.self) private var coordinator
    @State private var settings: AppSettings?

    var body: some View {
        Form {
            if let settings {
                Section(String(localized: "并发")) {
                    HStack {
                        Text(String(localized: "最大同时下载数"))
                        Spacer()
                        Picker("", selection: bindable(settings, \.maxConcurrentDownloads)) {
                            ForEach([1, 2, 3, 5, 8, 10], id: \.self) { n in
                                Text("\(n)").tag(n)
                            }
                        }
                        .frame(width: 80)
                        .onChange(of: settings.maxConcurrentDownloads) {
                            Task {
                                await coordinator.applySettingsChange([
                                    "max-concurrent-downloads": String(settings.maxConcurrentDownloads)
                                ])
                            }
                        }
                    }

                    HStack {
                        Text(String(localized: "每个下载默认连接数"))
                        Spacer()
                        Picker("", selection: bindable(settings, \.defaultConnectionCount)) {
                            ForEach([1, 2, 4, 8, 16, 32], id: \.self) { n in
                                Text("\(n)").tag(n)
                            }
                        }
                        .frame(width: 80)
                    }
                }

                Section(String(localized: "分片")) {
                    HStack {
                        Text(String(localized: "最小分片大小"))
                        Spacer()
                        Picker("", selection: bindable(settings, \.minSplitSize)) {
                            ForEach([1, 2, 4, 8, 16, 20, 32, 64, 128, 256, 512, 1024], id: \.self) { n in
                                Text("\(n) MB").tag(n)
                            }
                        }
                        .frame(width: 120)
                        .onChange(of: settings.minSplitSize) {
                            Task {
                                await coordinator.applySettingsChange([
                                    "min-split-size": "\(settings.minSplitSize)M"
                                ])
                            }
                        }
                    }
                    .help(String(localized: "文件不会被分割为小于此值两倍的分片。较小的值可以利用更多连接，较大的值可以减少连接开销。范围：1–1024 MB"))

                    HStack {
                        Text(String(localized: "分片选择算法"))
                        Spacer()
                        Picker("", selection: pieceAlgorithmBinding(settings)) {
                            ForEach(PieceSelectionAlgorithm.allCases, id: \.self) { algo in
                                Text(algo.displayName).tag(algo)
                            }
                        }
                        .frame(width: 120)
                        .onChange(of: settings.pieceSelectionAlgorithm) {
                            Task {
                                await coordinator.applySettingsChange([
                                    "stream-piece-selector": settings.pieceSelectionAlgorithm
                                ])
                            }
                        }
                    }
                    .help(String(localized: "控制下载时分片的选取顺序。「顺序」和「几何」模式适合边下边播视频"))
                }

                Section(String(localized: "重试")) {
                    HStack {
                        Text(String(localized: "失败自动重试次数"))
                        Spacer()
                        Picker("", selection: bindable(settings, \.autoRetryCount)) {
                            ForEach([0, 1, 2, 3, 5, 10], id: \.self) { n in
                                Text("\(n)").tag(n)
                            }
                        }
                        .frame(width: 80)
                    }
                }
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .task { settings = try? AppSettings.current(in: modelContext) }
    }

    private func bindable<T>(_ settings: AppSettings, _ keyPath: ReferenceWritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(
            get: { settings[keyPath: keyPath] },
            set: { settings[keyPath: keyPath] = $0 }
        )
    }

    private func pieceAlgorithmBinding(_ settings: AppSettings) -> Binding<PieceSelectionAlgorithm> {
        Binding(
            get: { PieceSelectionAlgorithm(rawValue: settings.pieceSelectionAlgorithm) ?? .default },
            set: { settings.pieceSelectionAlgorithm = $0.rawValue }
        )
    }
}
