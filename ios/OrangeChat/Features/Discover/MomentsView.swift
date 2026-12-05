import SwiftUI
import Foundation
import UIKit
import PhotosUI

@MainActor
struct MomentsView: View {
    @EnvironmentObject private var app: AppState

    @State private var moments: [Moment] = []
    @State private var loading = true
    @State private var loadingMore = false
    @State private var hasMore = true
    @State private var errorText: String?

    @State private var showComposer = false
    @State private var likeInFlight: Set<Int> = []
    @State private var viewerItem: ImageViewerItem?

    @State private var showCoverPicker = false
    @State private var coverItem: PhotosPickerItem? = nil
    @State private var uploadingCover = false

    @State private var commentTarget: Moment?
    @State private var replyToComment: MomentComment?
    @State private var commentText = ""
    @State private var showCommentInput = false

    @State private var deleteTarget: Moment?
    @State private var showDeleteConfirm = false
    @State private var deletingCommentIds: Set<Int> = []

    @State private var lookingUp = false
    @State private var lookupChoice: LookupResponse?
    @State private var lookupUserId: Int?
    @State private var showLookupUser = false
    @State private var lookupGroup: GroupSummary?
    @State private var showLookupGroup = false
    @State private var unknownNumber: String?
    @State private var phoneNumber: String?
    @State private var showNotifications = false
    @State private var pendingMomentId: Int?

    let cacheKey = "moments"

    private var commentAlertTitle: String {
        if let reply = replyToComment {
            return "回复 \(reply.user.displayName)"
        }
        return "评论"
    }

    private var lookupDialogTitle: String {
        if lookupChoice != nil { return "找到多个结果" }
        if let unknownNumber { return "未找到 \(unknownNumber)" }
        if let phoneNumber { return "号码 \(phoneNumber)" }
        return ""
    }

