import SwiftUI
import UIKit
import UserNotifications

/// 群通话 / 群会议进行中横幅：对齐 Android `LiveSessionBanner`。
/// 品牌渐变底、白色圆点 7、图标 15、文案 12.5 SemiBold、右侧「加入」白底橙字胶囊（12 Bold，12/5）。
struct LiveSessionBanner: View {
    let title: String
    let isCall: Bool
    let onJoin: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Circle()
                .fill(Color.white)
                .frame(width: 7, height: 7)
            Spacer().frame(width: 7)
            Image(systemName: isCall ? "phone.fill" : "video.fill")
                .font(OCFont.regular(15))
                .foregroundColor(.white)
                .frame(width: 15, height: 15)
            Spacer().frame(width: 6)
            Text(isCall
                 ? "群通话中 · " + (title.isEmpty ? "群成员" : title)
                 : "会议直播中 · " + (title.isEmpty ? "群会议" : title))
                .font(OCFont.semibold(12.5))
                .foregroundColor(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer().frame(width: 8)
            Button(action: onJoin) {
                Text("加入")
                    .font(OCFont.bold(12))
                    .foregroundColor(OCTheme.orangeDeep)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(OCTheme.gradient)
    }
}

/// 群状态横幅：对齐 Android `GroupAlertBanner`（危险 10% 红底 / 普通橙柔底，行内 14/8，11.5/17）。
struct GroupAlertBanner: View {
    let text: String
    var danger: Bool = false
    var actionText: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 0) {
            Text(text)
                .font(OCFont.regular(11.5))
                .lineSpacing(17 - 11.5 - 2)
                .foregroundColor(danger ? OCTheme.danger : OCTheme.orangeDeep)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let actionText, let onAction {
                Spacer().frame(width: 8)
                Button(action: onAction) {
                    Text(actionText)
                        .font(OCFont.semibold(11.5))
                        .foregroundColor(OCTheme.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(danger ? OCTheme.danger.opacity(0.10) : OCTheme.orangeSoft)
    }
}

/// 通知权限未开启横幅：对齐 Android `NotificationOffBanner`
/// （橙柔底、行内 start14 end6 上下7、铃铛 15、文案 12、「去开启」12 SemiBold、右侧 28 关闭钮）。
struct NotificationOffBanner: View {
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "bell.slash.fill")
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.orangeDeep)
                .frame(width: 15, height: 15)
            Spacer().frame(width: 6)
            Text("通知权限未开启，点此开启")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.orangeDeep)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpenSettings)
            Button(action: onOpenSettings) {
                Text("去开启")
                    .font(OCFont.semibold(12))
                    .foregroundColor(OCTheme.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭提醒")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .background(OCTheme.orangeSoft)
        .contentShape(Rectangle())
    }
}

/// 发送失败提示条：保留原文，一键重新发送，避免弱网时消息彻底丢失。
struct SendFailedBanner: View {
    let onRetry: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.danger)
                .frame(width: 15, height: 15)
            Spacer().frame(width: 6)
            Text("消息未发送成功，内容已保留")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.danger)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onRetry) {
                Text("重发")
                    .font(OCFont.semibold(12))
                    .foregroundColor(OCTheme.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭提醒")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .background(OCTheme.dangerSoftFill)
        .contentShape(Rectangle())
    }
}

/// 系统通知授权状态：对齐 Android `NotificationAccess.enabled`。
enum OCPushAuthorization {
    static func isEnabled() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        default:
            return false
        }
    }

    /// 未授权时先弹系统授权，用户拒绝后跳 App 设置页（同首页横幅逻辑）。
    static func openSettings() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            DispatchQueue.main.async {
                if settings.authorizationStatus == .notDetermined {
                    center.requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
                } else if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
        }
    }
}
