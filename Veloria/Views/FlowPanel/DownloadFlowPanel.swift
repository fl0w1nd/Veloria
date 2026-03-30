import SwiftUI

/// Collapsible bottom panel that shows either the global flow overview
/// or per-task detail, depending on the current selection.
struct DownloadFlowPanel: View {
    @Environment(DownloadFlowViewModel.self) private var viewModel
    let selectedGID: String?

    var body: some View {
        Group {
            if viewModel.isShowingDetail {
                TaskDetailFlowView()
            } else {
                GlobalFlowView()
            }
        }
        .frame(minHeight: 140, idealHeight: 180, maxHeight: 260)
        .background(.ultraThinMaterial)
        .task(id: selectedGID) {
            viewModel.selectTask(gid: selectedGID)
        }
        .onAppear {
            viewModel.isPanelVisible = true
            viewModel.selectTask(gid: selectedGID)
        }
        .onDisappear {
            viewModel.isPanelVisible = false
        }
    }
}
