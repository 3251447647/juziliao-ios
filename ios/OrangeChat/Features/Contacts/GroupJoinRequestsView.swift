import SwiftUI
import Foundation

@MainActor
struct GroupJoinRequestsView: View {
    let groupId: Int
    var groupName: String = ""

    @EnvironmentObject private var app: AppState

    @State private var requests: [GroupJoinRequest] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var actionId: Int?
    @State private var groupInfo: Group?

    private var requestLimitNoticeText: String? {
        guard let group = groupInfo else { return nil }
        if group.isBanned {
            return "群聊已被封禁：\(group.banReasonText.isEmpty ? "违反平台规范" : group.banReasonText)"
        }
        guard group.isOwnerVipExpired || group.isMemberLimitExceeded || group.needsOwnerRenew else {
            return nil
        }
        let count = max(0, group.memberCount ?? 0)
        let limit = group.effectiveMemberLimit ?? 0
        let progress = limit > 0 ? "\(count)/\(limit)" : "\(count)"
        let exceeded = group.isMemberLimitExceeded || (limit > 0 && count > limit)
        return "会员已到期，群人数 \(progress)\(exceeded ? " 超限" : "")，请续费"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let notice = requestLimitNoticeText {
                    HStack(spacing: 8) {
                        Image(systemName: groupInfo?.isBanned == true ? "hand.raised.fill" : "crown.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text(notice)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(3)
                        Spacer(minLength: 0)
                    }
                    .foregroundColor(groupInfo?.isBanned == true ? OCTheme.danger : Color(hex: 0x8A5A12))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(
                        groupInfo?.isBanned == true
                            ? OCTheme.dangerSoftFill
                            : OCTheme.dynamic(light: 0xFFF6E6, dark: 0x3A2D18)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if loading && requests.isEmpty {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText, requests.isEmpty {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else if requests.isEmpty {
                    OCEmptyState(
                        icon: "person.badge.plus",
                        title: "暂无进群申请",
                        subtitle: "新的申请会显示在这里"
                    )
                    .padding(.top, 60)
                } else {
                    VStack(spacing: 0) {
                        ForEach(requests) { request in
                            requestRow(request)
                            if request.id != requests.last?.id {
                                OCRowDivider(leading: 64)
                            }
                        }
                    }
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.bottom, 30)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("进群申请", subtitle: groupName.isEmpty ? nil : groupName)
        .ocHidesTabBar()
        .refreshable {
            await load()
        }
        .task {
            await load()
        }
    }

    private func requestRow(_ request: GroupJoinRequest) -> some View {
        let user = request.applicantUser
        let busy = actionId == request.id
        return HStack(spacing: 12) {
            OCAvatar(
                url: user?.avatar,
                size: 46,
                name: user?.displayName ?? "",
                vipLevel: user?.effectiveVipLevel ?? 0,
                pretty: user?.isPretty ?? false
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(user?.displayName ?? "橘子用户")
                    .font(.system(size: 15, weight: .medium))
                    .ocNameStyle(
                        vipLevel: user?.effectiveVipLevel ?? 0,
                        pretty: user?.isPretty ?? false,
                        fallback: OCTheme.text
                    )
                    .lineLimit(1)
                Text(request.message?.isEmpty == false ? (request.message ?? "") : "申请加入群聊")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
                Text(TimeText.feed(request.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Button("拒绝") {
                    handle(request, approve: false)
                }
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(OCTheme.fieldBackground)
                .clipShape(Capsule())
                .buttonStyle(.plain)

                Button("同意") {
                    handle(request, approve: true)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(OCTheme.gradient)
                .clipShape(Capsule())
                .buttonStyle(.plain)
            }
            .disabled(busy)
            .opacity(busy ? 0.6 : 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func load() async {
        if requests.isEmpty {
            loading = true
        }
        defer { loading = false }
        do {
            let response: GroupJoinRequestsResponse = try await APIClient.shared.fetchGroupJoinRequests(groupId: groupId)
            requests = response.requests.filter { $0.isPending }
            errorText = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if requests.isEmpty { errorText = error.message }
        } catch {
            if requests.isEmpty { errorText = "网络异常，请稍后重试" }
        }
        if let detail = try? await APIClient.shared.fetchGroupDetail(groupId: groupId) {
            groupInfo = detail.group
        }
    }

    private func handle(_ request: GroupJoinRequest, approve: Bool) {
        guard actionId == nil else { return }
        actionId = request.id
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.handleGroupJoinRequest(
                    groupId: groupId,
                    requestId: request.id,
                    approve: approve
                )
                requests.removeAll(where: { $0.id == request.id })
                app.showToast(approve ? "已同意进群申请" : "已拒绝进群申请")
                if approve {
                    await app.refreshConversations()
                    await app.refreshNotices()
                }
                NotificationCenter.default.post(
                    name: .ocGroupJoinRequestsChanged,
                    object: nil,
                    userInfo: ["groupId": groupId]
                )
            } catch {
                app.showToast((error as? ApiError)?.message ?? "操作失败")
            }
            actionId = nil
        }
    }
}
