import SwiftUI
import SwiftData

/// Sidebar with status filters and file category groups.
///
/// Status counts come from `DownloadRuntimeStore` (real-time).
/// Category list comes from SwiftData `@Query` (low-frequency, structural data).
struct SidebarView: View {
    @Binding var selection: SidebarFilter
    @Query(sort: \DownloadCategory.sortOrder) private var categories: [DownloadCategory]
    @Environment(DownloadRuntimeStore.self) private var runtimeStore

    private var allCount: Int { runtimeStore.taskCount }

    private var activeCount: Int {
        runtimeStore.tasks.values.filter {
            $0.status == .downloading || $0.status == .pending || $0.status == .queued
        }.count
    }

    private var completedCount: Int {
        runtimeStore.tasks.values.filter { $0.status == .completed }.count
    }

    private var waitingCount: Int {
        runtimeStore.tasks.values.filter { $0.status == .paused }.count
    }

    private var failedCount: Int {
        runtimeStore.tasks.values.filter { $0.status == .failed }.count
    }

    private func itemCount(for categoryId: UUID) -> Int {
        runtimeStore.tasks.values.filter { $0.categoryID == categoryId }.count
    }

    var body: some View {
        List(selection: $selection) {
            Section(String(localized: "下载")) {
                SidebarRow(
                    title: String(localized: "全部"),
                    icon: "tray.full.fill",
                    count: allCount,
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
                    title: String(localized: "等待中"),
                    icon: "pause.circle.fill",
                    count: waitingCount,
                    tint: .orange,
                    tag: .waiting,
                    isSelected: selection == .waiting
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
    @State private var animationTrigger = 0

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
                .symbolEffect(.bounce, options: .nonRepeating, value: animationTrigger)
        }
        .tag(tag)
        .onChange(of: isSelected) { _, newValue in
            guard newValue else { return }
            animationTrigger += 1
        }
    }
}
