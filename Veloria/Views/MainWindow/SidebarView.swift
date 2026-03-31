import SwiftUI
import SwiftData

/// Sidebar with status filters and file category groups.
struct SidebarView: View {
    @Binding var selection: SidebarFilter
    @Query(sort: \DownloadCategory.sortOrder) private var categories: [DownloadCategory]
    @Query private var allItems: [DownloadItem]

    private var activeCount: Int {
        allItems.filter {
            $0.status == .downloading || $0.status == .pending || $0.status == .queued
        }.count
    }

    private var completedCount: Int {
        allItems.filter { $0.status == .completed }.count
    }

    private var failedCount: Int {
        allItems.filter { $0.status == .failed }.count
    }

    private func itemCount(for categoryId: UUID) -> Int {
        allItems.filter { $0.category?.id == categoryId }.count
    }

    var body: some View {
        List(selection: $selection) {
            Section(String(localized: "下载")) {
                SidebarRow(
                    title: String(localized: "全部"),
                    icon: "tray.full.fill",
                    count: allItems.count,
                    tint: .primary,
                    tag: .all,
                    isSelected: selection == .all
                )
                SidebarRow(
                    title: String(localized: "下载中"),
                    icon: "arrow.down.circle.fill",
                    count: activeCount,
                    tint: .blue,
                    tag: .active,
                    isSelected: selection == .active
                )
                SidebarRow(
                    title: String(localized: "已完成"),
                    icon: "checkmark.circle.fill",
                    count: completedCount,
                    tint: .green,
                    tag: .completed,
                    isSelected: selection == .completed
                )
                SidebarRow(
                    title: String(localized: "失败"),
                    icon: "exclamationmark.triangle.fill",
                    count: failedCount,
                    tint: .red,
                    tag: .failed,
                    isSelected: selection == .failed
                )
            }

            Section(String(localized: "分类")) {
                ForEach(categories) { category in
                    SidebarRow(
                        title: category.name,
                        icon: category.iconName,
                        count: itemCount(for: category.id),
                        tint: categoryTint(for: category.iconName),
                        tag: .category(category.id),
                        isSelected: selection == .category(category.id)
                    )
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func categoryTint(for icon: String) -> Color {
        switch icon {
        case "film.fill": .purple
        case "music.note": .pink
        case "photo.fill": .orange
        case "doc.text.fill": .blue
        case "archivebox.fill": .brown
        case "app.gift.fill": .teal
        default: .secondary
        }
    }
}

// MARK: - SidebarRow

private struct SidebarRow: View {
    let title: String
    let icon: String
    let count: Int
    let tint: Color
    let tag: SidebarFilter
    let isSelected: Bool

    var body: some View {
        Label {
            HStack {
                Text(title)
                Spacer()
                if count > 0 {
                    Text("\(count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(tint)
                .symbolRenderingMode(.hierarchical)
                .symbolEffect(.bounce, options: .nonRepeating, value: isSelected)
        }
        .tag(tag)
    }
}