    private var lookupDialogPresented: Bool {
        lookupChoice != nil || unknownNumber != nil || phoneNumber != nil
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(spacing: 12) {
                cover

                if loading && moments.isEmpty {
                    OCLoadingView()
                        .padding(.top, 40)
                } else if moments.isEmpty {
                    if let errorText {
                        OCErrorView(message: errorText) {
                            Task { await refresh() }
                        }
                        .padding(.top, 20)
                    } else {
                        OCEmptyState(
                            icon: "photo.on.rectangle.angled",
                            title: "还没有动态，发一条吧",
                            actionTitle: "发布动态"
                        ) {
                            showComposer = true
                        }
                    }
                } else {
                    ForEach(moments) { moment in
                        MomentCardView(
                            moment: moment,
                            currentUserId: app.me?.id ?? 0,
                            onLike: { toggleLike(moment) },
                            onComment: {
                                commentTarget = moment
                                replyToComment = nil
                                commentText = ""
                                showCommentInput = true
                            },
                            onReply: { comment in
                                commentTarget = moment
                                replyToComment = comment
                                commentText = ""
                                showCommentInput = true
                            },
                            onDelete: {
                                deleteTarget = moment
                                showDeleteConfirm = true
                            },
                            onDeleteComment: { comment in
                                deleteComment(moment, comment)
                            },
                            onImageTap: { index in
                                let urls = (moment.images ?? []).map { Endpoints.mediaURL($0) }
                                guard !urls.isEmpty else { return }
                                viewerItem = ImageViewerItem(urls: urls, initialIndex: index)
                            }
                        )
                        .id(moment.id)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                        .onAppear {
                            if moment.id == moments.last?.id, hasMore, !loadingMore {
                                Task { await loadMore() }
                            }
                        }
                    }

                    if loadingMore {
                        OCLoadingView()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 30)
            .animation(.easeInOut(duration: 0.22), value: moments.map { $0.id })
        }
        .environment(\.openURL, OpenURLAction { url in
            handleOpenURL(url)
        })
        .refreshable {
            await refresh()
        }
        .onChange(of: pendingMomentId) { value in
            guard let value else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(value, anchor: .center)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if pendingMomentId == value {
                    pendingMomentId = nil
                }
            }
        }
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("朋友圈")
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 16) {
                    Button {
                        showNotifications = true
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "bell")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(OCTheme.text)
                            if app.unreadMomentNotifications > 0 {
                                OCBadge(count: app.unreadMomentNotifications)
                                    .offset(x: 9, y: -7)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("互动消息")

                    Button {
                        showComposer = true
                    } label: {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 17))
                            .foregroundColor(OCTheme.text)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationDestination(isPresented: $showNotifications) {
            MomentNotificationsView { momentId in
                openMomentFromNotification(momentId)
            }
        }
        .navigationDestination(isPresented: $showLookupUser) {
            if let lookupUserId {
                UserProfileView(userId: lookupUserId)
            }
        }
        .navigationDestination(isPresented: $showLookupGroup) {
            if let lookupGroup {
                GroupPreviewView(group: lookupGroup)
            }
        }
        .task {
            @MainActor in
            app.hasNewMoments = false
            loadCache()
            await refresh()
            await app.refreshMomentNotifications()
        }
        .sheet(isPresented: $showComposer) {
            MomentComposerView { moment in
                moments.insert(moment, at: 0)
                saveCache()
                app.hasNewMoments = false
            }
        }
        .photosPicker(isPresented: $showCoverPicker, selection: $coverItem, matching: .images)
        .onChange(of: coverItem) { newValue in
            guard let newValue else { return }
            Task { @MainActor in
                defer { coverItem = nil }
                do {
                    guard let data = try await newValue.loadTransferable(type: Data.self),
                          let image = UIImage(data: data) else {
                        app.showToast("封面读取失败")
                        return
                    }
                    uploadCover(image)
                } catch {
                    app.showToast("封面读取失败")
                }
            }
        }
        .fullScreenCover(item: $viewerItem) { item in
            ImageViewer(item: item)
        }
        .alert(commentAlertTitle, isPresented: $showCommentInput) {
            TextField("说点什么…", text: $commentText)
            Button("取消", role: .cancel) {
                replyToComment = nil
                commentTarget = nil
            }
            Button("发送") {
                submitComment()
            }
        }
        .alert("删除动态", isPresented: $showDeleteConfirm) {
            Button("删除", role: .destructive) {
                deleteMoment()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后不可恢复。")
        }
        .confirmationDialog(
            lookupDialogTitle,
            isPresented: Binding(
                get: { lookupDialogPresented },
                set: { if !$0 { clearLookupState() } }
            ),
            titleVisibility: .visible
        ) {
            if let user = lookupChoice?.user {
                Button("查看用户 \(user.displayName)") {
                    lookupUserId = user.id
                    showLookupUser = true
                    lookupChoice = nil
                }
            }
            if let group = lookupChoice?.group {
                Button("查看群聊 \(group.name)") {
                    lookupGroup = group
                    showLookupGroup = true
                    lookupChoice = nil
                }
            }
            if let value = unknownNumber {
                Button("复制号码") {
                    UIPasteboard.general.string = value
                    app.showToast("号码已复制")
                    unknownNumber = nil
                }
                Button("拨号") {
                    let digits = value.filter { "0123456789+".contains($0) }
                    if let url = URL(string: "tel://\(digits)") {
                        UIApplication.shared.open(url)
                    }
                    unknownNumber = nil
                }
            }
            if let value = phoneNumber {
                Button("复制号码") {
                    UIPasteboard.general.string = value
                    app.showToast("号码已复制")
                    phoneNumber = nil
                }
                Button("拨号") {
                    let digits = value.filter { "0123456789+".contains($0) }
                    if let url = URL(string: "tel://\(digits)") {
                        UIApplication.shared.open(url)
                    }
                    phoneNumber = nil
                }
            }
            Button("取消", role: .cancel) {
                clearLookupState()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMomentsChanged)) { _ in
            app.hasNewMoments = false
            Task { await refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocReconnected)) { _ in
            Task { await refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMomentLike)) { notification in
            handleLikeEvent(notification.userInfo)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMomentComment)) { notification in
            handleCommentEvent(notification.userInfo)
        }
    }

    private func openMomentFromNotification(_ momentId: Int) {
        showNotifications = false
        Task {
            if !moments.contains(where: { $0.id == momentId }) {
                await refresh()
            }
            if moments.contains(where: { $0.id == momentId }) {
                pendingMomentId = momentId
            } else {
                app.showToast("动态已删除或不可见")
            }
        }
    }

    // MARK: - 封面

