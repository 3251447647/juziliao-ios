import SwiftUI
import UIKit

/// 群公告详情：对齐 `GroupNoticeScreen.kt` 的只读版 —— 标题 + 更新时间 + 正文 + 图片宫格。
/// 聊天里点击群公告卡片进入本页（Android `Route.GroupNotice(groupId)`）。
@MainActor
struct ChatGroupNoticeView: View {
    let groupId: Int

    @State private var group: Group?
    @State private var loading = true
    @State private var errorText: String?
    @State private var previewImage: String?

    private var noticeText: String {
        (group?.notice ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var noticeImages: [String] { group?.noticeImages ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if loading {
                    OCLoadingView(text: "加载群公告…")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else if let errorText {
                    OCErrorView(message: errorText) { Task { await load() } }
                        .padding(.top, 24)
                } else {
                    header
                    if noticeText.isEmpty && noticeImages.isEmpty {
                        Text("群主还没有发布公告")
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .background(OCTheme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    } else {
                        if !noticeText.isEmpty {
                            Text(noticeText)
                                .font(OCFont.regular(14))
                                .lineSpacing(6)
                                .foregroundColor(OCTheme.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .background(OCTheme.card)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        if !noticeImages.isEmpty {
                            imageGrid
                        }
                    }
                }
            }
            .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(OCTheme.background)
        .navigationTitle("群公告")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(OCTheme.card, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .overlay {
            if let previewImage {
                ZStack {
                    Color.black.opacity(0.9)
                        .ignoresSafeArea()
                        .onTapGesture { self.previewImage = nil }
                    AsyncImage(url: Endpoints.mediaURL(previewImage)) { phase in
                        if let image = phase.image {
                            image
                                .resizable()
                                .scaledToFit()
                                .padding(.horizontal, 12)
                        } else {
                            OCLoadingView()
                        }
                    }
                }
            }
        }
        .task { await load() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(group?.displayName ?? "群公告")
                .font(OCFont.semibold(15))
                .foregroundColor(OCTheme.text)
                .lineLimit(1)
            if let updatedAt = group?.noticeUpdatedAt, updatedAt > 0 {
                Text("更新于 " + TimeText.messageSeparator(updatedAt))
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
    }

    private var imageGrid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3),
            spacing: 6
        ) {
            ForEach(noticeImages, id: \.self) { raw in
                Button {
                    previewImage = raw
                } label: {
                    AsyncImage(url: Endpoints.mediaURL(raw)) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            OCTheme.fieldBackground
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            let detail: GroupDetailResponse = try await APIClient.shared.get(Endpoints.Path.group(groupId))
            group = detail.group
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }
}

/// 聊天页二级页路由视图：把 `ChatRouteTarget` 转成具体页面。
/// 聊天内再开聊天（号码「开始聊天」）走闭包回调，避免 ChatView 自引用导致的递归类型错误。
@MainActor
struct ChatRouteView: View {
    let target: ChatRouteTarget?
    let onChat: (Int) -> Void

    @ViewBuilder
    var body: some View {
        switch target {
        case .user(let userId, let groupId):
            UserProfileView(userId: userId, groupId: groupId)
        case .group(let groupId):
            GroupProfileView(groupId: groupId)
        case .groupApply(let groupId, let pending):
            GroupApplyView(groupId: groupId, initialPending: pending)
        case .groupNotice(let groupId):
            ChatGroupNoticeView(groupId: groupId)
        case .vipShop:
            VipShopView()
        case .addFriend(let keyword):
            AddFriendView(initialKeyword: keyword)
        case .chat(let id):
            Button {
                onChat(id)
            } label: {
                Text("正在打开会话…")
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.orange)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
            .onAppear { onChat(id) }
        default:
            EmptyView()
        }
    }
}
