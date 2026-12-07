import SwiftUI

/// 新朋友：收到的好友申请（同意 / 拒绝）与我发出的申请。
struct NewFriendsView: View {
    @EnvironmentObject private var app: AppState
    @State private var processingId: Int?
    @State private var loading = false

    private var incoming: [FriendRequest] {
        app.incomingRequests.sorted { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }
    }

    private var outgoing: [FriendRequest] {
        app.outgoingRequests.sorted { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }
    }

    var body: some View {
        List {
            Section {
                NavigationLink {
                    AddFriendView()
                } label: {
                    OCIconRow(icon: "magnifyingglass", title: "添加朋友", subtitle: "搜索橘子号或昵称")
                }
                .listRowInsets(EdgeInsets())
            }

            Section {
                if loading && incoming.isEmpty {
                    OCLoadingView()
                } else if incoming.isEmpty {
                    OCHintText(text: "还没有收到新的好友申请")
                } else {
                    ForEach(incoming) { request in
                        requestRow(request)
                            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    }
                }
            } header: {
                Text("收到的申请")
            }

            if !outgoing.isEmpty {
                Section {
                    ForEach(outgoing) { request in
                        outgoingRow(request)
                            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    }
                } header: {
                    Text("我发出的申请")
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable { await reload() }
        .navigationTitle("新的朋友")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
    }

    private func requestRow(_ request: FriendRequest) -> some View {
        let user = request.fromUser ?? User()
        return HStack(spacing: 12) {
            OCAvatar(
                url: user.avatar,
                size: 44,
                name: user.displayName,
                vipLevel: user.effectiveVipLevel,
                pretty: user.isPretty
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(user.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(requestMessage(request))
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if request.isPending {
                actionButton(request)
            } else {
                Text(statusText(request.status))
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.tertiaryText)
            }
        }
        .padding(.horizontal, 16)
    }

    private func actionButton(_ request: FriendRequest) -> some View {
        HStack(spacing: 8) {
            Button {
                reject(request)
            } label: {
                Text("拒绝")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(OCTheme.fieldBackground)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Button {
                accept(request)
            } label: {
                ZStack {
                    Capsule().fill(OCTheme.primary.opacity(0.12))
                    if processingId == request.id {
                        ProgressView().scaleEffect(0.7)
                    } else {
                        Text("同意")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(OCTheme.primary)
                    }
                }
                .frame(width: 58, height: 30)
            }
            .buttonStyle(.plain)
            .disabled(processingId != nil)
        }
    }

    private func outgoingRow(_ request: FriendRequest) -> some View {
        let user = request.toUser ?? User()
        return HStack(spacing: 12) {
            OCAvatar(url: user.avatar, size: 44, name: user.displayName)
            VStack(alignment: .leading, spacing: 3) {
                Text(user.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Text(requestMessage(request))
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(statusText(request.status))
                .font(.system(size: 12))
                .foregroundColor(OCTheme.tertiaryText)
        }
        .padding(.horizontal, 16)
    }

    private func requestMessage(_ request: FriendRequest) -> String {
        let text = (request.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "请求添加你为好友" : text
    }

    private func statusText(_ status: String) -> String {
        switch status {
        case "accepted": return "已添加"
        case "rejected": return "已拒绝"
        case "pending": return "等待验证"
        default: return status.isEmpty ? "待处理" : status
        }
    }

    private func accept(_ request: FriendRequest) {
        guard processingId == nil else { return }
        processingId = request.id
        Task {
            do {
                try await app.acceptFriendRequest(request)
                app.showToast("已添加为好友")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            processingId = nil
        }
    }

    private func reject(_ request: FriendRequest) {
        guard processingId == nil else { return }
        processingId = request.id
        Task {
            do {
                try await app.rejectFriendRequest(request)
                app.showToast("已拒绝该申请")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            processingId = nil
        }
    }

    private func reload() async {
        loading = true
        await app.refreshRequests()
        loading = false
    }
}