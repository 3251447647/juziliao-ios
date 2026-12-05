import SwiftUI
import Foundation

@MainActor
struct NewFriendsView: View {
    @EnvironmentObject private var app: AppState

    @State private var tab = 0
    @State private var loading = true
    @State private var actionId: Int?
    @State private var profileUserId: Int?
    @State private var showProfile = false

    private var requests: [FriendRequest] {
        let items = tab == 0 ? app.incomingRequests : app.outgoingRequests
        return items.sorted { ($0.id) > ($1.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("收到的").tag(0)
                Text("我发出的").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            SwiftUI.Group {
                if loading && requests.isEmpty {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if requests.isEmpty {
                    if let error = app.requestsError {
                        OCErrorView(message: error) {
                            Task { await load() }
                        }
                        .padding(.top, 60)
                    } else {
                        OCEmptyState(
                            icon: "person.badge.plus",
                            title: tab == 0 ? "暂无好友申请" : "还没有发出申请",
                            subtitle: tab == 0 ? "新的好友申请会显示在这里" : "去添加好友，打个招呼吧"
                        )
                        .padding(.top, 50)
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(requests) { request in
                                requestCard(request)
                                if request.id != requests.last?.id {
                                    OCRowDivider(leading: 16)
                                }
                            }
                        }
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .padding(.bottom, 30)
                    }
                    .refreshable {
                        await load()
                    }
                }
            }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("新的朋友")
        .task {
            await load()
            loading = false
        }
        .navigationDestination(isPresented: $showProfile) {
            if let profileUserId {
                UserProfileView(userId: profileUserId)
            }
        }
    }

    private func requestCard(_ request: FriendRequest) -> some View {
        let user = tab == 0 ? request.fromUser : request.toUser
        return HStack(spacing: 12) {
            Button {
                if let user {
                    profileUserId = user.id
                    showProfile = true
                }
            } label: {
                HStack(spacing: 12) {
                    OCAvatar(
                        url: user?.avatar,
                        size: 48,
                        name: user?.displayName ?? ""
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        Text(user?.displayName ?? "橘子用户")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(1)
                        Text(request.message?.isEmpty == false ? (request.message ?? "") : "请求添加你为好友")
                            .font(.system(size: 13))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            if tab == 0 && request.isPending {
                HStack(spacing: 8) {
                    Button("拒绝") {
                        handle(request, accept: false)
                    }
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(OCTheme.fieldBackground)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)

                    Button("接受") {
                        handle(request, accept: true)
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                }
                .disabled(actionId == request.id)
                .opacity(actionId == request.id ? 0.6 : 1)
            } else {
                Text(statusText(request.status))
                    .font(.system(size: 13))
                    .foregroundColor(statusColor(request.status))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func statusText(_ status: String) -> String {
        switch status {
        case "accepted": return "已添加"
        case "rejected": return "已拒绝"
        default: return "等待验证"
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "accepted": return OCTheme.online
        case "rejected": return OCTheme.secondaryText
        default: return OCTheme.primary
        }
    }

    private func handle(_ request: FriendRequest, accept: Bool) {
        guard actionId == nil else { return }
        actionId = request.id
        Task {
            do {
                if accept {
                    try await app.acceptFriendRequest(request)
                    app.showToast("已添加为好友")
                } else {
                    try await app.rejectFriendRequest(request)
                    app.showToast("已拒绝")
                }
            } catch {
                app.showToast((error as? ApiError)?.message ?? "操作失败")
            }
            actionId = nil
        }
    }

    private func load() async {
        await app.refreshRequests()
        await app.refreshFriends()
    }
}
