import SwiftUI
import SwiftData

/// Root view hosting the sidebar navigation and main download list.
struct ContentView: View {
    @State private var selectedFilter: SidebarFilter = .all
    @State private var searchText = ""

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selectedFilter)
        } detail: {
            DownloadListView(
                filter: selectedFilter,
                searchText: $searchText
            )
        }
        .searchable(
            text: $searchText,
            placement: .toolbar,
            prompt: String(localized: "搜索下载")
        )
        .frame(minWidth: 800, minHeight: 500)
    }
}
