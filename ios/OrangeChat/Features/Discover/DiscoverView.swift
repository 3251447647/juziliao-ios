import SwiftUI
import Foundation

@MainActor
struct DiscoverView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                NavigationLink(destination: MomentsView()) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(OCTheme.primary.opacity(0.12))
                                .frame(width: 38, height: 38)
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundColor(OCTheme.primary)
                        }
                        Text("朋友圈")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(OCTheme.text)
                        Spacer()
                        OCAvatar(
                            url: app.me?.avatar,
                            size: 28,
                            name: app.me?.displayName ?? ""
                        )
                        if app.hasNewMoments || app.unreadMomentNotifications > 0 {
                            OCDot()
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.5))
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 60)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(OCTheme.separator)
                    .frame(height: 0.5)
                    .padding(.leading, 66)

                NavigationLink(destination: InviteView().meNavigationBarVisible()) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(OCTheme.primary.opacity(0.12))
                                .frame(width: 38, height: 38)
                            Image(systemName: "gift")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundColor(OCTheme.primary)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("邀请好友")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(OCTheme.text)
                            Text("邀请好友注册，领会员与靓号奖励")
                                .font(.system(size: 11.5))
                                .foregroundColor(OCTheme.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.5))
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 60)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(OCTheme.separator)
                    .frame(height: 0.5)
                    .padding(.leading, 66)

                Spacer(minLength: 0)
            }
            .padding(.top, 6)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("发现")
        .task {
            await app.refreshMomentNotifications()
        }
    }
}
