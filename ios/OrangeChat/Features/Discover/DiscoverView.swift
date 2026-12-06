import SwiftUI
import Foundation

@MainActor
struct DiscoverView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                NavigationLink(destination: MomentsView()) {
                    HStack(spacing: 11) {
                        discoverIcon("photo.on.rectangle.angled")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("朋友圈")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(OCTheme.text)
                            Text("看看好友们的新鲜事")
                                .font(.system(size: 11))
                                .foregroundColor(OCTheme.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer()
                        OCAvatar(
                            url: app.me?.avatar,
                            size: 28,
                            name: app.me?.displayName ?? ""
                        )
                        if app.unreadMomentNotifications > 0 {
                            OCBadge(count: app.unreadMomentNotifications)
                        } else if app.hasNewMoments {
                            OCBadge(count: 0, muted: true)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.5))
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 15)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(OCTheme.separator)
                    .frame(height: 0.5)
                    .padding(.leading, 66)

                NavigationLink(destination: InviteView().meNavigationBarVisible()) {
                    HStack(spacing: 11) {
                        discoverIcon("gift")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("邀请好友")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(OCTheme.text)
                            Text("邀请好友注册，领会员与靓号奖励")
                                .font(.system(size: 11))
                                .foregroundColor(OCTheme.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.5))
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text("发现更多有趣的人和事")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.top, 18)

                Text("橘子聊 v\(AppInfo.shortVersion)")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 22)

                Spacer(minLength: 0)
            }
            .padding(.top, 6)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("发现")
        .refreshable {
            await app.refreshMomentNotifications()
        }
        .task {
            await app.refreshMomentNotifications()
        }
    }

    private func discoverIcon(_ name: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(OCTheme.primary.opacity(0.12))
                .frame(width: 40, height: 40)
            Image(systemName: name)
                .font(.system(size: 22, weight: .medium))
                .foregroundColor(OCTheme.primary)
        }
    }
}
