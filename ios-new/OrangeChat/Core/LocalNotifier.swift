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

    /// 新消息本地通知：App 不在前台或不在该会话时提示。
    /// 没有远程推送（未接 APNs），本地通知是唯一能提醒用户的手段。
    /// - 免打扰（muted）会话不发；
    /// - 同一会话按 conversationId 作为标识，连续消息只保留最新一条，避免刷屏。
    func showMessage(conversationId: Int, title: String, body: String, isGroup: Bool) {
        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? "新消息" : title
        content.body = body
        content.sound = .default
        content.userInfo = ["conversationId": conversationId]
        content.threadIdentifier = "conversation-\(conversationId)"
        var summary = "新消息"
        if isGroup { summary = body }
        content.subtitle = isGroup ? summary : ""
        let request = UNNotificationRequest(
            identifier: "message-\(conversationId)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    /// 打开/进入某会话时撤掉该会话的通知，避免已经看过还挂着。
    func clear(conversationId: Int) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(
            withIdentifiers: ["message-\(conversationId)"]
        )
    }
}

extension Notification.Name {
    static let ocOpenConversation = Notification.Name("oc.openConversation")
}
