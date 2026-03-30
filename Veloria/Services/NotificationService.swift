import Foundation
import UserNotifications

/// Manages system notifications for download events.
enum NotificationService {
    private static let categoryIdentifier = "DOWNLOAD_COMPLETE"

    /// Request notification permissions on first use.
    static func requestPermission() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }

        let showAction = UNNotificationAction(
            identifier: "SHOW_IN_FINDER",
            title: String(localized: "在 Finder 中显示")
        )
        let category = UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [showAction],
            intentIdentifiers: []
        )
        center.setNotificationCategories([category])
    }

    /// Post a "download complete" notification, respecting user preferences.
    @MainActor
    static func notifyDownloadComplete(
        fileName: String,
        path: String,
        showNotification: Bool = true,
        playSound: Bool = true
    ) {
        guard showNotification else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "下载完成")
        content.body = fileName
        content.sound = playSound ? .default : nil
        content.categoryIdentifier = categoryIdentifier
        content.userInfo = ["filePath": path]

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
