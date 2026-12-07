import Foundation
import UIKit
import UserNotifications

/// 本地通知委托：App 在前台时也展示通知，点击通知跳转到对应会话。
final class LocalNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LocalNotifier()

    private override init() {
        super.init()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        if let raw = info["conversationId"] as? Int {
            NotificationCenter.default.post(
                name: .ocOpenConversation,
                object: nil,
                userInfo: ["conversationId": raw]
            )
        } else if let text = info["conversationId"] as? String, let id = Int(text) {
            NotificationCenter.default.post(
                name: .ocOpenConversation,
                object: nil,
                userInfo: ["conversationId": id]
            )
        }
        completionHandler()
    }

    /// 请求通知权限；结果只用于下次是否再提示，不影响主流程。
    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
    }
}

extension Notification.Name {
    static let ocOpenConversation = Notification.Name("oc.openConversation")
}