    private var momentCoverURL: URL? {
        let value = (app.me?.momentCover ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        return Endpoints.mediaURL(value)
    }

    private var cover: some View {
        ZStack(alignment: .bottomLeading) {
            if let momentCoverURL {
                MomentCoverImage(url: momentCoverURL)
            } else {
                LinearGradient(
                    colors: [
                        Color(hex: 0xFF9A24),
                        Color(hex: 0xFFB44A),
                        Color(hex: 0xFFD08A)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 170, height: 170)
                    .offset(x: 122, y: -58)
                Circle()
                    .stroke(Color.white.opacity(0.2), lineWidth: 1.2)
                    .frame(width: 130, height: 130)
                    .offset(x: -140, y: 48)
                Image(systemName: "sparkles")
                    .font(.system(size: 26, weight: .light))
                    .foregroundColor(.white.opacity(0.35))
                    .offset(x: 104, y: -36)
            }

            if momentCoverURL != nil {
                LinearGradient(
                    colors: [Color.black.opacity(0.04), Color.black.opacity(0.48)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            HStack(spacing: 12) {
                OCAvatar(
                    url: app.me?.avatar,
                    size: 66,
                    name: app.me?.displayName ?? "",
                    vipLevel: app.me?.effectiveVipLevel ?? 0,
                    pretty: app.me?.isPretty ?? false
                )
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(0.92), lineWidth: 2.5)
                )

                VStack(alignment: .leading, spacing: 5) {
                    Text(app.me?.displayName ?? "橘子聊")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if let signature = app.me?.signature, !signature.isEmpty {
                        Text(signature)
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(1)
                    } else {
                        Text("记录生活里的每一个橘子时刻")
                            .font(.system(size: 12))
                            .foregroundColor(.white.opacity(0.82))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if !moments.isEmpty {
                    Text("\(moments.count) 条")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.9))
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(Color.white.opacity(0.18))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.5), lineWidth: 0.8))
                }
            }
            .padding(18)
        }
        .frame(height: 168)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.65), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            coverChangeButton
                .padding(12)
        }
        .shadow(color: Color(hex: 0xFF8A1E).opacity(0.2), radius: 14, x: 0, y: 7)
    }

    private var coverChangeButton: some View {
        Button {
            showCoverPicker = true
        } label: {
            HStack(spacing: 4) {
                if uploadingCover {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.6)
                        .frame(width: 12, height: 12)
                } else {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 10, weight: .semibold))
                }
                Text(uploadingCover ? "上传中" : "换封面")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .frame(height: 27)
            .background(Color.black.opacity(0.32))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .disabled(uploadingCover)
    }

    private func uploadCover(_ image: UIImage) {
        guard !uploadingCover else { return }
        guard let data = ImageUtil.jpegData(image, maxDimension: 1600) else {
            app.showToast("封面处理失败")
            return
        }
        uploadingCover = true
        Task {
            do {
                let url = try await APIClient.shared.upload(
                    data: data,
                    filename: "moment-cover-\(UUID().uuidString).jpg",
                    mimeType: "image/jpeg"
                )
                let response: AccountUpdateResponse = try await APIClient.shared.patch(
                    "/me",
                    body: ["momentCover": url]
                )
                if let user = response.user {
                    app.applyUser(user)
                } else {
                    await app.refreshMeFromServer()
                }
                app.showToast("封面已更新")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "封面上传失败")
            }
            uploadingCover = false
        }
    }

    // MARK: - 链接 / 号码

    private func handleOpenURL(_ url: URL) -> OpenURLAction.Result {
        if let lookup = TextLinkifier.lookupNumber(from: url) {
            performLookup(lookup)
            return .handled
        }
        if let phone = TextLinkifier.phoneNumber(from: url) {
            phoneNumber = phone
            return .handled
        }
        UIApplication.shared.open(url)
        return .handled
    }

    private func performLookup(_ value: String) {
        let keyword = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, !lookingUp else { return }
        lookingUp = true
        Task {
            do {
                let response: LookupResponse = try await APIClient.shared.lookup(keyword)
                if response.user != nil, response.group != nil {
                    lookupChoice = response
                } else if let user = response.user {
                    lookupUserId = user.id
                    showLookupUser = true
                } else if let group = response.group {
                    lookupGroup = group
                    showLookupGroup = true
                } else {
                    unknownNumber = keyword
                }
            } catch let error as ApiError {
                if case .unauthorized = error {
                    lookingUp = false
                    return
                }
                app.showToast(error.message)
            } catch {
                app.showToast("网络异常，请稍后重试")
            }
            lookingUp = false
        }
    }

    private func clearLookupState() {
        lookupChoice = nil
        unknownNumber = nil
        phoneNumber = nil
    }

    // MARK: - 数据

    private func loadCache() {
        guard let cached = CacheStore.shared.load([Moment].self, key: cacheKey) else { return }
        moments = cached
        if !cached.isEmpty {
            loading = false
        }
    }

    private func saveCache() {
        CacheStore.shared.save(moments, key: cacheKey)
    }

    private func refresh() async {
        if moments.isEmpty {
            loading = true
        }
        defer { loading = false }
        do {
            let response: MomentsPage = try await APIClient.shared.get(
                "/moments",
                query: ["limit": "20"]
            )
            moments = response.moments
            hasMore = response.hasMore ?? false
            errorText = nil
            app.hasNewMoments = false
            saveCache()
        } catch let error as ApiError {
            if moments.isEmpty {
                errorText = error.message
            }
        } catch {
            if moments.isEmpty {
                errorText = "网络异常，请稍后重试"
            }
        }
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, let last = moments.last else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let response: MomentsPage = try await APIClient.shared.get(
                "/moments",
                query: ["before": "\(last.id)", "limit": "20"]
            )
            let existing = Set(moments.map { $0.id })
            moments.append(contentsOf: response.moments.filter { !existing.contains($0.id) })
            hasMore = response.hasMore ?? false
            saveCache()
        } catch {
            app.showToast((error as? ApiError)?.message ?? "加载失败")
        }
    }

    private func toggleLike(_ moment: Moment) {
        guard !likeInFlight.contains(moment.id) else { return }
        OCHaptics.impact(.light)
        likeInFlight.insert(moment.id)
        let oldLiked = moment.liked ?? false
        let oldCount = moment.likeCount ?? 0
        updateMoment(id: moment.id) { item in
            item.liked = !oldLiked
            item.likeCount = max(0, oldCount + (oldLiked ? -1 : 1))
        }
        Task {
            do {
                let response: MomentLikeResponse = try await APIClient.shared.post("/moments/\(moment.id)/like")
                updateMoment(id: moment.id) { item in
                    item.liked = response.liked
                    item.likeCount = response.likeCount
                }
                saveCache()
            } catch {
                updateMoment(id: moment.id) { item in
                    item.liked = oldLiked
                    item.likeCount = oldCount
                }
                app.showToast((error as? ApiError)?.message ?? "操作失败")
            }
            likeInFlight.remove(moment.id)
        }
    }

    private func submitComment() {
        guard let target = commentTarget else { return }
        let text = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var body: [String: Any] = ["text": text]
        if let replyToComment {
            body["replyToCommentId"] = replyToComment.id
        }
        Task {
            do {
                let response: MomentCommentResponse = try await APIClient.shared.post(
                    "/moments/\(target.id)/comments",
                    body: body
                )
                updateMoment(id: target.id) { item in
                    var comments = item.comments ?? []
                    comments.append(response.comment)
                    item.comments = comments
                }
                saveCache()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "评论失败")
            }
        }
        commentTarget = nil
        replyToComment = nil
        commentText = ""
    }

    private func deleteMoment() {
        guard let target = deleteTarget else { return }
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete("/moments/\(target.id)")
                moments.removeAll(where: { $0.id == target.id })
                saveCache()
                app.showToast("已删除")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "删除失败")
            }
        }
        deleteTarget = nil
    }

    /// 评论作者或动态作者可删除评论；成功后同步本地列表与缓存。
    private func deleteComment(_ moment: Moment, _ comment: MomentComment) {
        let myId = app.me?.id ?? 0
        guard comment.user.id == myId || moment.user.id == myId else { return }
        guard !deletingCommentIds.contains(comment.id) else { return }
        deletingCommentIds.insert(comment.id)
        Task {
            defer { deletingCommentIds.remove(comment.id) }
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    "/moments/\(moment.id)/comments/\(comment.id)"
                )
                updateMoment(id: moment.id) { item in
                    item.comments?.removeAll(where: { $0.id == comment.id })
                }
                saveCache()
                app.showToast("评论已删除")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "删除评论失败")
            }
        }
    }

    private func updateMoment(id: Int, update: (inout Moment) -> Void) {
        guard let index = moments.firstIndex(where: { $0.id == id }) else { return }
        update(&moments[index])
    }

    private func handleLikeEvent(_ info: [AnyHashable: Any]?) {
        guard let info,
              let momentId = intValue(info["momentId"]),
              let userId = intValue(info["userId"]) else { return }
        let likeCount = intValue(info["likeCount"]) ?? 0
        updateMoment(id: momentId) { item in
            item.likeCount = likeCount
            if userId == app.me?.id {
                item.liked = boolValue(info["liked"]) ?? item.liked
            }
        }
        saveCache()
    }

    private func handleCommentEvent(_ info: [AnyHashable: Any]?) {
        guard let info,
              let momentId = intValue(info["momentId"]),
              let comment = decode(MomentComment.self, from: info["comment"]) else { return }
        updateMoment(id: momentId) { item in
            var comments = item.comments ?? []
            if !comments.contains(where: { $0.id == comment.id }) {
                comments.append(comment)
            }
            item.comments = comments
        }
        saveCache()
    }

    private func decode<T: Decodable>(_ type: T.Type, from object: Any?) -> T? {
        guard let object, JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private func boolValue(_ value: Any?) -> Bool? {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }
}

