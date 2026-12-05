import SwiftUI
import Foundation
import UIKit

/// 首次启动的隐私保护指引：未同意前挡住登录入口，需明确选择。
@MainActor
struct PrivacyConsentView: View {
    var onAgree: () -> Void
    var onExit: () -> Void

    private struct Point: Identifiable {
        let id: Int
        let icon: String
        let title: String
        let detail: String
    }

    private let points: [Point] = [
        Point(
            id: 0,
            icon: "person.crop.circle",
            title: "昵称与头像",
            detail: "用于在聊天、群聊和通讯录中展示你的身份。"
        ),
        Point(
            id: 1,
            icon: "photo",
            title: "相册图片",
            detail: "仅在你主动选择时读取，用于发送图片或设置头像。"
        ),
        Point(
            id: 2,
            icon: "mic",
            title: "麦克风与相机",
            detail: "仅在语音/视频通话、拍摄和扫码时使用。"
        )
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(OCTheme.gradient)
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(width: 56, height: 56)

                Text("橘子聊隐私保护指引")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(OCTheme.text)
                    .multilineTextAlignment(.center)
                    .padding(.top, 14)

                Text("我们重视你的个人信息保护。使用橘子聊前，请了解以下必要权限的用途：")
                    .font(.system(size: 12.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                VStack(spacing: 12) {
                    ForEach(points) { point in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: point.icon)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(OCTheme.primary)
                                .frame(width: 24, height: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(point.title)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundColor(OCTheme.text)
                                Text(point.detail)
                                    .font(.system(size: 12))
                                    .foregroundColor(OCTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(14)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 14)

                Button(action: onAgree) {
                    Text("同意并继续")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(OCTheme.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(OCPressButtonStyle())
                .padding(.top, 18)

                Button(action: onExit) {
                    Text("不同意并退出")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                }
                .buttonStyle(.plain)
                .padding(.top, 6)

                Text("你可以稍后在「我的 - 设置 - 关于」中查看完整的《用户协议》和《隐私政策》。")
                    .font(.system(size: 10.5))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 22)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: Color.black.opacity(0.2), radius: 24, x: 0, y: 10)
            .padding(.horizontal, 24)
        }
    }
}

/// 通知授权前的自绘说明：同意后再触发系统弹窗，避免首启直接弹系统框。
@MainActor
struct NotificationPermissionPrompt: View {
    var onLater: () -> Void
    var onEnable: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(OCTheme.primary.opacity(0.14))
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(OCTheme.primary)
                }
                .frame(width: 64, height: 64)

                Text("开启消息通知")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(OCTheme.text)
                    .padding(.top, 14)

                Text("开启后，新消息、好友申请和群通知才能及时提醒你。你也可以稍后在系统设置中随时关闭。")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                HStack(spacing: 10) {
                    Button(action: onLater) {
                        Text("暂不开启")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(OCTheme.fieldBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(OCPressButtonStyle())

                    Button(action: onEnable) {
                        Text("去开启")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(OCTheme.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(OCPressButtonStyle())
                }
                .padding(.top, 18)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 22)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: Color.black.opacity(0.2), radius: 24, x: 0, y: 10)
            .padding(.horizontal, 32)
        }
    }
}
