import SwiftUI

/// 新的朋友：收到的 / 我发出的 两个分段 + 申请卡片（同意 / 拒绝）。
/// 版式对齐 `NewFriendsScreen.kt`：TabRow 48 高、卡片圆角 16、46 头像（圆角 13）、30 高操作按钮。
struct NewFriendsView: View {
    @EnvironmentObject private var app: AppState

    @State private var tab = 0
    @State private var handlingId: Int?
    @State private var loading = true

    private var incoming: [FriendRequest] {
        app.incomingRequests.sorted { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }
    }

    private var outgoing: [FriendRequest] {
        app.outgoingRequests.sorted { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }
    }

    private var current: [FriendRequest] { tab == 0 ? incoming : outgoing }

    private var titles: [(String, Int)] {
        [("收到的", incoming.count), ("我发出的", outgoing.count)]
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            content
        }
        .background(OCTheme.background)
        .navigationTitle("新的朋友")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task { await reload() }
    }

    private var tabBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(titles.enumerated()), id: \.offset) { index, item in
                    Button {
                        tab = index
                    } label: {
                        Text(item.1 > 0 ? "\(item.0) (\(item.1))" : item.0)
                            .font(tab == index ? OCFont.semibold(14) : OCFont.regular(14))
                            .foregroundColor(tab == index ? OCTheme.orange : OCTheme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(OCTheme.card)
            OCRowDivider(inset: 0)
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading && current.isEmpty {
            OCLoadingView()
                .frame(maxHeight: .infinity)
        } else if current.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(current) { request in
                        requestCard(request)
                    }
                    Color.clear.frame(height: 16)
                }
            }
            .refreshable { await reload() }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if tab == 0 {
            OCEmptyStateLink(
                icon: "person.badge.plus",
                title: "暂时没有收到好友申请",
                hint: "去添加好友，认识新朋友吧",
                actionTitle: "去添加"
            ) {
                AddFriendView()
            }
            .frame(maxHeight: .infinity)
        } else {
            OCContactsEmpty(icon: "person.badge.plus", title: "还没有发出的申请")
                .frame(maxHeight: .infinity)
        }
    }

    private func requestCard(_ request: FriendRequest) -> some View {
        let incomingTab = tab == 0
        let user = (incomingTab ? request.fromUser : request.toUser) ?? User()
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                NavigationLink {
                    UserProfileView(userId: user.id)
                } label: {
                    HStack(spacing: 11) {
                        OCAvatar(
                            url: user.avatar,
                            size: 46,
                            corner: 13,
                            name: user.displayName,
                            vipLevel: user.effectiveVipLevel,
                            pretty: user.isPretty
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(user.displayName)
                                    .font(OCFont.medium(15))
                                    .ocNameStyle(vipLevel: user.effectiveVipLevel, pretty: user.isPretty)
                                    .lineLimit(1)
                                if user.isPretty {
                                    OCTag(
                                        text: "靓",
                                        colors: [OCTheme.prettySoft, OCTheme.prettySoft],
                                        textColor: OCTheme.pretty
                                    )
                                } else if user.effectiveVipLevel > 0 {
                                    OCTag(text: "VIP\(user.effectiveVipLevel)")
                                }
                            }
                            Text("橘子号 \(user.orangeNumber)")
                                .font(OCFont.regular(11))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        Spacer(minLength: 8)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Text(TimeText.conversation(request.createdAt))
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            Text(messageText(request, incomingTab: incomingTab))
                .font(OCFont.regular(13))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(2)
                .padding(.top, 9)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                actions(request, incomingTab: incomingTab)
            }
            .padding(.top, 10)
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func actions(_ request: FriendRequest, incomingTab: Bool) -> some View {
        if request.status == "accepted" {
            OCStatusPill(title: "已添加")
        } else if request.status == "rejected" {
            OCStatusPill(title: "已拒绝", danger: true)
        } else if !incomingTab {
            OCStatusPill(title: "等待验证")
        } else if handlingId == request.id {
            ProgressView()
                .scaleEffect(0.75)
                .tint(OCTheme.orange)
                .frame(width: 18, height: 18)
        } else {
            OCSmallActionButton(title: "拒绝", filled: false, enabled: handlingId == nil) {
                reject(request)
            }
            OCSmallActionButton(title: "接受", enabled: handlingId == nil) {
                accept(request)
            }
        }
    }

    private func messageText(_ request: FriendRequest, incomingTab: Bool) -> String {
        let text = (request.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        return incomingTab ? "请求添加你为好友" : "等待对方验证"
    }

    private func accept(_ request: FriendRequest) {
        guard handlingId == nil else { return }
        handlingId = request.id
        Task {
            do {
                try await app.acceptFriendRequest(request)
                app.showToast("已添加为好友")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            handlingId = nil
        }
    }

    private func reject(_ request: FriendRequest) {
        guard handlingId == nil else { return }
        handlingId = request.id
        Task {
            do {
                try await app.rejectFriendRequest(request)
                app.showToast("已拒绝该申请")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            handlingId = nil
        }
    }

    private func reload() async {
        loading = true
        await app.refreshRequests()
        loading = false
    }
}
