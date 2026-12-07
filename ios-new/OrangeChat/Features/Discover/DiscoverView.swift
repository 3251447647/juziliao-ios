import SwiftUI

/// 发现：朋友圈、邀请好友、扫一扫入口。
struct DiscoverView: View {
    @EnvironmentObject private var app: AppState
    @State private var showScanner = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                OCSectionCard {
                    navigationRow(destination: { GlobalSearchView() }, label: { searchLabel })
                }

                OCSectionCard {
                    VStack(spacing: 0) {
                        navigationRow(destination: { MomentsView() }, label: { momentsLabel })
                        OCDivider()
                        navigationRow(destination: { InviteView() }, label: { inviteLabel })
                    }
                }

                OCSectionCard {
                    Button {
                        showScanner = true
                    } label: {
                        OCIconRow(icon: "qrcode.viewfinder", title: "扫一扫", subtitle: "扫描二维码，添加好友或加入群聊")
                    }
                    .buttonStyle(.plain)
                }

                Text("发现更多有趣的人和事")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 8)

                Text("橘子聊 v\(AppInfo.shortVersion)")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.tertiaryText)
                    .padding(.bottom, 16)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .background(OCTheme.background)
        .navigationTitle("发现")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showScanner) {
            ScannerView(
                onResult: { result in
                    handleScan(result)
                },
                onCancel: {
                    showScanner = false
                }
            )
        }
    }

    private var searchLabel: some View {
        OCIconRow(
            icon: "magnifyingglass",
            title: "搜索",
            subtitle: "查找好友、群聊与聊天记录"
        )
    }

    private var momentsLabel: some View {
        OCIconRow(icon: "photo.stack.fill", title: "朋友圈", subtitle: "看看好友们的新鲜事") {
            if let me = app.me {
                OCAvatar(url: me.avatar, size: 30, name: me.displayName)
            }
        }
    }

    private var inviteLabel: some View {
        OCIconRow(
            icon: "gift.fill",
            tint: OCTheme.gold,
            title: "邀请好友",
            subtitle: "邀请好友注册，领会员与靓号奖励"
        )
    }

    @ViewBuilder
    private func navigationRow<Destination: View, Label: View>(
        @ViewBuilder destination: () -> Destination,
        @ViewBuilder label: () -> Label
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            label()
        }
        .buttonStyle(.plain)
    }

    private func handleScan(_ value: String) {
        showScanner = false
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if let userId = Self.userId(from: text) {
            app.showToast("已识别用户，可在通讯录「添加朋友」中查找 \(userId)")
            return
        }
        if let groupId = Self.groupId(from: text) {
            app.showToast("已识别群聊 \(groupId)，可在「添加朋友」中搜索群号加入")
            return
        }
        app.showToast(text.isEmpty ? "未识别到有效二维码" : "扫描结果：\(text)")
    }

    private static func userId(from text: String) -> Int? {
        let lower = text.lowercased()
        guard let range = lower.range(of: "user/") ?? lower.range(of: "uid=") else { return nil }
        return Int(lower[range.upperBound...].prefix { $0.isNumber })
    }

    private static func groupId(from text: String) -> Int? {
        let lower = text.lowercased()
        guard let range = lower.range(of: "group/") ?? lower.range(of: "gid=") else { return nil }
        return Int(lower[range.upperBound...].prefix { $0.isNumber })
    }
}

/// 邀请好友：展示邀请码 / 邀请链接，可复制。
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
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    Image(systemName: "gift.fill")
                        .font(.system(size: 34))
                        .foregroundColor(OCTheme.gold)
                    Text("邀请好友加入橘子聊")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Text("填写你的邀请码注册，好友自动成为你的好友")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 12)

                OCSectionCard {
                    VStack(spacing: 12) {
                        if loading {
                            OCLoadingView()
                        } else {
                            captionRow(title: "我的邀请码", value: code.isEmpty ? "暂未获取" : code)
                            captionRow(title: "邀请链接", value: link.isEmpty ? "暂未获取" : link)
                        }
                    }
                    .padding(16)
                }

                VStack(spacing: 10) {
                    OCPrimaryButton(title: "复制邀请码", enabled: !code.isEmpty) {
                        UIPasteboard.general.string = code
                        app.showToast("邀请码已复制")
                    }
                    OCPrimaryButton(title: "复制邀请链接", enabled: !link.isEmpty) {
                        UIPasteboard.general.string = link
                        app.showToast("邀请链接已复制")
                    }
                }
            }
            .padding(16)
        }
        .background(OCTheme.background)
        .navigationTitle("邀请好友")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
    }

    private func captionRow(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(OCTheme.text)
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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