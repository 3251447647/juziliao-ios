import SwiftUI

/// 入群申请审批：群主 / 管理员通过或拒绝。
struct GroupJoinRequestsView: View {
    @EnvironmentObject private var app: AppState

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
        content
            .background(OCTheme.background)
            .navigationTitle("入群申请")
            .navigationBarTitleDisplayMode(.inline)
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
            OCLoadingView(text: "正在加载入群申请…")
        } else if let errorText, requests.isEmpty {
            OCErrorView(message: errorText) {
                Task { await load(force: true) }
            }
        } else if pending.isEmpty {
            OCEmptyState(
                icon: "person.badge.clock",
                title: "暂无待处理的入群申请",
                subtitle: "新的申请会显示在这里"
            )
        } else {
            requestList
        }
    }

    private var requestList: some View {
        List {
            Section {
                ForEach(pending) { request in
                    requestRow(request)
                        .listRowInsets(EdgeInsets())
                }
            } header: {
                Text("\(pending.count) 条待处理")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(OCTheme.background)
        .refreshable { await load(force: true) }
    }

    private func requestRow(_ request: GroupJoinRequest) -> some View {
        HStack(alignment: .top, spacing: 12) {
            OCAvatar(
                url: request.user?.avatar,
                size: 44,
                name: request.displayName,
                vipLevel: request.user?.effectiveVipLevel ?? 0,
                pretty: request.user?.isPretty ?? false
            )
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(request.displayName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    if let level = request.user?.effectiveVipLevel, level > 0 {
                        OCTag(text: "VIP\(level)")
                    }
                }
                if let orange = request.user?.orangeNumber, !orange.isEmpty {
                    Text("橘子号 \(orange)")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                if !request.message.isEmpty {
                    Text(request.message)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(3)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(OCTheme.fieldBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                Text(TimeText.feed(request.createdAt))
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.tertiaryText)
                HStack(spacing: 8) {
                    Button {
                        handle(request, approve: false)
                    } label: {
                        Text(busyId == request.id ? "处理中…" : "拒绝")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(OCTheme.fieldBackground)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(busyId != nil)

                    Button {
                        handle(request, approve: true)
                    } label: {
                        Text(busyId == request.id ? "处理中…" : "通过")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(OCTheme.gradient)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(busyId != nil)
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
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
