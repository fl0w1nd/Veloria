import SwiftUI
import SwiftData

/// Sidebar with status filters and file category groups.
struct SidebarView: View {
    @Binding var selection: SidebarFilter
    @Query(sort: \DownloadCategory.sortOrder) private var categories: [DownloadCategory]

    var body: some View {
        List(selection: $selection) {
            Section(String(localized: "下载")) {
                SidebarRow(
                    title: String(localized: "全部"),
                    icon: "arrow.down.to.line.circle.fill",
                    tag: .all
                )
                SidebarRow(
                    title: String(localized: "下载中"),
                    icon: "arrow.down.circle.fill",
                    tag: .active
                )
                SidebarRow(
                    title: String(localized: "已完成"),
                    icon: "checkmark.circle.fill",
                    tag: .completed
                )
                SidebarRow(
                    title: String(localized: "失败"),
                    icon: "exclamationmark.triangle.fill",
                    tag: .failed
                )
            }

            Section(String(localized: "分类")) {
                ForEach(categories) { category in
                    SidebarRow(
                        title: category.name,
                        icon: category.iconName,
                        tag: .category(category.id)
                    )
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(String(localized: "Veloria"))
    }
}

// MARK: - SidebarRow

private struct SidebarRow: View {
    let title: String
    let icon: String
    let tag: SidebarFilter

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: icon)
                .symbolRenderingMode(.multicolor)
        }
        .tag(tag)
    }
}
