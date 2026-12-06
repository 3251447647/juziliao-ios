import SwiftUI
import Foundation
import UIKit

private struct PermissionItem: Identifiable {
    let id: String
    let icon: String
    let title: String
    let detail: String

    init(icon: String, title: String, detail: String) {
        self.id = title
        self.icon = icon
        self.title = title
        self.detail = detail
    }
}

@MainActor
struct PermissionsPrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OCSectionCard {
                    NavigationLink(destination: FriendAddSettingsView()) {
                        entryRow(
                            icon: "person.badge.plus",
                            title: "加我为好友的方式",
                            subtitle: "验证方式 · 加我途径 · 在线状态 · 朋友圈范围"
                        )
                    }
                    .buttonStyle(.plain)

                    OCRowDivider(leading: 62)

                    NavigationLink(destination: BlacklistView()) {
                        entryRow(
                            icon: "hand.raised.fill",
                            title: "黑名单管理",
                            subtitle: "查看并解除已拉黑的用户"
                        )
                    }
                    .buttonStyle(.plain)

                    OCRowDivider(leading: 62)

                    NavigationLink(destination: PermissionsManagementView()) {
                        entryRow(
                            icon: "lock.shield.fill",
                            title: "权限管理",
                            subtitle: "相机 · 相册 · 麦克风 · 通知"
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                OCSectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("隐私说明")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(OCTheme.text)
                        Text("我们只在你使用对应功能时申请必要权限，聊天内容仅用于消息同步，不会用于其他用途。关闭权限后，相关功能将不可用。")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)

                Spacer(minLength: 20)
            }
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("权限与隐私")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
    }

    private func entryRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(OCTheme.gradient)
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
            }
            .shadow(color: OCTheme.primary.opacity(0.28), radius: 7, x: 0, y: 3)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 14)
        .frame(height: 68)
        .contentShape(Rectangle())
    }
}

@MainActor
struct PermissionsManagementView: View {
    @Environment(\.openURL) private var openURL

    private let items: [PermissionItem] = [
        PermissionItem(icon: "camera", title: "相机", detail: "拍摄头像、发送照片与扫描二维码"),
        PermissionItem(icon: "photo", title: "相册", detail: "选择头像、发送图片与保存二维码"),
        PermissionItem(icon: "mic", title: "麦克风", detail: "录制并发送语音消息"),
        PermissionItem(icon: "bell", title: "通知", detail: "接收新消息与好友申请提醒")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                OCSectionCard {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: item.icon)
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(OCTheme.primary)
                                .frame(width: 26, height: 26)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                                Text(item.detail)
                                    .font(.system(size: 12))
                                    .foregroundColor(OCTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        if item.id != items.last?.id {
                            OCRowDivider(leading: 54)
                        }
                    }
                }
                .padding(.horizontal, 16)

                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                } label: {
                    Text("前往系统设置")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)

                Text("权限由系统统一管理，关闭后仅影响对应功能，不会删除已发送或已接收的消息。")
                    .font(.system(size: 11.5))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 24)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 20)
            }
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("权限管理")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
    }
}
