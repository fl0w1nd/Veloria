import SwiftUI

/// Per-task detail view: header with progress bar,
/// and a two-column lower section (speed chart + piece map | metadata grid).
struct TaskDetailFlowView: View {
    @Environment(DownloadFlowViewModel.self) private var viewModel

    private var status: Aria2TaskStatus? { viewModel.taskDetail?.status }
    private var statusKind: DownloadStatus? { status?.downloadStatus }

    /// Effective total bytes: prefer aria2 live data, fall back to DownloadItem.
    private var effectiveTotalBytes: Int64 {
        viewModel.effectiveSelectedTotalBytes(
            liveTotal: status?.totalBytes ?? 0,
            status: statusKind
        )
    }

    /// Effective completed bytes: prefer aria2 live data, fall back to DownloadItem.
    private var effectiveCompletedBytes: Int64 {
        viewModel.effectiveSelectedCompletedBytes(
            liveCompleted: status?.completedBytes ?? 0,
            status: statusKind
        )
    }

    private var effectiveProgress: Double {
        guard effectiveTotalBytes > 0 else { return 0 }
        return Double(effectiveCompletedBytes) / Double(effectiveTotalBytes)
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                headerArea
                    .padding(.top, 12)

                Divider()
                
                speedChart
                    .frame(minHeight: 100, idealHeight: 140)

                if let detail = viewModel.taskDetail,
                   let bitfield = detail.bitfield,
                   !bitfield.isEmpty,
                   detail.pieceCount > 0
                {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(String(localized: "分片地图"), systemImage: "square.grid.3x3")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
            
                        PieceMapView(
                            bitfield: bitfield,
                            totalPieces: detail.pieceCount,
                            cellSize: 3,
                            spacing: 1
                        )
                        .frame(height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }

                Divider()

                detailsSection

                Divider()

                fileSection

                if !serverLists.isEmpty {
                    Divider()

                    serverSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
    }

    // MARK: - Header Area

    private var headerArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Title row
            HStack(spacing: 8) {
                FileTypeIcon(fileName: fileName)
                    .frame(width: 24, height: 24)

                Text(fileName)
                    .font(.headline)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            // Connection & Source row
            if let s = status {
                headerSubline(s)
            }
            
            // Progress bar
            if let s = status {
                if effectiveTotalBytes > 0 {
                    ProgressView(value: effectiveProgress)
                        .progressViewStyle(.linear)
                        .tint(progressColor(for: s.downloadStatus))
                        .padding(.top, 2)
                }

                HStack {
                    DownloadStatusBadge(status: s.downloadStatus)
                        .scaleEffect(0.9, anchor: .leading)
                    Spacer()
                    headerMetrics(s)
                }
            }
        }
    }

    private func headerMetrics(_ s: Aria2TaskStatus) -> some View {
        HStack(spacing: 8) {
            Text(formattedPercent(Int(effectiveProgress * 100)))
                .font(.caption)
                .fontWeight(.medium)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())

            if s.speed > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 8))
                    Text(ByteCountFormatter.formattedSpeed(s.speed))
                        .contentTransition(.numericText())
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.blue)
            }

            if s.uploadSpeedValue > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 8))
                    Text(ByteCountFormatter.formattedSpeed(s.uploadSpeedValue))
                        .contentTransition(.numericText())
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.green)
            }

            if s.totalBytes > 0, s.speed > 0 {
                let eta = Double(s.totalBytes - s.completedBytes) / Double(s.speed)
                Text(String(format: String(localized: "ETA %@"), etaString(eta)))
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
            parts.append(
                String(
                    format: String(localized: "%@ 连接"),
                    "\(s.connectionCount)"
                )
            )
            let sizeText = formattedRatio(
                ByteCountFormatter.formatted(effectiveCompletedBytes),
                ByteCountFormatter.formatted(effectiveTotalBytes)
            )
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
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    // MARK: - Modules

    private var speedChart: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Label(String(localized: "速度"), systemImage: "chart.xyaxis.line")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer()

                if viewModel.selectedTaskPeakSpeed > 0 {
                    Text(
                        String(
                            format: String(localized: "⤒ %@"),
                            ByteCountFormatter.formattedSpeed(viewModel.selectedTaskPeakSpeed)
                        )
                    )
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }

            if let buffer = viewModel.selectedTaskSpeedBuffer {
                SparklineChart(
                    data: buffer.points,
                    lineColor: .blue,
                    showGradient: true,
                    lineWidth: 1.5,
                    secondaryData: viewModel.selectedTaskUploadSpeedBuffer?.points,
                    secondaryColor: .green,
                    showPeakLine: viewModel.selectedTaskPeakSpeed > 0,
                    peakValue: Double(viewModel.selectedTaskPeakSpeed)
                )
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .fill(.quaternary.opacity(0.3))
            }
        }
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(String(localized: "详细信息"), systemImage: "info.circle")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)

            if let s = status {
                metadataGrid(s)
            }
        }
    }

    @ViewBuilder
    private func metadataGrid(_ s: Aria2TaskStatus) -> some View {
        MetadataRow(
            label: String(localized: "大小"),
            value: ByteCountFormatter.formatted(effectiveTotalBytes),
            icon: "doc"
        )

        MetadataRow(
            label: String(localized: "已下载"),
            value: ByteCountFormatter.formatted(effectiveCompletedBytes),
            icon: "arrow.down.to.line"
        )

        if s.uploadedBytes > 0 {
            MetadataRow(
                label: String(localized: "已上传"),
                value: ByteCountFormatter.formatted(s.uploadedBytes),
                icon: "arrow.up.to.line",
                valueColor: .green
            )
        }

        if let detail = viewModel.taskDetail, detail.pieceCount > 0 {
            let completed = detail.bitfield.map { BitfieldParser.completedCount($0, totalPieces: detail.pieceCount) } ?? 0
            MetadataRow(
                label: String(localized: "分片"),
                value: formattedRatio("\(completed)", "\(detail.pieceCount)"),
                icon: "square.grid.3x3"
            )

            if detail.pieceLength > 0 {
                MetadataRow(
                    label: String(localized: "分片大小"),
                    value: ByteCountFormatter.formatted(detail.pieceLength),
                    icon: "square.split.1x2"
                )
            }
        }

        MetadataRow(
            label: String(localized: "连接数"),
            value: "\(s.connectionCount)",
            icon: "network"
        )

        if s.seedersCount > 0 {
            MetadataRow(
                label: String(localized: "做种节点"),
                value: "\(s.seedersCount)",
                icon: "person.2",
                valueColor: .green
            )
        }

        if let dir = s.dir {
            MetadataRow(
                label: String(localized: "路径"),
                value: dir,
                icon: "folder"
            )
        }

        if let host = primaryHost {
            MetadataRow(
                label: String(localized: "来源"),
                value: host,
                icon: "globe"
            )
        }

        if let proxyAlias = viewModel.selectedTaskProxyAlias {
            MetadataRow(
                label: String(localized: "代理"),
                value: proxyAlias,
                icon: "network.badge.shield.half.filled",
                valueColor: .primary
            )
        }

        if let hash = s.infoHash, !hash.isEmpty {
            MetadataRow(
                label: String(localized: "Hash"),
                value: String(hash.prefix(16)) + "…",
                icon: "number"
            )
        }

        if let errorCode = s.errorCode, errorCode != "0",
           let errorMsg = s.errorMessage
        {
            MetadataRow(
                label: String(localized: "错误"),
                value: "[\(errorCode)] \(errorMsg)",
                icon: "exclamationmark.triangle",
                valueColor: .red
            )
        }
    }

    // MARK: - Server Section

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(String(localized: "连接"), systemImage: "server.rack")
                .font(.caption2)
                .foregroundStyle(.secondary)

            ForEach(serverLists, id: \.index) { list in
                ForEach(Array(list.servers.enumerated()), id: \.offset) { _, server in
                    serverRow(server)
                }
            }
        }
    }

    // MARK: - File Section

    @ViewBuilder
    private var fileSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(String(localized: "文件"), systemImage: "doc.on.doc")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if let files = viewModel.taskDetail?.files, !files.isEmpty {
                ForEach(files, id: \.index) { file in
                    fileInfoRow(file)
                }
            } else if let s = status {
                fileInfoFallback(s)
            }
        }
    }

    private func fileInfoRow(_ file: Aria2File) -> some View {
        let fileCount = viewModel.taskDetail?.files.count ?? 1
        let name = (file.path as NSString).lastPathComponent
        let dir = (file.path as NSString).deletingLastPathComponent
        let total = viewModel.effectiveFileTotalBytes(
            liveTotal: Int64(file.length) ?? 0,
            fileCount: fileCount,
            status: statusKind
        )
        let completed = min(
            viewModel.effectiveFileCompletedBytes(
                liveCompleted: Int64(file.completedLength) ?? 0,
                fileCount: fileCount,
                status: statusKind
            ),
            total > 0 ? total : .max
        )
        let progress = total > 0 ? Double(completed) / Double(total) : 0

        return VStack(alignment: .leading, spacing: 2) {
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

            HStack(spacing: 4) {
                Text(formattedRatio(ByteCountFormatter.formatted(completed), ByteCountFormatter.formatted(total)))
                    .font(.system(size: 9))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)

                Spacer()

                Text(formattedPercent(Int(progress * 100)))
                    .font(.system(size: 9))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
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
        .padding(.vertical, 2)
    }

    private func fileInfoFallback(_ s: Aria2TaskStatus) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                FileTypeIcon(fileName: fileName)
                    .frame(width: 12, height: 12)
                Text(fileName)
                    .font(.caption2)
            }

            Text(
                formattedRatio(
                    ByteCountFormatter.formatted(effectiveCompletedBytes),
                    ByteCountFormatter.formatted(effectiveTotalBytes)
                )
            )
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
        }
    }

    private func serverRow(_ server: Aria2ServerInfo) -> some View {
        let isActive = status?.downloadStatus == .downloading

        return HStack(spacing: 4) {
            Circle()
                .fill(isActive && server.speed > 0 ? Color.green : Color.gray)
                .frame(width: 5, height: 5)
            Text(domainFrom(server.currentUri))
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(server.currentUri)
            Spacer()
            if isActive {
                Text(ByteCountFormatter.formattedSpeed(server.speed))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.blue)
            } else {
                Text(String(localized: "已暂停"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Helpers

    private func progressColor(for status: DownloadStatus) -> Color {
        switch status {
        case .downloading: .blue
        case .completed: .green
        case .failed: .red
        case .paused: .orange
        default: .blue
        }
    }

    private var fileName: String {
        guard let file = status?.files?.first, !file.path.isEmpty else {
            return viewModel.selectedTaskTitle ?? status?.gid ?? "—"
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

    /// Server connection lists — only from getServers data (or its cache).
    /// Never falls back to getUris because URI "used"/"waiting" semantics
    /// are unrelated to active connections and produce misleading labels.
    private var serverLists: [Aria2ServerList] {
        viewModel.taskDetail?.servers.filter { !$0.servers.isEmpty } ?? []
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

    private func formattedPercent(_ value: Int) -> String {
        String(format: String(localized: "%@%%"), "\(value)")
    }

    private func formattedRatio(_ lhs: String, _ rhs: String) -> String {
        String(format: String(localized: "%@/%@"), lhs, rhs)
    }
}