// MARK: - 朋友圈卡片

struct MomentCardView: View {
    let moment: Moment
    let currentUserId: Int
    let onLike: () -> Void
    let onComment: () -> Void
    let onReply: (MomentComment) -> Void
    let onDelete: () -> Void
    let onDeleteComment: (MomentComment) -> Void
    let onImageTap: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var heartBounce = false
    @State private var commentContentWidth: CGFloat = 0

    private var images: [String] {
        moment.images ?? []
    }

    private var comments: [MomentComment] {
        moment.comments ?? []
    }

    private var isMine: Bool {
        moment.user.id == currentUserId
    }

    private func canDelete(_ comment: MomentComment) -> Bool {
        comment.user.id == currentUserId || moment.user.id == currentUserId
    }

    private var likeLabel: String {
        let count = moment.likeCount ?? 0
        return count > 0 ? "\(count)" : "赞"
    }

    private var gridColumns: [GridItem] {
        let count = (images.count == 2 || images.count == 4) ? 2 : 3
        return Array(repeating: GridItem(.flexible(), spacing: 4), count: count)
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            if let text = moment.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                Text(TextLinkifier.attributed(text, isMine: false))
                    .font(.system(size: 15))
                    .tint(OCTheme.primary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 54)
                    .padding(.top, 9)
            }

