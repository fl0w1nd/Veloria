import SwiftUI

/// Collapsible bottom panel that shows either the global flow overview
/// or per-task detail, depending on the current selection.
///
/// Both child views are kept alive in a ZStack to avoid structural
/// view-tree swaps that cause flicker on rapid selection changes.
struct DownloadFlowPanel: View {
    @Environment(DownloadFlowViewModel.self) private var viewModel

    private var showDetail: Bool { viewModel.isShowingTaskDetail }

    var body: some View {
        ZStack {
            GlobalFlowView()
                .opacity(showDetail ? 0 : 1)
                .allowsHitTesting(!showDetail)

            TaskDetailFlowView()
                .opacity(showDetail ? 1 : 0)
                .allowsHitTesting(showDetail)
        }
        .frame(minHeight: 160, idealHeight: 220, maxHeight: 320)
        .background(.ultraThinMaterial)
    }
}
