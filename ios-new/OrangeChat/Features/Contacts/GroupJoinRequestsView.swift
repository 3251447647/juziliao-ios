import SwiftUI

/// 入群申请审批：群主 / 管理员通过或拒绝。
/// 卡片内部有「同意 / 拒绝」按钮，整体不做点击跳转，避免链接与按钮抢手势。
struct GroupJoinRequestsView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int

    @State private var requests: [GroupJoinRequest] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var busyId: Int?

    private var pending: [GroupJoinRequest] {
        requests.filter { $0.isPending }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "入群申请", onBack: { dismiss() })
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupDataChanged)) { note in
                let changed = GroupEvents.groupId(from: note)
                guard changed == 0 || changed == groupId else { return }
                Task { await load(force: true) }
            }
    }

    @ViewBuilder
    private var content: some View {
        if loading && requests.isEmpty {
            OCLoadingView()
        } else if let errorText, requests.isEmpty {
            OCErrorView(message: errorText) {
                Task { await load(force: true) }
            }
        } else if pending.isEmpty {
            OCContactsEmpty(
                icon: "person.badge.clock",
                title: "暂无待处理的入群申请",
                hint: "新的申请会显示在这里"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            requestList
        }
    }

    private var requestList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                Color.clear.frame(height: 12)
                ForEach(pending) { request in
                    requestCard(request)
                        .padding(.bottom, 8)
                }
                Color.clear.frame(height: 16)
            }
            .padding(.horizontal, 14)
        }
        .refreshable { await load(force: true) }
    }

    private func requestCard(_ request: GroupJoinRequest) -> some View {
        let user = request.user ?? User()
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                OCAvatar(
                    url: user.avatar,
                    size: 44,
                    corner: 12,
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
                        if user.effectiveVipLevel > 0 && !user.isPretty {
                            OCTag(text: "VIP\(user.effectiveVipLevel)")
                        }
                    }
                    if !user.orangeNumber.isEmpty {
                        Text("橘子号 \(user.orangeNumber)")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                Spacer(minLength: 8)
                Text(TimeText.conversation(request.createdAt))
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            Text(request.message.isEmpty ? "申请加入群聊" : request.message)
                .font(OCFont.regular(13))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 9)

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                OCSmallActionButton(
                    title: busyId == request.id ? "处理中" : "拒绝",
                    filled: false,
                    enabled: busyId == nil
                ) {
                    handle(request, approve: false)
                }
                OCSmallActionButton(
                    title: busyId == request.id ? "处理中" : "接受",
                    enabled: busyId == nil
                ) {
                    handle(request, approve: true)
                }
            }
            .padding(.top, 10)
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func handle(_ request: GroupJoinRequest, approve: Bool) {
        guard busyId == nil else { return }
        busyId = request.id
        Task {
            do {
                if approve {
                    try await GroupService.approveJoinRequest(groupId, requestId: request.id)
                } else {
                    try await GroupService.rejectJoinRequest(groupId, requestId: request.id)
                }
                requests.removeAll { $0.id == request.id }
                GroupEvents.changed(groupId)
                await app.refreshConversations()
                app.showToast(approve ? "已通过入群申请" : "已拒绝入群申请")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            busyId = nil
        }
    }

    private func load(force: Bool = false) async {
        if !force, !requests.isEmpty { return }
        if requests.isEmpty { loading = true }
        do {
            requests = try await GroupService.joinRequests(groupId)
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }
}