            imagesGrid

            actionBar

            if !comments.isEmpty {
                commentsSection
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(cardShape)
        .overlay(cardShape.stroke(OCTheme.cardBorder, lineWidth: 0.8))
        .shadow(color: Color(hex: 0x8A5A12).opacity(0.05), radius: 12, x: 0, y: 4)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            OCAvatar(
                url: moment.user.avatar,
                size: 44,
                name: moment.user.displayName,
                vipLevel: moment.user.effectiveVipLevel,
                pretty: moment.user.isPretty
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    OCUserNameLine(
                        name: moment.user.displayName,
                        vipLevel: moment.user.effectiveVipLevel,
                        pretty: moment.user.isPretty,
                        prettyNumber: moment.user.orangeNumber,
                        font: .system(size: 15, weight: .semibold),
                        badgeHeight: 13,
                        animatedBadges: false
                    )
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    Text(TimeText.feed(moment.createdAt))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }

            Spacer(minLength: 4)

            if isMine {
                Menu {
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label("删除", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 30, height: 26)
                        .contentShape(Rectangle())
                }
            }
        }
    }

    @ViewBuilder
    private var imagesGrid: some View {
        if images.count == 1, let url = images.first {
            Button {
                onImageTap(0)
            } label: {
                OCRemoteImage(url: Endpoints.mediaURL(url), maxWidth: 238, maxHeight: 280, minWidth: 120)
            }
            .buttonStyle(.plain)
            .padding(.leading, 54)
            .padding(.top, 10)
        } else if images.count > 1 {
            LazyVGrid(columns: gridColumns, spacing: 4) {
                ForEach(images.indices, id: \.self) { index in
                    let url = images[index]
                    Button {
                        onImageTap(index)
                    } label: {
                        OCSquareRemoteImage(url: Endpoints.mediaURL(url), displaySize: 100)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 54)
            .padding(.top, 10)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 20) {
            Spacer(minLength: 0)

            Button {
                onLike()
                guard !reduceMotion else { return }
                heartBounce = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    heartBounce = false
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: (moment.liked ?? false) ? "heart.fill" : "heart")
                        .font(.system(size: 14, weight: .medium))
                        .scaleEffect(heartBounce ? 1.2 : 1)
                        .animation(
                            reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.55),
                            value: heartBounce
                        )
                    ZStack(alignment: .leading) {
                        Text(likeLabel)
                            .id(likeLabel)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    .frame(minWidth: 18, alignment: .leading)
                    .animation(
                        reduceMotion ? nil : .easeInOut(duration: 0.18),
                        value: moment.likeCount ?? 0
                    )
                }
                .foregroundColor((moment.liked ?? false) ? OCTheme.primary : OCTheme.secondaryText)
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: 0.18),
                    value: moment.liked ?? false
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onComment) {
                HStack(spacing: 4) {
                    Image(systemName: "bubble.left")
                        .font(.system(size: 14, weight: .medium))
                    Text("评论")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundColor(OCTheme.secondaryText)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 54)
        .padding(.top, 10)
        .padding(.bottom, comments.isEmpty ? 0 : 9)
    }

    private func commentNameLine(_ comment: MomentComment) -> some View {
        HStack(spacing: 3) {
            Text(comment.user.displayName)
                .font(.system(size: 12.5, weight: .semibold))
                .ocNameStyle(
                    vipLevel: comment.user.effectiveVipLevel,
                    pretty: comment.user.isPretty,
                    fallback: OCTheme.primary
                )
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.8)

            if comment.user.effectiveVipLevel > 0 {
                OCVipBadge(
                    level: comment.user.effectiveVipLevel,
                    height: 11,
                    animated: false,
                    shimmer: false
                )
                .fixedSize()
            }

            if comment.user.isPretty, !comment.user.orangeNumber.isEmpty {
                OCPersonalPrettyBadge(
                    number: comment.user.orangeNumber,
                    height: 12,
                    animated: false
                )
                .fixedSize()
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func commentBody(_ comment: MomentComment) -> Text {
        var text = Text("")
        if let replyTo = comment.replyToUser,
           !replyTo.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let prefix = Text("回复 ")
                .font(.system(size: 12.5))
                .foregroundColor(OCTheme.secondaryText)
            let target = Text(replyTo.displayName)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(OCTheme.primary)
            text = prefix + target
        }
        let colon = Text("：")
            .foregroundColor(OCTheme.secondaryText)
        let content = Text(TextLinkifier.attributed(comment.text, isMine: false))
        return text + colon + content
    }

    private var commentsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(comments) { comment in
                HStack(alignment: .top, spacing: 7) {
                    OCAvatar(
                        url: comment.user.avatar,
                        size: 28,
                        name: comment.user.displayName,
                        vipLevel: comment.user.effectiveVipLevel,
                        pretty: comment.user.isPretty
                    )

                    HStack(alignment: .top, spacing: 2) {
                        commentNameLine(comment)
                            .frame(
                                maxWidth: commentContentWidth > 0 ? commentContentWidth * 0.65 : nil,
                                alignment: .leading
                            )
                            .layoutPriority(1)

                        commentBody(comment)
                            .font(.system(size: 13))
                            .tint(OCTheme.primary)
                            .lineLimit(nil)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onReply(comment)
                            }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: MomentCommentContentWidthKey.self,
                                value: geo.size.width
                            )
                        }
                    )

                    HStack(spacing: 4) {
                        if canDelete(comment) {
                            Button {
                                onDeleteComment(comment)
                            } label: {
                                Text("删除")
                                    .font(.system(size: 10))
                                    .foregroundColor(OCTheme.secondaryText)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("删除评论")
                        }

                        Button {
                            onReply(comment)
                        } label: {
                            Image(systemName: "arrowshape.turn.up.left")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(OCTheme.secondaryText)
                                .frame(width: 26, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("回复 \(comment.user.displayName)")
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .onPreferenceChange(MomentCommentContentWidthKey.self) { width in
                    if abs(commentContentWidth - width) > 0.5 {
                        commentContentWidth = width
                    }
                }
                .contextMenu {
                    if canDelete(comment) {
                        Button(role: .destructive) {
                            onDeleteComment(comment)
                        } label: {
                            Label("删除评论", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.quoteFill)
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .padding(.top, 2)
    }
}

private struct MomentCommentContentWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct MomentCoverImage: View {
    let url: URL

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xFF9A24), Color(hex: 0xFFD08A)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 168)
        .clipped()
        .task(id: url) {
            let loaded = await ImageCache.shared.image(
                for: url,
                maxPixelSize: 1600
            )
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                image = loaded
            }
        }
    }
}
