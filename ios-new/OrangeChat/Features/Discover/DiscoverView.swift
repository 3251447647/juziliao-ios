import SwiftUI

/// 发现：朋友圈、邀请好友。
/// 结构对齐 Android `DiscoverScreen`：顶栏「发现」+ 下拉刷新 + 只有两个整条白色入口卡
/// （朋友圈整条卡片，邀请好友上方留 10 间距），页尾一句说明 + 版本号。没有搜索框与扫码入口。
struct DiscoverView: View {
    @EnvironmentObject private var app: AppState

    private var notificationUnread: Int { app.momentNotificationUnread }
    private var momentDot: Bool { app.momentNewCount > 0 }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                momentsCard

                inviteRow
                    .background(OCTheme.card)
                    .padding(.top, 10)

                Text("发现更多有趣的人和事")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)

                Text("橘子聊 v\(AppInfo.shortVersion)")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    .padding(.bottom, 22)
            }
        }
        .background(OCTheme.background)
        .navigationTitle("发现")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await app.refreshMomentNotifications()
        }
        .task {
            await app.refreshMomentNotifications()
        }
    }

    // MARK: - 朋友圈

    private var momentsCard: some View {
        NavigationLink {
            MomentsView()
        } label: {
            HStack(spacing: 11) {
                OCIconSquare(
                    icon: "photo.on.rectangle",
                    tint: OCTheme.orange,
                    size: 40,
                    corner: 13,
                    iconSize: 23,
                    fill: OCTheme.orangeSoft
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("朋友圈")
                        .font(OCFont.titleMedium)
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Text("看看好友们的新鲜事")
                        .font(OCFont.captionSmall)
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let me = app.me {
                    OCAvatar(
                        url: me.avatar,
                        size: 30,
                        corner: 15,
                        name: me.displayName
                    )
                }
                if notificationUnread > 0 {
                    OCCountBadge(count: notificationUnread)
                        .padding(.leading, 6)
                } else if momentDot {
                    OCBadgeDot()
                        .padding(.leading, 6)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 18)
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded {
            app.clearMomentDot()
        })
        .background(OCTheme.card)
    }

    // MARK: - 邀请好友

    private var inviteRow: some View {
        NavigationLink {
            MeInviteView()
        } label: {
            HStack(spacing: 11) {
                OCIconSquare(
                    icon: "gift.fill",
                    tint: OCTheme.orange,
                    size: 40,
                    corner: 13,
                    iconSize: 23,
                    fill: OCTheme.orangeSoft
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("邀请好友")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Text("邀请好友注册，领会员与靓号奖励")
                        .font(OCFont.captionSmall)
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 18)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
