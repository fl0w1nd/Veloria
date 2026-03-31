import Foundation

/// Sidebar filter options for the download list.
enum SidebarFilter: Hashable, Sendable {
    case all
    case active
    case waiting
    case completed
    case failed
    case category(UUID)

    var displayName: String {
        switch self {
        case .all: String(localized: "全部")
        case .active: String(localized: "下载中")
        case .waiting: String(localized: "等待中")
        case .completed: String(localized: "已完成")
        case .failed: String(localized: "失败")
        case .category: String(localized: "分类")
        }
    }

    var iconName: String {
        switch self {
        case .all: "arrow.down.to.line.circle.fill"
        case .active: "arrow.down.circle.fill"
        case .waiting: "pause.circle.fill"
        case .completed: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .category: "folder.fill"
        }
    }
}
