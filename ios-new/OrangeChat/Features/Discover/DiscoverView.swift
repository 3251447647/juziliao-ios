import SwiftUI

/// 发现：朋友圈、邀请好友。
/// 对齐 Android `DiscoverScreen`：整行白色卡片、40dp 图标块、页面底部说明与版本号。
struct DiscoverView: View {
    @EnvironmentObject private var app: AppState

    private var notificationUnread: Int { app.momentNotificationUnread }
    private var momentDot: Bool { app.momentNewCount > 0 }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                momentsRow
                    .background(OCTheme.card)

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

    private var momentsRow: some View {
        NavigationLink {
            MomentsView()
        } label: {
            OCFeatureRow(
                icon: "photo.on.rectangle",
                tint: OCTheme.orange,
                title: "朋友圈",
                subtitle: "看看好友们的新鲜事"
            ) {
                if let me = app.me {
                    OCAvatar(
                        url: me.avatar,
                        size: 30,
                        corner: 15,
                        name: me.displayName,
                        vipLevel: 0,
                        pretty: false
                    )
                }
                if notificationUnread > 0 {
                    OCCountBadge(count: notificationUnread)
                } else if momentDot {
                    OCBadgeDot()
                }
            }
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded {
            app.clearMomentDot()
        })
    }

    // MARK: - 邀请好友

    private var inviteRow: some View {
        NavigationLink {
            InviteView()
        } label: {
            OCFeatureRow(
                icon: "gift.fill",
                tint: OCTheme.orange,
                title: "邀请好友",
                subtitle: "邀请好友注册，领会员与靓号奖励",
                titleWeight: .medium
            )
        }
        .buttonStyle(.plain)
    }
}

/// 邀请好友：展示邀请码 / 邀请链接，可复制。
/// 对齐 Android `InviteScreen`：奶油底奖励横幅 + 分组卡片 + 底部胶囊按钮。
struct InviteView: View {
    @EnvironmentObject private var app: AppState
    @State private var code = ""
    @State private var link = ""
    @State private var loading = true

    private struct Summary: Decodable {
        var code: String?
        var link: String?
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                banner

                OCSectionCard(corner: OCTheme.cardRadius) {
                    VStack(spacing: 0) {
                        if loading {
                            OCLoadingView(text: "正在获取邀请信息…")
                        } else {
                            valueRow(title: "我的邀请码", value: code.isEmpty ? "暂未获取" : code)
                            OCDivider(inset: 16)
                            valueRow(title: "邀请链接", value: link.isEmpty ? "暂未获取" : link)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Button {
                    UIPasteboard.general.string = code
                    app.showToast("邀请码已复制")
                } label: {
                    Text("复制邀请码")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(OCTheme.gradient)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(code.isEmpty)
                .opacity(code.isEmpty ? 0.55 : 1)

                Button {
                    UIPasteboard.general.string = link
                    app.showToast("邀请链接已复制")
                } label: {
                    Text("复制邀请链接")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.orangeDeep)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(OCTheme.orangeSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(link.isEmpty)
                .opacity(link.isEmpty ? 0.55 : 1)
            }
            .padding(14)
        }
        .background(OCTheme.background)
        .navigationTitle("邀请好友")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
    }

    private var banner: some View {
        VStack(spacing: 8) {
            Image(systemName: "gift.fill")
                .font(.system(size: 34))
                .foregroundColor(OCTheme.gold)
            Text("邀请好友加入橘子聊")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(OCTheme.creamInk)
            Text("填写你的邀请码注册，好友自动成为你的好友")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.creamMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(OCTheme.creamSurface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(OCTheme.creamBorder, lineWidth: 1)
        )
    }

    private func valueRow(title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 14))
                .foregroundColor(OCTheme.text)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func load() async {
        do {
            let summary: Summary = try await APIClient.shared.get("/invite/summary")
            code = (summary.code ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            link = (summary.link ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if code.isEmpty, let orange = app.me?.orangeId {
                code = orange
            }
        } catch {
            if let orange = app.me?.orangeId {
                code = orange
            }
        }
        loading = false
    }
}
