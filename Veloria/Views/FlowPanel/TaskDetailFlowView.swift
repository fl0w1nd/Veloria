import SwiftUI

/// Per-task detail view: top summary bar with key metrics,
/// and a three-column lower section (speed chart | sources | file info).
struct TaskDetailFlowView: View {
    @Environment(DownloadFlowViewModel.self) private var viewModel

    private var status: Aria2TaskStatus? { viewModel.taskDetail?.status }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 4)

            Divider()
                .padding(.horizontal, 12)

            lowerColumns
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 8)
        }
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                FileTypeIcon(fileName: fileName)
                    .frame(width: 18, height: 18)

                Text(fileName)
                    .font(.callout)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                if let s = status {
                    headerMetrics(s)
                }
            }

            if let s = status {
                headerSubline(s)
            }
        }
    }

    private func headerMetrics(_ s: Aria2TaskStatus) -> some View {
        HStack(spacing: 12) {
            Text("\(Int(s.progress * 100))%")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)

            Text(ByteCountFormatter.formattedSpeed(s.speed))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.blue)

            if s.totalBytes > 0, s.speed > 0 {
                let eta = Double(s.totalBytes - s.completedBytes) / Double(s.speed)
                Text("ETA \(etaString(eta))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func headerSubline(_ s: Aria2TaskStatus) -> some View {
        let segments: [String] = {
            var parts: [String] = []
            if let host = primaryHost {
                parts.append(host)
            }
            parts.append(String(localized: "\(s.connectionCount) 连接"))
            let sizeText = "\(ByteCountFormatter.formatted(s.completedBytes)) / \(ByteCountFormatter.formatted(s.totalBytes))"
            parts.append(sizeText)
            return parts
        }()

        return HStack(spacing: 0) {
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                if index > 0 {
                    Text(" · ")
                        .font(.caption2)
                        .foregroundStyle(.quaternary)
                }
                Text(segment)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
    }

    // MARK: - Lower Columns

    private var lowerColumns: some View {
        HStack(spacing: 0) {
            chartColumn
                .frame(minWidth: 180, idealWidth: 240)

            Divider()
                .padding(.vertical, 4)

            sourceColumn
                .frame(minWidth: 140, idealWidth: 180)

            Divider()
                .padding(.vertical, 4)

            fileColumn
                .frame(minWidth: 140, idealWidth: 180)
        }
    }

    // MARK: - Chart Column

    private var chartColumn: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let buffer = viewModel.selectedTaskSpeedBuffer {
                SparklineChart(
                    data: buffer.points,
                    lineColor: .blue,
                    showGradient: true,
                    lineWidth: 1.5
                )
            } else {
                RoundedRectangle(cornerRadius: 4)
                    .fill(.quaternary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: - Source Column

    private var sourceColumn: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(String(localized: "来源"), systemImage: "network")
                .font(.caption2)
                .foregroundStyle(.secondary)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if let serverLists = viewModel.taskDetail?.servers {
                        ForEach(serverLists, id: \.index) { list in
                            ForEach(Array(list.servers.enumerated()), id: \.offset) { _, server in
                                serverRow(server)
                            }
                        }
                    }

                    if let uris = viewModel.taskDetail?.uris, !uris.isEmpty {
                        ForEach(Array(uris.enumerated()), id: \.offset) { _, uri in
                            uriRow(uri)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
    }

    private func serverRow(_ server: Aria2ServerInfo) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Color.green)
                .frame(width: 5, height: 5)
            Text(domainFrom(server.currentUri))
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(server.currentUri)
            Spacer()
            Text(ByteCountFormatter.formattedSpeed(server.speed))
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.blue)
        }
    }

    private func uriRow(_ uri: Aria2URI) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(uri.status == "used" ? Color.green : Color.gray)
                .frame(width: 5, height: 5)
            Text(domainFrom(uri.uri))
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(uri.uri)
            Spacer()
            Text(uri.status == "used"
                 ? String(localized: "使用中")
                 : String(localized: "备用"))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - File / Path Column

    private var fileColumn: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(String(localized: "文件"), systemImage: "doc")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if let files = viewModel.taskDetail?.files, !files.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(files, id: \.index) { file in
                            fileInfoRow(file)
                        }
                    }
                }
            } else if let s = status {
                fileInfoFallback(s)
            }
        }
        .padding(.horizontal, 8)
    }

    private func fileInfoRow(_ file: Aria2File) -> some View {
        let name = (file.path as NSString).lastPathComponent
        let dir = (file.path as NSString).deletingLastPathComponent
        let total = Int64(file.length) ?? 0
        let completed = Int64(file.completedLength) ?? 0
        let progress = total > 0 ? Double(completed) / Double(total) : 0

        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                FileTypeIcon(fileName: name)
                    .frame(width: 12, height: 12)
                Text(name)
                    .font(.caption2)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .tint(.blue)

            HStack {
                Text(ByteCountFormatter.formatted(total))
                    .font(.system(size: 9))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                Spacer()
            }

            if !dir.isEmpty {
                Text(dir)
                    .font(.system(size: 9))
                    .foregroundStyle(.quaternary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .help(dir)
            }
        }
    }

    /// Fallback when getFiles hasn't returned yet
    private func fileInfoFallback(_ s: Aria2TaskStatus) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                FileTypeIcon(fileName: fileName)
                    .frame(width: 12, height: 12)
                Text(fileName)
                    .font(.caption2)
            }
            Text(ByteCountFormatter.formatted(s.totalBytes))
                .font(.system(size: 9))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
            if let dir = s.dir {
                Text(dir)
                    .font(.system(size: 9))
                    .foregroundStyle(.quaternary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer()
        }
    }

    // MARK: - Helpers

    private var fileName: String {
        guard let file = status?.files?.first, !file.path.isEmpty else {
            return status?.gid ?? "—"
        }
        return (file.path as NSString).lastPathComponent
    }

    private var primaryHost: String? {
        if let server = viewModel.taskDetail?.servers.first?.servers.first {
            return domainFrom(server.currentUri)
        }
        if let uri = viewModel.taskDetail?.uris.first(where: { $0.status == "used" }) {
            return domainFrom(uri.uri)
        }
        if let uri = viewModel.taskDetail?.uris.first {
            return domainFrom(uri.uri)
        }
        return nil
    }

    private func domainFrom(_ urlString: String) -> String {
        URL(string: urlString)?.host() ?? urlString
    }

    private func etaString(_ seconds: Double) -> String {
        let s = Int(seconds)
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \((s % 3600) / 60)m"
    }
}
