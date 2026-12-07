import Foundation
import UIKit
import UserNotifications

final class LocalNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LocalNotifier()

    private let center = UNUserNotificationCenter.current()

    private override init() {
        super.init()
    }

    func configure() {
        center.delegate = self
    }

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await center.notificationSettings()
        return settings.authorizationStatus
    }

    /// 查询失败一律当作"已决定"，避免启动期因通知服务异常阻塞或闪退。
    func authorizationStatusSafe() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            center.getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    @MainActor
    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func show(title: String, body: String, identifier: String, conversationId: Int? = nil) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "orangechat-message"
        if let conversationId, conversationId > 0 {
            content.userInfo = ["conversationId": conversationId]
        }
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        center.add(request, withCompletionHandler: nil)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // 前台也展示横幅：非当前聊天的消息提醒不再被静默吞掉。
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let conversationId = (info["conversationId"] as? Int)
            ?? (info["conversationId"] as? NSNumber)?.intValue
            ?? Int((info["conversationId"] as? String) ?? "")
        if let conversationId, conversationId > 0 {
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .ocOpenConversation,
                    object: nil,
                    userInfo: ["conversationId": conversationId]
                )
            }
        }
        completionHandler()
    }
}
