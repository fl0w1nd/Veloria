import SwiftUI
import SwiftData

/// Root view hosting the sidebar navigation, main download list, and status bar.
struct ContentView: View {
    @State private var selectedFilter: SidebarFilter = .all
    @State private var searchText = ""
    @State private var selectedItems = Set<PersistentIdentifier>()

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selectedFilter)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
        } detail: {
            VStack(spacing: 0) {
                DownloadListView(
                    filter: selectedFilter,
                    searchText: $searchText,
                    selectedItems: $selectedItems
                )

                Divider()

                StatusBarView()
            }
        }
        .searchable(
            text: $searchText,
            placement: .toolbar,
            prompt: String(localized: "搜索下载")
        )
        .frame(minWidth: 800, minHeight: 500)
    }
}
