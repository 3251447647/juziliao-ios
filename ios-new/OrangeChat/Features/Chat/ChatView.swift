import Foundation
import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

// MARK: - 行模型

enum ChatRowKind {
    case time
    case message
    case system
}

/// 聊天列表单行：时间分隔、气泡、系统消息共用一种行模型，数据变化时一次算好。
struct ChatRow: Identifiable {
    let id: String
    let kind: ChatRowKind
    let message: Message?
    let card: ChatCardPayload?
    let text: String
    let isMine: Bool
    let showName: Bool
    let senderName: String
    let roleLabel: String
}

// MARK: - 聊天页

@MainActor
struct ChatView: View {
    let conversationId: Int
    var fallbackTitle: String = ""
    /// 从搜索/通知进入时要定位的消息 ID；0 表示不定位。
    var highlightMessageId: Int = 0

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @FocusState private var inputFocused: Bool
    @StateObject private var recorder = ChatVoiceRecorder()
    @StateObject private var audio = ChatAudioPlayer()

    @State private var rows: [ChatRow] = []
    @State private var messages: [Message] = []
    @State private var pinnedMessages: [Message] = []
    @State private var hasMore = true
    @State private var loading = true
    @State private var loadingMore = false
    @State private var loadError: String?
    @State private var draft = ""
    @State private var inputPanel: ChatInputPanel = .none
    @State private var showPhotoPicker = false
    @State private var lastMineId: Int?
    @State private var sending = false
    @State private var lastSentFailed = false
    @State private var voiceMode = false
    @State private var scrollTarget: String?
    @State private var didLoad = false

    @State private var replyTarget: Message?
    @State private var actionTarget: Message?
    @State private var activeAlert: ChatAlert?
    @State private var selecting = false
    /// 搜索定位后短暂高亮的消息 ID。
    @State private var highlightedMessageId = 0
    @State private var selectedIds = Set<Int>()
    @State private var reportReason = ""

    @State private var modal: ChatModal?
    @State private var fullScreen: ChatFullScreenTarget?
    @State private var showAvatarProfile = false
    @State private var avatarProfileTarget: ChatAvatarProfile?
    @State private var callTitle: String = ""
    @State private var callMode: String = "video"
    @State private var calling = false
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var uploadingImages = false
    @State private var uploadingVideos = false
    @State private var sendingVoice = false
    @State private var emojiTab: Int = 0
    @State private var stickers: [Sticker] = []
    @State private var stickersLoading = false
    @State private var stickerUploading = false
    @State private var stickerDeleteTarget: Sticker?
    @State private var showStickerPicker = false
    @State private var pickedStickerItem: PhotosPickerItem?
    @State private var groupMembers: [MoneyReceiver] = []
    @State private var isAtBottom = true
    // 顶部预加载哨兵只在「用户真的向上拖动过列表」后才允许触发，
    // 否则新进入会话时哨兵首帧即 appear 会触发 loadMore 并滚到顶部。
    @State private var userScrolled = false

    // 顶部横幅：群详情（封禁 / 群主会员到期 / 人数超限）+ 系统通知授权
    @State private var bannerGroup: Group?
    @State private var groupRole = ""
    /// 本人在群里的禁言截止时间（毫秒），来自群详情的成员信息。
    @State private var myMutedUntil: Int64 = 0
    @State private var notificationsEnabled = true
    @State private var notifyBannerDismissed = false

    // @ 提及
    @State private var mentionMembers: [ChatMentionMember] = []
    @State private var mentionRestricted = false
    @State private var mentionLoading = false
    @State private var mentionLoaded = false
    @State private var mentionSearch = ""
    @State private var mentionActive = false

    // 号码识别
    @State private var numberSuggestionDismissed = ""
    @State private var lookupChoice: ChatLookupChoice?
    @State private var phoneNumber: String?

    // 卡片跳转 / 导航
    @State private var routeTarget: ChatRouteTarget?
    @State private var showRoute = false
    @State private var callCard: ChatCallCardTarget?

    private var meId: Int { app.me?.id ?? 0 }
    private var conversation: Conversation? { app.conversation(id: conversationId) }
    private var isGroup: Bool { conversation?.isGroup ?? false }
    private var title: String {
        let value = conversation?.displayTitle ?? ""
        return value.isEmpty ? fallbackTitle : value
    }

    var body: some View {
        VStack(spacing: 0) {
            liveSessionBanner
            if !notificationsEnabled && !notifyBannerDismissed {
                NotificationOffBanner(
                    onOpenSettings: { OCPushAuthorization.openSettings() },
                    onDismiss: { notifyBannerDismissed = true }
                )
            }
            groupAlertBanners
            if lastSentFailed {
                SendFailedBanner(
                    onRetry: { sendText() },
                    onDismiss: { lastSentFailed = false }
                )
            }
            if !pinnedMessages.isEmpty {
                pinnedBar
            }
            messageArea
            bottomBar
        }
        .background(OCTheme.chatBackground.ignoresSafeArea())
        .ocToast(nil)
        .navigationTitle(selecting ? "已选 \(selectedIds.count) 条" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(OCTheme.card, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationBarBackButtonHidden(selecting)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if selecting {
                    Button {
                        exitSelection()
                    } label: {
                        Text("取消")
                            .font(OCFont.bodyLarge)
                            .foregroundColor(OCTheme.orange)
                    }
                }
            }
            ToolbarItem(placement: .principal) {
                chatTitleView
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if selecting {
                    Button {
                        toggleSelectAll()
                    } label: {
                        Text(allSelected ? "取消全选" : "全选")
                            .font(OCFont.bodyCompact)
                            .foregroundColor(OCTheme.orange)
                    }
                } else {
                    NavigationLink {
                        ChatInfoView(conversationId: conversationId, onRemoved: {
                            // 会话被移除时 ChatView 的 .ocConversationRemoved 监听已自行退出，
                            // 这里只在会话仍在（未命中通知）时补一次退出，避免连退两层。
                            if app.conversation(id: conversationId) != nil {
                                dismiss()
                            }
                        })
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(OCFont.iconBar)
                            .foregroundColor(OCTheme.text)
                            .frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("聊天信息")
                }
            }
        }
        .fullScreenCover(item: $fullScreen) { target in
            fullScreenContent(target)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocCallStateChanged)) { note in
            // 主叫通话页由本视图承载（不走 CallCenter），必须自己了断：
            // 对方拒接/未接/挂断后不关闭，用户会停在「已连接的空房间」里。
            guard let callId = note.userInfo?["callId"] as? Int, callId > 0 else { return }
            guard case .call(let payload)? = fullScreen, payload.call.id == callId else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                fullScreen = nil
            }
            app.showToast("通话已结束")
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocGroupSessionEnded)) { note in
            // 群通话/群会议被（主持人）结束：收到事件的成员主动收起通话页。
            guard let gid = note.userInfo?["groupId"] as? Int, gid > 0 else { return }
            switch fullScreen {
            case .groupCall(let entry)? where entry.groupId == gid:
                fullScreen = nil
                app.showToast("群通话已结束")
            case .groupMeeting(let entry)? where entry.groupId == gid:
                fullScreen = nil
                app.showToast("群会议已结束")
            default:
                break
            }
        }
        .task { await handleAppear() }
        .onChange(of: app.latestMessage?.id) { _ in handleRealtime() }
        .onChange(of: pickedItems) { items in
            guard !items.isEmpty else { return }
            pickedItems = []
            Task { await sendPickedMedia(items) }
        }
        .onChange(of: recorder.reachedLimit) { reached in
            if reached {
                finishRecording()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocNewMessage)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId,
                  let message = info["message"] as? Message else { return }
            mergeMessage(message)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageRecalled)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId,
                  let messageId = info["messageId"] as? Int else { return }
            markRecalled(messageId)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageRead)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId else { return }
            rebuildRows()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageUpdated)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId,
                  let message = info["message"] as? Message else { return }
            replaceMessage(message)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocConversationRemoved)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId else { return }
            dismiss()
        }
        .sheet(item: $modal) { item in
            modalContent(item)
        }
        .sheet(item: $callCard) { target in
            ChatCallCardSheet(
                card: target.card,
                callerName: target.callerName,
                calleeName: target.calleeName,
                onRedial: {
                    callCard = nil
                    redialCallCard(target.card)
                },
                onClose: { callCard = nil }
            )
            .presentationDetents([.height(280)])
            .presentationDragIndicator(.hidden)
        }
        .navigationDestination(isPresented: $showRoute) {
            routeDestination
        }
        .navigationDestination(isPresented: $showAvatarProfile) {
            if let target = avatarProfileTarget {
                UserProfileView(userId: target.id, groupId: target.groupId)
            }
        }
        .confirmationDialog(
            Text(actionTitle),
            isPresented: actionBinding,
            titleVisibility: .visible,
            presenting: actionTarget
        ) { message in
            actionButtons(message)
        } message: { message in
            Text(ChatMessageKit.plainText(message))
        }
        .alert(alertTitle, isPresented: alertBinding, presenting: activeAlert) { item in
            switch item {
            case .delete(let request):
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    Task { await performDelete(request) }
                }
            case .report(let message):
                TextField("举报原因", text: $reportReason)
                Button("取消", role: .cancel) {
                    reportReason = ""
                }
                Button("提交", role: .destructive) {
                    submitReport(message)
                }
            }
        } message: { item in
            switch item {
            case .delete(let request):
                Text(deleteMessageText(request))
            case .report:
                Text("请填写举报原因（1-200 字），提交后由平台审核。")
            }
        }
        .onDisappear {
            audio.stop()
            if recorder.isRecording {
                recorder.cancel()
            }
            ChatDraftStore.save(draft, conversationId: conversationId)
            if app.activeConversationId == conversationId {
                app.activeConversationId = 0
            }
        }
        .onChange(of: draft) { value in
            ChatDraftStore.save(value, conversationId: conversationId)
            updateMentionState(value)
        }
        .toolbar(.hidden, for: .tabBar)
    }

    // MARK: 工具栏

    private func startGroupCall() {
        guard let groupId = conversation?.groupId, groupId > 0 else {
            app.showToast("群信息加载中，请稍后")
            return
        }
        guard !calling else { return }
        calling = true
        Task {
            defer { calling = false }
            do {
                let payload = try await CallService.startGroupCall(groupId: groupId)
                guard let sfu = payload.sfu, sfu.enabled else {
                    app.showToast("通话服务暂不可用")
                    try? await CallService.endGroupCall(groupId: groupId)
                    return
                }
                fullScreen = .groupCall(GroupCallTarget(
                    id: payload.meeting.id,
                    groupId: groupId,
                    sfu: sfu,
                    title: conversation?.displayTitle ?? "群通话"
                ))
            } catch {
                app.showToast((error as? APIClientError)?.message ?? "发起群通话失败")
            }
        }
    }

    private func startCall(peerId: Int, video: Bool) {
        guard !calling else { return }
        calling = true
        callMode = video ? "video" : "voice"
        callTitle = video ? "视频通话" : "语音通话"
        Task {
            defer { calling = false }
            do {
                let payload = try await CallService.start(peerId: peerId, kind: callMode)
                guard let sfu = payload.sfu, sfu.enabled else {
                    app.showToast("通话服务暂不可用")
                    try? await CallService.end(callId: payload.call.id)
                    return
                }
                fullScreen = .call(payload)
            } catch {
                app.showToast((error as? APIClientError)?.message ?? "发起通话失败")
            }
        }
    }

    private var chatTitleView: some View {
        HStack(spacing: 3) {
            Text(selecting ? "已选 \(selectedIds.count) 条" : title)
                .font(OCFont.navTitle)
                .foregroundColor(titleColor)
                .lineLimit(1)
                .truncationMode(.tail)
            if !selecting, let conversation {
                if conversation.isGroup {
                    if groupPrettyEnabled {
                        OCGroupPrettyBadge()
                    }
                } else {
                    if conversation.effectivePeerVipLevel > 0 {
                        OCVipBadge(level: conversation.effectivePeerVipLevel)
                    }
                    let number = (conversation.peerOrangeId ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if conversation.peerPretty == true {
                        OCCompactPrettyBadge(number: number, showNumber: !number.isEmpty)
                    }
                }
            }
        }
    }

    /// Android：群靓号时标题用 GroupPrettyPurple，其余 TextMain。
    private var titleColor: Color {
        if groupPrettyEnabled { return OCTheme.groupPretty }
        return OCTheme.text
    }

    private var groupPrettyEnabled: Bool {
        guard let conversation, conversation.isGroup else { return false }
        if conversation.groupHasPretty == true || conversation.groupPretty == true { return true }
        let prettyId = (conversation.groupPrettyId ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !prettyId.isEmpty
    }

    // MARK: 顶部横幅（对齐 Android LiveSessionBanner / NotificationOffBanner / GroupAlertBanner）

    /// 群通话 / 群会议进行中：`activeCall` 优先，其次 `activeMeeting`，仅群聊展示。
    @ViewBuilder
    private var liveSessionBanner: some View {
        if let conversation, conversation.isGroup, (conversation.groupId ?? 0) > 0 {
            if let call = conversation.activeCall {
                LiveSessionBanner(
                    title: call.starterName ?? "",
                    isCall: true,
                    onJoin: { joinLiveSession(isCall: true) }
                )
            } else if let meeting = conversation.activeMeeting {
                LiveSessionBanner(
                    title: meeting.title ?? "",
                    isCall: false,
                    onJoin: { joinLiveSession(isCall: false) }
                )
            }
        }
    }

    /// 对齐 Android `bannedNow` / `ownerRenewNow` / `memberVipLimitNow` 三段判定。
    @ViewBuilder
    private var groupAlertBanners: some View {
        if let conversation, conversation.isGroup {
            if conversation.isBanned {
                GroupAlertBanner(
                    text: "群聊已被封禁：" + banReason(conversation),
                    danger: true
                )
            }
            if let group = bannerGroup {
                let exceeded = (group.memberLimitExceeded ?? false) || (group.ownerRenewRequired ?? false)
                let isManager = groupManagerNow
                if exceeded {
                    let count = group.memberCount ?? conversation.memberCount ?? 0
                    let limit = group.effectiveMemberLimitValue
                    if isManager {
                        GroupAlertBanner(
                            text: "你的会员已到期，群人数 \(count)/\(limit) 已超出上限，请续费",
                            actionText: "去续费",
                            onAction: { openVipShop() }
                        )
                    } else {
                        GroupAlertBanner(
                            text: "群主会员已到期，群人数 \(count)/\(limit) 已超出上限"
                        )
                    }
                }
            }
        }
    }

    /// 对齐 Android `groupManagerNow`：会话角色 / 群详情角色 / 群主 id 三路兜底。
    private var groupManagerNow: Bool {
        guard let conversation, conversation.isGroup else { return false }
        if conversation.isManager { return true }
        let role = groupRole.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if role == "owner" || role == "admin" { return true }
        if let ownerId = conversation.groupOwnerId, ownerId > 0, ownerId == meId { return true }
        if let ownerId = bannerGroup?.ownerId, ownerId > 0, ownerId == meId { return true }
        return false
    }

    /// 拉群详情（成员上限 / 群主会员到期 / 封禁原因）。失败静默，不影响聊天主流程。
    private func refreshBannerGroup() async {
        guard let conversation, conversation.isGroup, let groupId = conversation.groupId, groupId > 0 else {
            bannerGroup = nil
            groupRole = ""
            return
        }
        do {
            let detail: GroupDetailResponse = try await APIClient.shared.get(Endpoints.Path.group(groupId))
            bannerGroup = detail.group
            groupRole = detail.roleKey.isEmpty ? (conversation.myRole ?? "") : detail.roleKey
            myMutedUntil = detail.memberList
                .first { $0.user.id == meId }?
                .mutedUntil ?? 0
        } catch {
            bannerGroup = nil
            groupRole = conversation.myRole ?? ""
            myMutedUntil = 0
        }
    }

    private func openVipShop() {
        routeTarget = .vipShop
        showRoute = true
    }

    /// 加入进行中的群通话 / 群会议：走服务端签发的 sfu token 接 WebCallView。
    private func joinLiveSession(isCall: Bool) {
        guard let groupId = conversation?.groupId, groupId > 0 else {
            app.showToast("群信息加载中，请稍后")
            return
        }
        guard !calling else { return }
        calling = true
        Task {
            defer { calling = false }
            do {
                // Android 群通话页与群会议页都走 `GET /groups/:id/meeting` 拿 live 会话与 token。
                let payload = try await CallService.joinGroupMeeting(groupId: groupId)
                guard let meeting = payload.meeting.id > 0 ? payload.meeting : nil,
                      let sfu = payload.sfu, sfu.enabled else {
                    app.showToast(isCall ? "群通话已结束" : "群会议已结束")
                    return
                }
                if isCall {
                    fullScreen = .groupCall(GroupCallTarget(
                        id: meeting.id,
                        groupId: groupId,
                        sfu: sfu,
                        title: meeting.starterName ?? ""
                    ))
                } else {
                    fullScreen = .groupMeeting(GroupMeetingTarget(
                        id: meeting.id,
                        groupId: groupId,
                        sfu: sfu,
                        title: meeting.title ?? ""
                    ))
                }
            } catch {
                app.showToast((error as? APIClientError)?.message ?? "加入失败，请稍后重试")
            }
        }
    }

    /// 页面顶部横幅：对齐 Android `GroupAlertBanner`（危险 10% 红底 / 普通橙柔底，行内 14/8）。
    private func chatAlertBar(text: String, danger: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 11.5))
            .foregroundColor(danger ? OCTheme.danger : OCTheme.orangeDeep)
            .lineSpacing(17 - 11.5 - 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(danger ? OCTheme.danger.opacity(0.10) : OCTheme.orangeSoft)
    }

    private func banReason(_ conversation: Conversation) -> String {
        let value = (conversation.groupBanReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "违反社区规范" : value
    }

    /// 选择模式「全选 / 取消全选」：对齐 Android `PageScaffold` actions。
    private var selectableMessages: [Message] {
        messages.filter { $0.type != "system" && !$0.isRecalled && $0.id > 0 }
    }

    private var allSelected: Bool {
        let ids = Set(selectableMessages.map { $0.id })
        return !ids.isEmpty && ids.subtracting(selectedIds).isEmpty
    }

    private func toggleSelectAll() {
        let ids = Set(selectableMessages.map { $0.id })
        if allSelected {
            selectedIds.subtract(ids)
        } else {
            selectedIds.formUnion(ids)
        }
    }

    // MARK: 消息区

    /// 置顶条：对齐 Android `PinnedBanner` —— 橙色底、行内 14/8、整条点击打开置顶列表、右侧「取消全部置顶」。
    private var pinnedBar: some View {
        HStack(spacing: 0) {
            Button {
                modal = .pinned
            } label: {
                HStack(spacing: 0) {
                    Image(systemName: "pin.fill")
                        .font(OCFont.iconMedium)
                        .foregroundColor(OCTheme.orangeDeep)
                    Text("\(pinnedMessages.count) 条置顶消息")
                        .font(OCFont.bodySmall)
                        .fontWeight(.medium)
                        .foregroundColor(OCTheme.orangeDeep)
                        .padding(.leading, 6)
                    Text(pinnedPreview)
                        .font(OCFont.bodySmall)
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.leading, 8)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                Task { await unpinAll() }
            } label: {
                Image(systemName: "xmark")
                    .font(OCFont.iconMedium)
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("取消全部置顶")

            Image(systemName: "ellipsis")
                .font(OCFont.iconMedium)
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 18)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(OCTheme.orangeSoft)
    }

    private var pinnedPreview: String {
        guard let first = pinnedMessages.first else { return "" }
        return ChatMessageKit.plainText(first)
    }

    private func unpinAll() async {
        guard !pinnedMessages.isEmpty else { return }
        var failed = 0
        for message in pinnedMessages {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete("/messages/\(message.id)/pin")
            } catch {
                failed += 1
            }
        }
        await loadPinned()
        app.showToast(failed == 0 ? "已取消全部置顶" : "部分置顶未能取消")
    }

    private var messageArea: some View {
        ZStack {
            if messages.isEmpty {
                messagePlaceholder()
            } else {
                messageList
            }
            if messages.isEmpty && loading {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 回到底部悬浮按钮：不在底部时右下角显示，对齐 Android「回到底部」。
    /// 直接调 proxy.scrollTo，不依赖 scrollTarget 是否发生变化（避免目标 id 已等于末尾时
    /// onChange 不触发导致按钮无响应）。
    private func scrollToBottomButton(_ proxy: ScrollViewProxy) -> some View {
        Button {
            guard let last = rows.last?.id else { return }
            isAtBottom = true
            withAnimation(.easeOut(duration: 0.22)) {
                proxy.scrollTo(last, anchor: .bottom)
            }
        } label: {
            ZStack {
                Circle()
                    .fill(OCTheme.orange)
                Image(systemName: "arrow.down")
                    .font(OCFont.semibold(18))
                    .foregroundColor(.white)
            }
            .frame(width: 40, height: 40)
            .shadow(color: Color.black.opacity(0.18), radius: 4, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("回到底部")
    }

    private func messagePlaceholder() -> some View {
        VStack(spacing: 12) {
            if let loadError {
                OCErrorView(message: loadError) {
                    Task { await reload() }
                }
            } else if !loading {
                OCEmptyState(
                    icon: "bubble.left.and.bubble.right",
                    title: "还没有消息，聊两句吧",
                    subtitle: isGroup ? "打个招呼，让大家认识你" : "发个表情或问候吧"
                )
            }
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if loadingMore {
                        OCLoadingView(text: "加载中…")
                    } else if !hasMore && messages.count >= 30 {
                        Text("没有更多了")
                            .font(OCFont.captionSmall)
                            .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    } else if hasMore && userScrolled {
                        // 只在「用户确实向上拖动过列表」后才允许预加载历史，
                        // 彻底避免新进入会话时首帧哨兵 appear 就 loadMore→scrollTo(firstRow)→跳到顶部。
                        Color.clear
                            .frame(height: 1)
                            .onAppear { Task { await loadMore() } }
                    }
                    ForEach(rows) { row in
                        rowView(row)
                            .id(row.id)
                    }
                    // iOS 16/17 无 onScrollGeometryChange：用底部哨兵判断是否停留在底部；
                    // iOS 18+ 由 ChatBottomDetector 精确判断，这里不再重复。
                    if #unavailable(iOS 18.0) {
                        Color.clear
                            .frame(height: 1)
                            .onAppear { isAtBottom = true }
                            .onDisappear { isAtBottom = false }
                    }
                }
                .padding(.vertical, 8)
            }
            .modifier(ChatBottomDetector(isAtBottom: $isAtBottom))
            .simultaneousGesture(
                // 确定性的“用户向上拖动”信号：只认真正的手势，
                // 不依赖 iOS18 onScrollGeometryChange 可能出现的首帧误报。
                DragGesture(minimumDistance: 12).onChanged { value in
                    if value.translation.height > 0 {
                        userScrolled = true
                    }
                }
            )
            .onChange(of: scrollTarget) { target in
                guard let target else { return }
                scrollTo(target, proxy: proxy)
            }
            .onAppear {
                scrollToBottomOnEnter(proxy)
            }
            .overlay(alignment: .bottomTrailing) {
                if !isAtBottom && !selecting {
                    scrollToBottomButton(proxy)
                        .padding(.trailing, 16)
                        .padding(.bottom, 12)
                        .transition(.opacity)
                }
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: ChatRow) -> some View {
        switch row.kind {
        case .time:
            ChatTimeDivider(text: row.text)
        case .system:
            ChatSystemLine(text: row.text)
        case .message:
            if let message = row.message {
                ChatMessageRow(
                    message: message,
                    card: row.card,
                    isMine: row.isMine,
                    showName: row.showName,
                    senderName: row.senderName,
                    roleLabel: row.roleLabel,
                    senderVipLevel: message.senderVipLevel ?? 0,
                    senderPretty: message.senderPretty ?? false,
                    senderOrangeId: message.senderOrangeId ?? "",
                    myAvatar: app.me?.avatar,
                    myName: app.me?.displayName ?? "",
                    selecting: selecting,
                    selected: selectedIds.contains(message.id),
                    isPlayingVoice: audio.playingId == message.id,
                    readLabel: readLabel(for: message),
                    onImageTap: { url in
                        let all = messages.compactMap { message -> ChatImageTarget? in
                            guard message.type == "image", !message.isVideo,
                                  let u = ChatMedia.imageURL(for: message) else { return nil }
                            return ChatImageTarget(id: u.absoluteString, url: u)
                        }
                        let index = all.firstIndex(where: { $0.url == url }) ?? 0
                        fullScreen = .gallery(all.isEmpty ? [ChatImageTarget(id: url.absoluteString, url: url)] : all, index)
                    },
                    onVideoTap: { url in
                        fullScreen = .video(ChatImageTarget(id: url.absoluteString, url: url))
                    },
                    onCardTap: {
                        if let card = row.card {
                            handleCardTap(message, card: card)
                        }
                    },
                    onVoiceTap: {
                        toggleVoice(message)
                    },
                    onLongPress: {
                        beginActions(message)
                    },
                    onSelectToggle: {
                        toggleSelection(message.id)
                    },
                    onReplyTap: { id in
                        revealMessage(id: id)
                    },
                    onAvatarTap: {
                        guard let senderId = message.senderId, senderId > 0 else { return }
                        avatarProfileTarget = ChatAvatarProfile(
                            id: senderId,
                            groupId: isGroup ? conversation?.groupId : nil
                        )
                        showAvatarProfile = true
                    },
                    mentionsMe: mentionsMe(message),
                    highlighted: highlightedMessageId == message.id
                )
            }
        }
    }

    /// 该消息是否 @ 了我：群聊里命中我的群昵称/昵称，或出现 @全体成员 / @所有人。
    private func mentionsMe(_ message: Message) -> Bool {
        guard isGroup, (message.senderId ?? 0) != meId, !message.isRecalled else { return false }
        guard let content = message.content, content.contains("@") else { return false }
        let myName = (app.me?.displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return ChatMentionDecorator.mentionsMe(content, myName: myName)
    }

    // MARK: 底部栏

    /// Android：选择模式 → SelectionActionBar；不能发言 → 锁图标提示行；否则输入栏。
    @ViewBuilder
    private var bottomBar: some View {
        if selecting {
            selectionBar
        } else if let conversation, conversation.isBanned {
            lockedInputBar("群聊已被封禁，暂时无法发送消息", danger: true)
        } else if let muteHint = groupMuteHint {
            // 与后端 assertCanSend 一致：被禁言或全员禁言时直接锁输入栏，
            // 否则用户能打完字才收到 403，体验很差。
            lockedInputBar(muteHint, danger: true)
        } else {
            inputBar
        }
    }

    /// 当前不能发言的原因（nil 表示可发）。
    private var groupMuteHint: String? {
        guard let conversation, conversation.isGroup else { return nil }
        if myMutedUntil > 0, myMutedUntil > Int64(Date().timeIntervalSince1970 * 1000) {
            return "你已被禁言，暂时无法发送消息"
        }
        if bannerGroup?.isAllMuted ?? false {
            return groupManagerNow ? nil : "全员禁言中，仅群主和管理员可发言"
        }
        return nil
    }

    /// Android `ChatInputBar(enabled = false)`：白底、行内 16/14、锁图标 15 + 12sp 提示。
    private func lockedInputBar(_ hint: String, danger: Bool = false) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "lock.fill")
                .font(.system(size: 15))
                .foregroundColor(danger ? OCTheme.danger : OCTheme.secondaryText)
            Text(hint)
                .font(.system(size: 12))
                .foregroundColor(danger ? OCTheme.danger : OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(OCTheme.card)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private var inputBar: some View {
        VStack(spacing: 0) {
            if let replyTarget {
                replyStrip(replyTarget)
            }
            if detectedNumber != nil && detectedNumber != numberSuggestionDismissed {
                numberSuggestionBar
            }
            if mentionActive && !voiceMode {
                ChatMentionPanel(
                    members: mentionMembers,
                    loading: mentionLoading,
                    restricted: mentionRestricted,
                    showAll: canMentionAll,
                    search: $mentionSearch,
                    onMentionAll: { insertMention("全体成员") },
                    onSelect: { insertMention($0.displayName) }
                )
            }
            if uploadingImages || uploadingVideos || sendingVoice {
                mediaSendingLine
            }
            HStack(alignment: .bottom, spacing: 0) {
                Button {
                    voiceMode.toggle()
                    inputPanel = .none
                    inputFocused = false
                } label: {
                    Image(systemName: voiceMode ? "keyboard" : "mic.fill")
                        .font(OCFont.iconXLarge)
                        .foregroundColor(OCTheme.text)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(uploadingImages || uploadingVideos || sendingVoice)
                .accessibilityLabel(voiceMode ? "切换到键盘" : "切换到语音")

                if voiceMode {
                    holdToTalkBar
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                } else {
                    inputField
                }

                Button {
                    togglePanel(.emoji)
                    if inputPanel == .emoji { voiceMode = false }
                } label: {
                    Image(systemName: "face.smiling")
                        .font(OCFont.iconXLarge)
                        .foregroundColor(OCTheme.text)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("表情")

                if !voiceMode && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    sendButton
                } else {
                    Button {
                        togglePanel(.plus)
                        if inputPanel == .plus { voiceMode = false }
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(OCFont.iconXLarge)
                            .foregroundColor(OCTheme.text)
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("更多")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .onChange(of: draft) { value in
                updateMentionState(value)
            }

            switch inputPanel {
            case .emoji:
                emojiPanel
            case .plus:
                plusPanel
            case .none:
                EmptyView()
            }
        }
        .background(OCTheme.inputBarFill)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $pickedItems,
            maxSelectionCount: 9,
            matching: .any(of: [.images, .videos])
        )
        .photosPicker(
            isPresented: $showStickerPicker,
            selection: $pickedStickerItem,
            matching: .images
        )
        .onChange(of: pickedStickerItem) { item in
            guard let item else { return }
            pickedStickerItem = nil
            Task { await uploadSticker(item) }
        }
    }

    /// Android `VoiceHoldBar`：按住说话、上滑取消、松开发送；录音中显示秒数。
    private var holdToTalkBar: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(recorder.isRecording ? OCTheme.orangeSoft : OCTheme.fieldBackground)
            Text(holdToTalkText)
                .font(.system(size: 12))
                .foregroundColor(recorder.isRecording ? OCTheme.orangeDeep : OCTheme.text)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !recorder.isRecording {
                        startRecording()
                    }
                }
                .onEnded { _ in
                    if recorder.isRecording {
                        finishRecording()
                    }
                }
        )
    }

    private var holdToTalkText: String {
        recorder.isRecording ? "松开发送 · 上滑取消 · \(recorder.elapsed)s" : "按住 说话"
    }

    private func togglePanel(_ panel: ChatInputPanel) {
        inputFocused = false
        inputPanel = inputPanel == panel ? .none : panel
    }

    private var mediaSendingLine: some View {
        HStack(spacing: 6) {
            ProgressView()
                .scaleEffect(0.7)
            Text(uploadingImages ? "图片上传中…" : (uploadingVideos ? "视频上传中…" : "语音发送中…"))
                .font(OCFont.bodySmall)
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    /// Android `ReplyQuoteBar`：FieldBg 底、左侧 3×28 橙条、单行引用、右侧 30 关闭按钮。
    private func replyStrip(_ message: Message) -> some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(OCTheme.orange)
                .frame(width: 3, height: 28)
            (
                Text("回复 ")
                    + Text(replySenderName(message))
                        .fontWeight(.medium)
                        .foregroundColor(OCTheme.orange)
                    + Text("：" + ChatMessageKit.plainText(message))
            )
            .font(OCFont.bodySmall)
            .foregroundColor(OCTheme.secondaryText)
            .lineLimit(1)
            .padding(.leading, 8)
            Spacer(minLength: 0)
            Button {
                replyTarget = nil
            } label: {
                Image(systemName: "xmark")
                    .font(OCFont.iconMedium)
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("取消回复")
        }
        .padding(.leading, 10)
        .padding(.trailing, 2)
        .padding(.vertical, 6)
        .background(OCTheme.fieldBackground)
    }

    private var inputField: some View {
        TextField("发消息…", text: $draft, axis: .vertical)
            .focused($inputFocused)
            .font(OCFont.bodyLarge)
            .foregroundColor(OCTheme.text)
            .lineLimit(1...4)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 42)
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .submitLabel(.send)
            .onSubmit { sendText() }
    }

    private var sendButton: some View {
        Button(action: sendText) {
            Text("发送")
                .font(OCFont.bodyCompact)
                .foregroundColor(OCTheme.bubbleTextMine)
                .padding(.horizontal, 15)
                .frame(height: 36)
                .background(OCTheme.gradient)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .opacity(canSend ? 1 : 0.5)
        .accessibilityLabel("发送")
    }

    private var canSend: Bool {
        !sending
            && !uploadingImages
            && !sendingVoice
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: 表情 / 更多面板

    /// Android `EmojiPanel`：顶栏两枚 chip（Emoji / 表情包）+ 0.5 分割线，下方 8 列 42 高表情网格（总高 224）。
    private var emojiPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                emojiTabChip("Emoji", selected: emojiTab == 0) {
                    emojiTab = 0
                }
                emojiTabChip("表情包", selected: emojiTab == 1) {
                    emojiTab = 1
                    loadStickers()
                }
                Spacer(minLength: 0)
                if emojiTab == 1 {
                    stickerUploadButton
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)

            if emojiTab == 0 {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 8),
                    spacing: 0
                ) {
                    ForEach(chatComposerEmojis, id: \.self) { emoji in
                        Button {
                            draft += emoji
                        } label: {
                            Text(emoji)
                                .font(.system(size: 22))
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            } else {
                stickersGrid
            }
        }
        .frame(height: 224)
        .background(OCTheme.card)
        .alert(
            "删除表情",
            isPresented: Binding(
                get: { stickerDeleteTarget != nil },
                set: { if !$0 { stickerDeleteTarget = nil } }
            ),
            presenting: stickerDeleteTarget
        ) { sticker in
            Button("取消", role: .cancel) { stickerDeleteTarget = nil }
            Button("删除", role: .destructive) {
                stickerDeleteTarget = nil
                deleteSticker(sticker)
            }
        } message: { _ in
            Text("确定删除这个自定义表情吗？删除后聊天里已发送的表情不受影响。")
        }
    }

    /// Android `EmojiPanel` 右上角上传入口：15 图标 / 13 进度圈 + 12sp Medium「上传」。
    private var stickerUploadButton: some View {
        Button {
            showStickerPicker = true
        } label: {
            HStack(spacing: 2) {
                if stickerUploading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(0.65)
                        .tint(OCTheme.orange)
                        .frame(width: 13, height: 13)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.orange)
                        .frame(width: 13, height: 13)
                }
                Text(stickerUploading ? "上传中" : "上传")
                    .font(OCFont.medium(12))
                    .foregroundColor(OCTheme.orange)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(stickerUploading)
        .accessibilityLabel("上传表情")
    }

    private func emojiTabChip(
        _ title: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(selected ? OCTheme.orange : OCTheme.secondaryText)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(selected ? OCTheme.orangeSoft : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// Android `EmojiPanel`（表情包页）：4 列、间距 6、圆角 10；空态一行 12 提示。
    @ViewBuilder
    private var stickersGrid: some View {
        if stickerUploading {
            ProgressView()
                .tint(OCTheme.orange)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if stickers.isEmpty && stickersLoading {
            ProgressView()
                .tint(OCTheme.orange)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if stickers.isEmpty {
            Text("还没有自定义表情，点右上角 + 添加")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4),
                spacing: 6
            ) {
                ForEach(stickers) { sticker in
                    AsyncImage(url: Endpoints.mediaURL(sticker.url)) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                        } else {
                            OCTheme.fieldBackground
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { sendSticker(sticker) }
                    .onLongPressGesture(minimumDuration: 0.45) {
                        stickerDeleteTarget = sticker
                    }
                    .accessibilityLabel("表情")
                }
            }
            .padding(8)
        }
    }

    private func loadStickers(force: Bool = false) {
        guard !stickersLoading else { return }
        if !force && !stickers.isEmpty { return }
        stickersLoading = true
        Task {
            do {
                let response: StickerListResponse = try await APIClient.shared.get(
                    Endpoints.Path.stickers
                )
                stickers = response.stickers
            } catch {
                // 表情包加载失败不影响聊天。
            }
            stickersLoading = false
        }
    }

    // MARK: 表情包上传 / 删除

    private struct StickerUploadPayload {
        let data: Data
        let fileName: String
        let mimeType: String
        let width: Int
        let height: Int
    }

    /// 服务端贴纸上限 2MB（server/src/routes/stickers.js maxStickerBytes）。
    private static let maxStickerBytes = 2 * 1024 * 1024

    /// Android `MediaRepository.uploadSticker`：GIF/PNG/WebP 原样上传（保留动画与透明），其它图压到 1024。
    private static func stickerPayload(from data: Data) throws -> StickerUploadPayload {
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let decoded = UIImage(data: data)
        let pixel = decoded.map { ImageTool.pixelSize($0) } ?? .zero
        let width = Int(pixel.width.rounded())
        let height = Int(pixel.height.rounded())

        if let mime = rawStickerMime(data) {
            guard data.count <= maxStickerBytes else {
                throw APIClientError.upload("表情图片不能超过 2MB")
            }
            let ext: String
            switch mime {
            case "image/gif": ext = "gif"
            case "image/png": ext = "png"
            default: ext = "webp"
            }
            return StickerUploadPayload(
                data: data,
                fileName: "sticker_\(stamp).\(ext)",
                mimeType: mime,
                width: width,
                height: height
            )
        }

        guard let decoded, let jpeg = ImageTool.jpegData(decoded, maxDimension: 1024) else {
            throw APIClientError.upload("图片处理失败，请重新选择")
        }
        guard jpeg.count <= maxStickerBytes else {
            throw APIClientError.upload("表情图片不能超过 2MB")
        }
        return StickerUploadPayload(
            data: jpeg,
            fileName: "sticker_\(stamp).jpg",
            mimeType: "image/jpeg",
            width: width,
            height: height
        )
    }

    /// 按文件头识别需要原样上传的格式；返回 nil 走 JPEG 压缩通道。
    private static func rawStickerMime(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(12))
        if bytes.count >= 4,
           bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x38 {
            return "image/gif"
        }
        if bytes.count >= 8,
           bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
            return "image/png"
        }
        if bytes.count >= 12,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return "image/webp"
        }
        return nil
    }

    /// 上传接口回绝对地址，贴纸接口要求 /uploads/... 相对地址（Android `relativeUploadUrl`）。
    private static func relativeUploadPath(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value.hasPrefix("/") { return value }
        guard let origin = Endpoints.originBase?.absoluteString, value.hasPrefix(origin) else {
            return value
        }
        let tail = value.dropFirst(origin.count)
        return tail.hasPrefix("/") ? String(tail) : "/" + tail
    }

    private func uploadSticker(_ item: PhotosPickerItem) async {
        guard !stickerUploading else { return }
        stickerUploading = true
        defer { stickerUploading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), !data.isEmpty else {
                throw APIClientError.upload("图片读取失败，请重新选择")
            }
            let payload = try Self.stickerPayload(from: data)
            let uploaded = try await APIClient.shared.upload(
                data: payload.data,
                fileName: payload.fileName,
                mimeType: payload.mimeType
            )
            var body: APIClient.JSONBody = ["url": Self.relativeUploadPath(uploaded)]
            if payload.width > 0, payload.height > 0 {
                body["width"] = payload.width
                body["height"] = payload.height
            }
            let response: StickerResponse = try await APIClient.shared.post(
                Endpoints.Path.stickers,
                body: body
            )
            if let created = response.sticker, created.id > 0 {
                stickers.removeAll { $0.id == created.id }
                stickers.insert(created, at: 0)
            } else {
                loadStickers(force: true)
            }
            app.showToast("已添加表情")
        } catch {
            app.showToast(stickerErrorText(error))
        }
    }

    private func deleteSticker(_ sticker: Sticker) {
        guard sticker.id > 0 else { return }
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    Endpoints.Path.stickers + "/\(sticker.id)"
                )
                stickers.removeAll { $0.id == sticker.id }
                app.showToast("已删除表情")
            } catch {
                app.showToast(stickerErrorText(error))
            }
        }
    }

    /// Android `stickerErrorMessage`：额度与超大文件给专用文案，其余用服务端消息。
    private func stickerErrorText(_ error: Error) -> String {
        guard let apiError = error as? APIClientError else {
            return OCPageError.text(of: error)
        }
        switch apiError.code ?? "" {
        case "STICKER_LIMIT":
            return "最多保存 50 个表情，请先删除一些"
        case "STICKER_TOO_LARGE":
            return "表情图片不能超过 2MB"
        default:
            return apiError.message
        }
    }

    private func sendSticker(_ sticker: Sticker) {
        guard !sticker.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        inputPanel = .none
        Task {
            do {
                var object: [String: Any] = ["url": sticker.url, "sticker": true]
                if sticker.width > 0, sticker.height > 0 {
                    object["width"] = sticker.width
                    object["height"] = sticker.height
                }
                let content = MediaContent.jsonString(object)
                _ = try await app.sendMessage(
                    conversationId: conversationId,
                    type: "image",
                    content: content,
                    mediaUrl: sticker.url
                )
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    /// Android `PlusPanel`：4 列、50dp 圆角 16 图标块 + 6 间距 + 11sp 文字。
    private var plusPanel: some View {
        let actions = composerActions
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4),
            spacing: 8
        ) {
            ForEach(Array(actions.enumerated()), id: \.offset) { pair in
                let action = pair.element
                Button(action: action.run) {
                    VStack(spacing: 6) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(OCTheme.orangeSoft)
                            Image(systemName: action.icon)
                                .font(OCFont.iconXLarge)
                                .foregroundColor(OCTheme.orange)
                        }
                        .frame(width: 50, height: 50)
                        Text(action.title)
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .background(OCTheme.card)
    }

    private var composerActions: [(icon: String, title: String, run: () -> Void)] {
        var items: [(icon: String, title: String, run: () -> Void)] = [
            ("photo.on.rectangle", "相册", {
                inputPanel = .none
                showPhotoPicker = true
            }),
            ("camera", "拍摄", {
                inputPanel = .none
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    fullScreen = .camera
                } else {
                    app.showToast("当前设备没有可用摄像头，已打开相册")
                    showPhotoPicker = true
                }
            })
        ]
        if isGroup {
            items.append(("phone.fill", "群通话", {
                inputPanel = .none
                startGroupCall()
            }))
            items.append(("person.3.fill", "群会议", {
                inputPanel = .none
                guard groupManagerNow else {
                    app.showToast("仅群主或管理员可发起群会议")
                    return
                }
                startGroupMeeting(groupId: conversation?.groupId ?? 0)
            }))
        } else if let peerId = conversation?.peerId, peerId > 0 {
            items.append(("phone.fill", "语音通话", {
                inputPanel = .none
                startCall(peerId: peerId, video: false)
            }))
            items.append(("video.fill", "视频通话", {
                inputPanel = .none
                startCall(peerId: peerId, video: true)
            }))
        }
        items.append(("gift.fill", "红包", {
            inputPanel = .none
            openMoneySheet(.redPacket)
        }))
        if !isGroup {
            items.append(("arrow.left.arrow.right", "转账", {
                inputPanel = .none
                openMoneySheet(.transfer)
            }))
        }
        items.append(("gift", "礼物", {
            inputPanel = .none
            openMoneySheet(.gift)
        }))
        return items
    }

    /// 群聊红包/礼物需要选接收人：优先用已加载的群成员，缺省拉一次成员接口。
    private var moneyReceivers: [MoneyReceiver] {
        if isGroup { return groupMembers }
        guard let conversation, (conversation.peerId ?? 0) > 0 else { return [] }
        return [MoneyReceiver(
            id: conversation.peerId ?? 0,
            name: conversation.displayTitle,
            avatar: conversation.avatar
        )]
    }

    private func openMoneySheet(_ kind: MoneyComposerKind) {
        if isGroup && (conversation?.isBanned == true) {
            app.showToast("该群已被封禁，暂不能发送消息")
            return
        }
        if isGroup && groupMembers.isEmpty {
            Task {
                await loadMoneyMembers()
                modal = .money(kind)
            }
        } else {
            modal = .money(kind)
        }
    }

    private func loadMoneyMembers() async {
        guard let groupId = conversation?.groupId, groupId > 0 else { return }
        do {
            let response: GroupMembersResponse = try await APIClient.shared.get(
                GroupAPI.members(groupId)
            )
            groupMembers = response.members.map { member in
                let name = member.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                return MoneyReceiver(
                    id: member.user.id,
                    name: name.isEmpty ? "群成员" : name,
                    avatar: member.user.avatar
                )
            }
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            selectionAction(icon: "arrowshape.turn.up.right", title: "转发", danger: false) {
                forwardSelected()
            }
            selectionAction(icon: "star", title: "收藏", danger: false) {
                favoriteSelected()
            }
            selectionAction(icon: "trash", title: "删除", danger: true) {
                requestDeleteSelection()
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .background(OCTheme.inputBarFill)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private func selectionAction(
        icon: String,
        title: String,
        danger: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(OCFont.iconLarge)
                Text(title)
                    .font(OCFont.captionSmall)
            }
            .foregroundColor(danger ? OCTheme.danger : OCTheme.text)
            .padding(.horizontal, 18)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selectedIds.isEmpty)
        .opacity(selectedIds.isEmpty ? 0.35 : 1)
    }

    // MARK: 生命周期

    private func handleAppear() async {
        // 停留在本会话时不弹本地通知，并清掉已送达的旧提醒。
        app.activeConversationId = conversationId
        LocalNotifier.shared.clear(conversationId: conversationId)
        guard !didLoad else { return }
        didLoad = true
        notificationsEnabled = await OCPushAuthorization.isEnabled()
        await refreshBannerGroup()
        if draft.isEmpty {
            let stored = ChatDraftStore.load(conversationId: conversationId)
            if !stored.isEmpty { draft = stored }
        }
        await reload()
    }

    private func reload() async {
        loading = messages.isEmpty
        do {
            let page = try await app.loadMessages(conversationId: conversationId)
            messages = page.messages
            hasMore = page.hasMore
            loadError = nil
            rebuildRows()
            scrollTarget = rows.last?.id
            reportRead()
            if highlightMessageId > 0 {
                // 从搜索结果进入：定位并高亮命中的那条消息。
                await jumpToMessage(highlightMessageId)
            }
        } catch let error as APIClientError {
            loadError = error.message
        } catch {
            loadError = "网络异常，请稍后重试"
        }
        loading = false
        await loadPinned()
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, !loading else { return }
        guard let first = messages.first, first.id > 0 else {
            hasMore = false
            return
        }
        loadingMore = true
        let firstRow = rows.first?.id
        do {
            let page = try await app.loadMessages(conversationId: conversationId, before: first.createdAt)
            let known = Set(messages.map { $0.id })
            let older = page.messages.filter { !known.contains($0.id) }
            messages.insert(contentsOf: older, at: 0)
            hasMore = page.hasMore && !older.isEmpty
            rebuildRows()
            scrollTarget = firstRow
        } catch {
            hasMore = true
        }
        loadingMore = false
    }

    private func loadPinned() async {
        do {
            let response: PinListResponse = try await APIClient.shared.get(
                Endpoints.Path.pins(conversationId)
            )
            pinnedMessages = response.messages
        } catch {
            // 置顶列表失败不影响聊天主流程。
        }
    }

    private func handleRealtime() {
        guard let message = app.latestMessage, message.conversationId == conversationId else { return }
        mergeMessage(message)
    }

    // MARK: 消息合并

    /// Android：新消息到达时若用户停留在底部则自动吸底；发自己的消息总是吸底。
    private func mergeMessage(_ message: Message) {
        guard message.id > 0 else { return }
        let isNew = !messages.contains { $0.id == message.id }
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            messages[index] = message
        } else {
            messages.append(message)
        }
        messages.sort { $0.id < $1.id }
        rebuildRows()
        let mine = (message.senderId ?? 0) == meId
        if isAtBottom || mine {
            scrollTarget = rows.last?.id
        }
        if isNew && !isGroup && !mine {
            let id = message.id
            Task { await app.markConversationReadRemote(conversationId, lastMessageId: Int64(id)) }
        }
    }

    private func replaceMessage(_ message: Message) {
        guard let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
        messages[index] = message
        rebuildRows()
    }

    private func markRecalled(_ messageId: Int) {
        guard let index = messages.firstIndex(where: { $0.id == messageId }) else { return }
        messages[index].recalled = true
        rebuildRows()
        pinnedMessages.removeAll { $0.id == messageId }
    }

    private func reportRead() {
        guard !isGroup, let last = messages.last, last.id > 0, (last.senderId ?? 0) != meId else { return }
        let id = last.id
        Task { await app.markConversationReadRemote(conversationId, lastMessageId: Int64(id)) }
    }

    /// Android：仅单聊最后一条自己发出的消息显示已读/未读，文字 10sp。
    private func readLabel(for message: Message) -> String? {
        guard !isGroup, message.id > 0, let lastMineId, lastMineId == message.id else { return nil }
        let peerReadId = app.peerReads[conversationId] ?? 0
        return peerReadId >= Int64(message.id) ? "已读" : "未读"
    }

    private func reveal(_ message: Message) {
        guard message.id > 0 else { return }
        if let target = message.conversationId, target != conversationId { return }
        if !messages.contains(where: { $0.id == message.id }) {
            messages.append(message)
            messages.sort { $0.id < $1.id }
            rebuildRows()
        }
        scrollTarget = "m-\(message.id)"
    }

    private func revealMessage(id: Int) {
        guard messages.contains(where: { $0.id == id }) else { return }
        scrollTarget = "m-\(id)"
    }

    /// 定位到指定消息：不在当前已加载页时向前翻页（最多 10 页）直到找到。
    private func jumpToMessage(_ id: Int) async {
        var hops = 0
        while !messages.contains(where: { $0.id == id }), hasMore, hops < 10 {
            hops += 1
            let before = messages.first?.createdAt
            guard let before, before > 0 else { break }
            do {
                let page = try await app.loadMessages(conversationId: conversationId, before: before)
                let known = Set(messages.map { $0.id })
                let older = page.messages.filter { !known.contains($0.id) }
                guard !older.isEmpty else { hasMore = false; break }
                messages.insert(contentsOf: older, at: 0)
                hasMore = page.hasMore
            } catch {
                break
            }
        }
        rebuildRows()
        guard messages.contains(where: { $0.id == id }) else { return }
        scrollTarget = "m-\(id)"
        highlightedMessageId = id
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if highlightedMessageId == id { highlightedMessageId = 0 }
        }
    }

    // MARK: 发送文本

    private func sendText() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        if conversation?.isBanned == true {
            app.showToast("该群已被封禁，暂不能发送消息")
            return
        }
        let replyId = replyTarget?.id
        sending = true
        lastSentFailed = false
        draft = ""
        Task {
            do {
                _ = try await app.sendMessage(
                    conversationId: conversationId,
                    text: text,
                    replyToMessageId: replyId
                )
                replyTarget = nil
                lastSentFailed = false
                ChatDraftStore.remove(conversationId: conversationId)
            } catch let error as APIClientError {
                draft = text
                lastSentFailed = true
                app.showToast(error.message)
            } catch {
                draft = text
                lastSentFailed = true
                app.showToast("发送失败，请稍后重试")
            }
            sending = false
        }
    }

    // MARK: 发送图片 / 视频

    /// 相册多选：按 UTType 分发图片与视频到各自通道（对齐 Android `imagePicker`）。
    private func sendPickedMedia(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        if conversation?.isBanned == true {
            app.showToast("该群已被封禁，暂不能发送消息")
            return
        }
        var images: [PhotosPickerItem] = []
        var videos: [PhotosPickerItem] = []
        for item in items {
            let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) || $0.conforms(to: .video) }
            if isVideo { videos.append(item) } else { images.append(item) }
        }
        if !images.isEmpty { await sendImages(images) }
        if !videos.isEmpty { await sendVideos(videos) }
    }

    private func sendImages(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty, !uploadingImages else { return }
        if conversation?.isBanned == true {
            app.showToast("该群已被封禁，暂不能发送消息")
            return
        }
        uploadingImages = true
        var sent = 0
        var firstError: String?
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw APIClientError.upload("图片读取失败")
                }
                // 解码 + 缩放 + 压缩是 CPU 密集型操作，多选原图时放在主线程会把聊天页卡死。
                let prepared = try await Task.detached(priority: .userInitiated) { () throws -> (Data, CGSize) in
                    guard let image = UIImage(data: data),
                          let jpeg = ImageTool.jpegData(image) else {
                        throw APIClientError.upload("图片读取失败")
                    }
                    return (jpeg, ImageTool.pixelSize(image))
                }.value
                let jpeg = prepared.0
                let size = prepared.1
                let url = try await APIClient.shared.uploadImage(
                    data: jpeg,
                    fileName: "chat-\(UUID().uuidString).jpg"
                )
                var object: [String: Any] = ["url": url]
                let width = Int(size.width.rounded())
                let height = Int(size.height.rounded())
                if width > 0, height > 0 {
                    object["width"] = width
                    object["height"] = height
                }
                let content = MediaContent.jsonString(object)
                _ = try await app.sendMessage(
                    conversationId: conversationId,
                    type: "image",
                    content: content,
                    mediaUrl: url
                )
                sent += 1
            } catch {
                if firstError == nil {
                    firstError = OCPageError.text(of: error)
                }
            }
        }
        uploadingImages = false
        if sent > 0 {
            app.showToast("已发送 \(sent) 张图片")
        }
        if let firstError, sent < items.count {
            app.showToast(firstError)
        }
    }

    /// 相册视频：先拷到临时目录读时长/宽高，再上传发 type=video。
    private func sendVideos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty, !uploadingVideos else { return }
        if conversation?.isBanned == true {
            app.showToast("该群已被封禁，暂不能发送消息")
            return
        }
        uploadingVideos = true
        var sent = 0
        var firstError: String?
        for item in items {
            var tempURL: URL?
            do {
                guard let movie = try await item.loadTransferable(type: MovieFile.self) else {
                    throw APIClientError.upload("视频读取失败")
                }
                tempURL = movie.url
                let info = await ChatVideoMeta.read(fileURL: movie.url)
                let uploadURL = try await APIClient.shared.uploadVideo(url: movie.url)
                var object: [String: Any] = ["url": uploadURL]
                if let info {
                    if info.width > 0, info.height > 0 {
                        object["width"] = info.width
                        object["height"] = info.height
                    }
                    object["duration"] = info.duration
                }
                let content = MediaContent.jsonString(object)
                _ = try await app.sendMessage(
                    conversationId: conversationId,
                    type: "video",
                    content: content,
                    mediaUrl: uploadURL,
                    duration: info?.duration ?? 0
                )
                sent += 1
            } catch {
                if firstError == nil {
                    firstError = OCPageError.text(of: error)
                }
            }
            if let tempURL {
                try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
            }
        }
        uploadingVideos = false
        if sent > 0 {
            app.showToast("已发送 \(sent) 个视频")
        }
        if let firstError, sent < items.count {
            app.showToast(firstError)
        }
    }

    /// 拍照后直接发送：与相册图片同一条 image 通道。
    private func sendCameraImage(_ image: UIImage) async {
        guard !uploadingImages else { return }
        if conversation?.isBanned == true {
            app.showToast("该群已被封禁，暂不能发送消息")
            return
        }
        guard let jpeg = ImageTool.jpegData(image) else {
            app.showToast("图片处理失败")
            return
        }
        uploadingImages = true
        defer { uploadingImages = false }
        do {
            let url = try await APIClient.shared.uploadImage(
                data: jpeg,
                fileName: "camera-\(UUID().uuidString).jpg"
            )
            let size = ImageTool.pixelSize(image)
            var object: [String: Any] = ["url": url]
            let width = Int(size.width.rounded())
            let height = Int(size.height.rounded())
            if width > 0, height > 0 {
                object["width"] = width
                object["height"] = height
            }
            _ = try await app.sendMessage(
                conversationId: conversationId,
                type: "image",
                content: MediaContent.jsonString(object),
                mediaUrl: url
            )
            app.showToast("已发送")
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
    }

    // MARK: 语音

    private func startRecording() {
        guard !recorder.isRecording, !uploadingImages, !uploadingVideos, !sendingVoice else { return }
        inputFocused = false
        Task {
            let started = await recorder.start()
            if !started {
                app.showToast("无法使用麦克风，请在系统设置中允许橘子聊访问麦克风")
            }
        }
    }

    private func finishRecording() {
        guard let result = recorder.stop() else {
            app.showToast("录音太短，请重新录制")
            return
        }
        sendingVoice = true
        Task {
            defer { sendingVoice = false }
            do {
                let data = try await Task.detached(priority: .userInitiated) { () throws -> Data in
                    try Data(contentsOf: result.url)
                }.value
                let url = try await APIClient.shared.upload(
                    data: data,
                    fileName: "voice-\(UUID().uuidString).m4a",
                    mimeType: "audio/mp4"
                )
                ImageTool.removeTemp(path: result.url.path)
                _ = try await app.sendMessage(
                    conversationId: conversationId,
                    type: "voice",
                    content: "",
                    mediaUrl: url,
                    duration: max(1, result.duration)
                )
                app.showToast("语音已发送")
            } catch {
                ImageTool.removeTemp(path: result.url.path)
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func toggleVoice(_ message: Message) {
        if audio.playingId == message.id {
            audio.stop()
            return
        }
        guard let url = Endpoints.mediaURL(
            message.mediaUrl ?? MediaContent.mediaURL(from: message.content)
        ) else {
            app.showToast("语音地址无效")
            return
        }
        Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard data.count <= 20_000_000 else {
                    app.showToast("语音文件过大")
                    return
                }
                try audio.play(id: message.id, data: data)
            } catch {
                app.showToast("语音播放失败")
            }
        }
    }

    private func replySenderName(_ message: Message) -> String {
        if (message.senderId ?? 0) == meId { return "我" }
        let value = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "对方" : value
    }

    // MARK: 消息菜单

    private var actionBinding: Binding<Bool> {
        Binding(
            get: { actionTarget != nil },
            set: { value in if !value { actionTarget = nil } }
        )
    }

    private var actionTitle: String {
        guard let actionTarget else { return "消息操作" }
        return (actionTarget.senderId ?? 0) == meId ? "我的消息" : "消息操作"
    }

    @ViewBuilder
    private func actionButtons(_ message: Message) -> some View {
        if ChatMessageKit.copyText(message) != nil {
            Button("复制") {
                copyMessage(message)
            }
        }
        if message.id > 0 && !message.isRecalled {
            Button("引用") {
                startReply(message)
            }
        }
        if ChatMessageKit.canForward(message) {
            Button("转发") {
                presentForward([message])
            }
        }
        Button("多选") {
            enterSelection(with: message)
        }
        if message.id > 0 && !message.isRecalled {
            Button("收藏") {
                Task { await favoriteMessages([message]) }
            }
        }
        if canPin(message) {
            Button(pinnedMessages.contains(where: { $0.id == message.id }) ? "取消置顶" : "置顶") {
                Task { await togglePin(message) }
            }
        }
        if ChatMessageKit.canRecall(message, meId: meId) {
            Button("撤回", role: .destructive) {
                Task { await recall(message) }
            }
        }
        Button("删除", role: .destructive) {
            requestDelete(message)
        }
        if !((message.senderId ?? 0) == meId) && message.id > 0 && !message.isRecalled {
            Button("举报") {
                requestReport(message)
            }
        }
        Button("取消", role: .cancel) {}
    }

    private func beginActions(_ message: Message) {
        if selecting {
            toggleSelection(message.id)
        } else {
            actionTarget = message
        }
    }

    private func copyMessage(_ message: Message) {
        guard let text = ChatMessageKit.copyText(message) else { return }
        UIPasteboard.general.string = text
        app.showToast("已复制")
    }

    private func startReply(_ message: Message) {
        replyTarget = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            inputFocused = true
        }
    }

    private func presentForward(_ list: [Message]) {
        guard !list.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            modal = .forward(list)
        }
    }

    private func enterSelection(with message: Message) {
        selecting = true
        replyTarget = nil
        inputFocused = false
        selectedIds.insert(message.id)
    }

    private func toggleSelection(_ id: Int) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }

    private func exitSelection() {
        selecting = false
        selectedIds.removeAll()
    }

    private func canPin(_ message: Message) -> Bool {
        guard message.id > 0, !message.isRecalled else { return false }
        if isGroup {
            return conversation?.isManager ?? false
        }
        return true
    }

    private func forwardSelected() {
        let selected = messages.filter { selectedIds.contains($0.id) && ChatMessageKit.canForward($0) }
        guard !selected.isEmpty else {
            app.showToast("所选消息暂不支持转发")
            return
        }
        exitSelection()
        presentForward(selected)
    }

    private func favoriteSelected() {
        let selected = messages.filter { selectedIds.contains($0.id) && !$0.isRecalled }
        guard !selected.isEmpty else {
            app.showToast("所选消息暂不支持收藏")
            return
        }
        Task {
            await favoriteMessages(selected)
            exitSelection()
        }
    }

    private func favoriteMessages(_ list: [Message]) async {
        var count = 0
        var firstError: String?
        for message in list where message.id > 0 {
            do {
                let _: EmptyResponse = try await APIClient.shared.post(
                    Endpoints.Path.favorite(message.id)
                )
                count += 1
            } catch {
                if firstError == nil {
                    firstError = OCPageError.text(of: error)
                }
            }
        }
        if count > 0 {
            app.showToast(count > 1 ? "已收藏 \(count) 条" : "已收藏")
        }
        if let firstError {
            app.showToast(firstError)
        }
    }

    private func togglePin(_ message: Message) async {
        guard message.id > 0 else { return }
        let pinned = pinnedMessages.contains { $0.id == message.id }
        do {
            if pinned {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    "/messages/\(message.id)/pin"
                )
            } else {
                let _: EmptyResponse = try await APIClient.shared.post(
                    "/messages/\(message.id)/pin"
                )
            }
            await loadPinned()
            app.showToast(pinned ? "已取消置顶" : "已置顶")
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
    }

    private func recall(_ message: Message) async {
        guard message.id > 0 else { return }
        do {
            let response: MessageResponse = try await APIClient.shared.post(
                Endpoints.Path.recall(message.id)
            )
            if response.message.id > 0 {
                replaceMessage(response.message)
            } else {
                markRecalled(message.id)
            }
            await loadPinned()
            app.showToast("已撤回")
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
    }

    private func requestDelete(_ message: Message) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            activeAlert = .delete(.single(message))
        }
    }

    private func requestDeleteSelection() {
        guard !selectedIds.isEmpty else { return }
        let ids = selectedIds
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            activeAlert = .delete(.selected(ids))
        }
    }

    private func requestReport(_ message: Message) {
        reportReason = ""
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            activeAlert = .report(message)
        }
    }

    private func submitReport(_ target: Message) {
        let reason = reportReason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else {
            app.showToast("请填写举报原因")
            return
        }
        let clipped = String(reason.prefix(200))
        reportReason = ""
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post(
                    "/messages/\(target.id)/report",
                    body: ["reason": clipped]
                )
                app.showToast("举报已提交")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private var alertTitle: String {
        guard let activeAlert else { return "" }
        switch activeAlert {
        case .delete(let request):
            switch request {
            case .single:
                return "删除消息"
            case .selected(let ids):
                return "删除所选 \(ids.count) 条消息"
            }
        case .report:
            return "举报消息"
        }
    }

    private func deleteMessageText(_ request: DeleteRequest) -> String {
        switch request {
        case .single:
            return "删除后仅对你隐藏，不影响对方。"
        case .selected:
            return "将删除所选消息，删除后仅对你隐藏，不影响对方。"
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { activeAlert != nil },
            set: { value in if !value { activeAlert = nil } }
        )
    }

    private func performDelete(_ request: DeleteRequest) async {
        switch request {
        case .single(let message):
            await hideMessages([message.id])
        case .selected(let ids):
            await hideMessages(Array(ids))
            exitSelection()
        }
    }

    private func hideMessages(_ ids: [Int]) async {
        guard !ids.isEmpty else { return }
        var success = Set<Int>()
        var firstError: String?
        for id in ids where id > 0 {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    Endpoints.Path.message(id)
                )
                success.insert(id)
            } catch {
                if firstError == nil {
                    firstError = OCPageError.text(of: error)
                }
            }
        }
        if !success.isEmpty {
            messages.removeAll { success.contains($0.id) }
            pinnedMessages.removeAll { success.contains($0.id) }
            selectedIds.subtract(success)
            rebuildRows()
            app.showToast(success.count > 1 ? "已删除 \(success.count) 条" : "已删除")
        }
        if success.count < ids.count, let firstError {
            app.showToast(firstError)
        }
    }

    // MARK: 弹层内容

    @ViewBuilder
    private func modalContent(_ item: ChatModal) -> some View {
        switch item {
        case .forward(let list):
            ForwardPickerView(
                messages: list,
                excludingConversationId: conversationId
            )
        case .card(let target):
            ChatCardDetailSheet(
                card: target.card,
                myUserId: meId
            )
            .environmentObject(app)
        case .money(let kind):
            ChatMoneySheet(
                kind: kind,
                conversationId: conversationId,
                isGroup: isGroup,
                peerId: conversation?.peerId ?? 0,
                peerName: conversation?.displayTitle ?? "",
                myUserId: meId,
                coins: app.me?.coinBalance ?? 0,
                hasPaymentPassword: app.me?.hasPaymentPasswordSet ?? false,
                receivers: moneyReceivers,
                onSent: { message in
                    mergeMessage(message)
                }
            )
            .environmentObject(app)
        case .pinned:
            pinnedListSheet
        }
    }

    // MARK: 全屏页

    @ViewBuilder
    private func fullScreenContent(_ target: ChatFullScreenTarget) -> some View {
        switch target {
        case .image(let item):
            ChatImageViewer(url: item.url)
        case .gallery(let items, let index):
            ImageViewer(
                urls: items.map { $0.url.absoluteString },
                initialIndex: max(0, min(index, items.count - 1))
            )
        case .video(let item):
            VideoPlayerView(url: item.url.absoluteString, title: "视频")
        case .camera:
            ChatCameraPicker(
                onImage: { image in
                    Task { await sendCameraImage(image) }
                },
                onFinish: {
                    fullScreen = nil
                }
            )
            .ignoresSafeArea()
        case .call(let payload):
            WebCallView(
                sfu: payload.sfu ?? SfuJoin(),
                title: callTitle,
                mode: callMode,
                onEnded: {
                    Task {
                        if payload.call.id > 0 {
                            try? await CallService.end(callId: payload.call.id)
                        }
                    }
                }
            )
        case .groupCall(let entry):
            WebCallView(
                sfu: entry.sfu,
                title: entry.title,
                mode: "audio",
                onEnded: {
                    let groupId = entry.groupId
                    Task {
                        if groupId > 0 {
                            try? await CallService.endGroupCall(groupId: groupId)
                        }
                    }
                }
            )
        case .groupMeeting(let entry):
            WebCallView(
                sfu: entry.sfu,
                title: entry.title,
                // 会议用独立 mode：网页据此提供屏幕共享按钮（1:1 视频通话不提供）。
                mode: "meeting",
                onEnded: {
                    let groupId = entry.groupId
                    Task {
                        if groupId > 0 {
                            try? await CallService.endGroupMeeting(groupId: groupId)
                        }
                    }
                }
            )
        case .meetingStart(let entry):
            GroupMeetingStartView(
                groupId: entry.groupId,
                initialTopic: entry.topic,
                onStarted: { target in
                    fullScreen = .groupMeeting(target)
                }
            )
        }
    }

    /// 置顶消息列表：对齐 Android `PinnedMessagesDialog`（标题 + 取消全部 + 列表）。
    private var pinnedListSheet: some View {
        NavigationStack {
            List {
                ForEach(pinnedMessages) { message in
                    Button {
                        modal = nil
                        reveal(message)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(senderLabel(message))
                                .font(OCFont.bodySmallMedium)
                                .foregroundColor(OCTheme.secondaryText)
                            Text(ChatMessageKit.plainText(message))
                                .font(OCFont.bodyMedium)
                                .foregroundColor(OCTheme.text)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(OCTheme.card)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(OCTheme.background)
            .navigationTitle("置顶消息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { modal = nil }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("取消全部") {
                        modal = nil
                        Task { await unpinAll() }
                    }
                    .foregroundColor(OCTheme.danger)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func senderLabel(_ message: Message) -> String {
        if (message.senderId ?? 0) == meId { return "我" }
        let value = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "对方" : value
    }

    // MARK: 行构建

    private func rebuildRows() {
        rows = ChatRowBuilder.build(messages, isGroup: isGroup, meId: meId)
        lastMineId = messages.last(where: {
            ($0.senderId ?? 0) == meId && $0.type != "system" && !$0.isRecalled
        })?.id
    }

    private func scrollTo(_ target: String, proxy: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 30_000_000)
            withAnimation(.easeOut(duration: 0.22)) {
                proxy.scrollTo(target, anchor: .bottom)
            }
        }
    }

    /// 进入会话定位到底部：LazyVStack 首次布局高度不足，单次 scrollTo 可能停在中间，
    /// 所以立即滚一次、等布局稳定后再补一次。
    private func scrollToBottomOnEnter(_ proxy: ScrollViewProxy) {
        guard let last = rows.last?.id else { return }
        proxy.scrollTo(last, anchor: .bottom)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard isAtBottom || rows.last?.id == last else { return }
            proxy.scrollTo(last, anchor: .bottom)
        }
    }

    // MARK: @ 提及

    /// 群聊且非语音态时，检测光标前 `(^|\s)@查询`，弹出成员候选。
    private func updateMentionState(_ value: String) {
        guard isGroup, !voiceMode else {
            mentionActive = false
            mentionSearch = ""
            return
        }
        let active = ChatMentionQuery.trailingMentionRange(in: value) != nil
        if active && !mentionActive {
            mentionSearch = ""
            loadMentionCandidates()
        }
        mentionActive = active
        if !active { mentionSearch = "" }
    }

    private var canMentionAll: Bool { groupManagerNow }

    /// `GET /groups/:id/mention-candidates`（Android `loadMentionCandidates`，首次打开缓存）。
    private func loadMentionCandidates() {
        guard !mentionLoaded, !mentionLoading else { return }
        guard let groupId = conversation?.groupId, groupId > 0 else { return }
        mentionLoading = true
        Task {
            defer { mentionLoading = false }
            do {
                let response: ChatMentionCandidatesResponse = try await APIClient.shared.get(
                    Endpoints.Path.groupMentionCandidates(groupId)
                )
                mentionMembers = response.members
                mentionRestricted = response.restricted
                mentionLoaded = true
            } catch {
                mentionLoaded = false
            }
        }
    }

    /// 选中成员：替换光标前 `@查询` 为 `@昵称 `，关闭面板并重新聚焦。
    private func insertMention(_ name: String) {
        let updated = ChatMentionQuery.inserting(name: name, into: draft)
        draft = updated
        mentionActive = false
        mentionSearch = ""
        inputPanel = .none
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            inputFocused = true
        }
    }

    // MARK: 号码识别

    /// 输入内容整体是 6–8 位数字（与 Android `lookupRegex` 同口径）时，
    /// 在输入栏上方给出「加好友 / 开始聊天 / 查看」三个入口。
    @ViewBuilder
    private var numberSuggestionBar: some View {
        if let number = detectedNumber, number != numberSuggestionDismissed {
            ChatNumberSuggestionBar(
                number: number,
                onAddFriend: {
                    routeTarget = .addFriend(number)
                    showRoute = true
                },
                onStartChat: { startChatByNumber(number) },
                onView: { lookupNumber(number) },
                onDismiss: { numberSuggestionDismissed = number }
            )
        }
    }

    private var detectedNumber: String? {
        ChatNumberDetector.number(in: draft)
    }

    /// 「查看」：先 `/lookup`，命中已入群的群优先给群资料页，
    /// 命中用户 → 资料页；未入群 → 群申请页；用户与群都命中且群未入群时弹二选一。
    private func lookupNumber(_ number: String) {
        Task {
            do {
                let result: ChatLookupResponse = try await APIClient.shared.get(
                    "/lookup",
                    query: ["q": number]
                )
                let user = result.user
                let group = result.group
                switch (user, group) {
                case let (user?, group?) where group.isMember == true:
                    openGroupTarget(group)
                case let (user?, group?):
                    lookupChoice = ChatLookupChoice(number: number, user: user, group: group)
                case let (user?, nil):
                    openUserProfile(user.id, groupId: nil)
                case let (nil, group?):
                    openGroupTarget(group)
                default:
                    phoneNumber = number
                }
            } catch {
                phoneNumber = number
            }
        }
    }

    /// 「开始聊天」：命中用户直接建单聊并进入会话；否则按群处理；都未命中提示。
    private func startChatByNumber(_ number: String) {
        Task {
            do {
                let result: ChatLookupResponse = try await APIClient.shared.get(
                    "/lookup",
                    query: ["q": number]
                )
                if let user = result.user {
                    await openDirectChat(userId: user.id)
                } else if let group = result.group {
                    openGroupTarget(group)
                } else {
                    app.showToast("没有找到 \(number) 对应的用户或群聊")
                }
            } catch {
                app.showToast((error as? APIClientError)?.message ?? "查找失败")
            }
        }
    }

    private func openDirectChat(userId: Int) async {
        if let existing = app.conversations.first(where: { !$0.isGroup && $0.peerId == userId }) {
            navigateToChat(existing.id)
            return
        }
        do {
            let conversation = try await app.openDirectConversation(userId: userId)
            navigateToChat(conversation.id)
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
    }

    private func navigateToChat(_ id: Int) {
        routeTarget = .chat(id)
        showRoute = true
    }

    /// 群公告卡片点击：push 群公告页（对齐 Android `Route.GroupNotice(groupId)`）。
    private func showNoticeGroup(_ groupId: Int) {
        routeTarget = .groupNotice(groupId)
        showRoute = true
    }

    private func openUserProfile(_ userId: Int, groupId: Int?) {
        routeTarget = .user(userId, groupId)
        showRoute = true
    }

    private func openGroupTarget(_ group: GroupSummary) {
        if group.isMember == true {
            routeTarget = .group(group.id)
        } else {
            routeTarget = .groupApply(group.id, group.requestPending ?? false)
        }
        showRoute = true
    }

    /// 号码二选一弹窗 + 电话号码复制/拨号弹窗（对齐 Android `LookupChoiceDialog` / `PhoneDialog`）。
    @ViewBuilder
    private var lookupDialogs: some View {
        if let choice = lookupChoice {
            ZStack {
                OCTheme.dialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { lookupChoice = nil }
                VStack(alignment: .leading, spacing: 0) {
                    Text("找到两个结果")
                        .font(OCFont.semibold(17))
                        .foregroundColor(OCTheme.text)
                    Text("这个号码同时是个人靓号和群靓号，请选择要查看的结果。")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 8)
                    Button {
                        let user = choice.user
                        lookupChoice = nil
                        openUserProfile(user.id, groupId: nil)
                    } label: {
                        Text("个人靓号 · \(choice.user.displayName)  \(choice.user.orangeId ?? "")")
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 10)
                    Button {
                        let group = choice.group
                        lookupChoice = nil
                        openGroupTarget(group)
                    } label: {
                        Text("群靓号 · \(choice.group.displayName)  \(choice.group.prettyId ?? "")")
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    HStack {
                        Spacer(minLength: 0)
                        Button("取消") { lookupChoice = nil }
                            .font(OCFont.regular(15))
                            .foregroundColor(OCTheme.secondaryText)
                            .padding(.top, 8)
                    }
                }
                .padding(20)
                .frame(maxWidth: 320)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        if let number = phoneNumber {
            ZStack {
                OCTheme.dialogScrim
                    .ignoresSafeArea()
                    .onTapGesture { phoneNumber = nil }
                VStack(alignment: .leading, spacing: 0) {
                    Text("识别到号码")
                        .font(OCFont.semibold(17))
                        .foregroundColor(OCTheme.text)
                    Text(number)
                        .font(OCFont.semibold(20))
                        .foregroundColor(OCTheme.text)
                        .padding(.top, 12)
                    Text("复制号码或直接拨号")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 8)
                    Button {
                        UIPasteboard.general.string = number
                        phoneNumber = nil
                        app.showToast("号码已复制")
                    } label: {
                        Text("复制号码")
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.orange)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                    HStack(spacing: 16) {
                        Spacer(minLength: 0)
                        Button("取消") { phoneNumber = nil }
                            .font(OCFont.regular(15))
                            .foregroundColor(OCTheme.secondaryText)
                        Button("拨号") {
                            let digits = number.filter { "0123456789+".contains($0) }
                            if let url = URL(string: "tel://\(digits)") {
                                UIApplication.shared.open(url)
                            }
                            phoneNumber = nil
                        }
                        .font(OCFont.regular(15))
                        .foregroundColor(OCTheme.orange)
                    }
                    .padding(.top, 14)
                }
                .padding(20)
                .frame(maxWidth: 300)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    // MARK: 卡片跳转

    /// 名片 / 群名片 / 群公告 / 通话卡点击：按卡片类型分流（对齐 Android `MessageItem` 四个 onClick）。
    private func handleCardTap(_ message: Message, card: ChatCardPayload) {
        switch card.kind {
        case "user_card":
            let userId = ChatCardRaw.int(message.content, "userId")
            if userId > 0 {
                openUserProfile(userId, groupId: isGroup ? conversation?.groupId : nil)
            } else {
                app.showToast("名片缺少用户信息，暂时无法打开")
            }
        case "group_card":
            guard card.groupId > 0 else {
                app.showToast("群名片缺少群信息，暂时无法打开")
                return
            }
            let joined = app.conversations.contains { $0.isGroup && $0.groupId == card.groupId }
            if joined {
                routeTarget = .group(card.groupId)
                showRoute = true
            } else {
                routeTarget = .groupApply(card.groupId, false)
                showRoute = true
            }
        case "group_notice":
            if card.groupId > 0 {
                showNoticeGroup(card.groupId)
            } else {
                modal = .card(ChatCardTarget(id: message.id, card: card))
            }
        case "call", "meeting":
            callCard = ChatCallCardTarget(
                id: message.id,
                card: card,
                callerName: ChatCardRaw.text(message.content, "callerName"),
                calleeName: ChatCardRaw.text(message.content, "calleeName")
            )
        default:
            modal = .card(ChatCardTarget(id: message.id, card: card))
        }
    }

    /// 通话卡「重新发起」：群会议 → 进群会议发起页；群通话 → 群通话；单聊 → 原 callType 重拨。
    private func redialCallCard(_ card: ChatCardPayload) {
        if card.kind == "meeting" || card.callType == "group_meeting" {
            guard let groupId = conversation?.groupId, groupId > 0 else {
                app.showToast("群信息加载中，请稍后")
                return
            }
            guard groupManagerNow else {
                app.showToast("仅群主或管理员可发起群会议")
                return
            }
            startGroupMeeting(groupId: groupId, topic: card.topic)
            return
        }
        if isGroup {
            startGroupCall()
            return
        }
        guard let peerId = conversation?.peerId, peerId > 0 else {
            app.showToast("暂时无法发起通话")
            return
        }
        let kind = card.callType.lowercased()
        startCall(peerId: peerId, video: kind == "video")
    }

    private func startGroupMeeting(groupId: Int, topic: String = "") {
        // 与 Android 一致：先进入「发起群会议」页填主题，再真正开会。
        fullScreen = .meetingStart(MeetingStartTarget(groupId: groupId, topic: topic))
    }

    @ViewBuilder
    private var routeDestination: some View {
        ChatRouteView(target: routeTarget, onChat: { navigateToChat($0) })
    }
}

// MARK: - 行构建

private enum ChatRowBuilder {
    static func build(_ messages: [Message], isGroup: Bool, meId: Int) -> [ChatRow] {
        var result: [ChatRow] = []
        result.reserveCapacity(messages.count + 4)
        var previousTime: Int64?
        for message in messages {
            let rowKey = "m-\(message.id)"
            if TimeText.shouldShowSeparator(current: message.createdAt, previous: previousTime) {
                result.append(ChatRow(
                    id: "t-\(message.id)",
                    kind: .time,
                    message: nil,
                    card: nil,
                    text: TimeText.messageSeparator(message.createdAt),
                    isMine: false,
                    showName: false,
                    senderName: "",
                    roleLabel: ""
                ))
            }
            previousTime = message.createdAt
            if message.type == "system" || message.type == "group_notice" {
                result.append(ChatRow(
                    id: rowKey,
                    kind: .system,
                    message: message,
                    card: nil,
                    text: systemText(message),
                    isMine: false,
                    showName: false,
                    senderName: "",
                    roleLabel: ""
                ))
                continue
            }
            let isMine = (message.senderId ?? 0) == meId
            let name = senderName(message, isGroup: isGroup)
            result.append(ChatRow(
                id: rowKey,
                kind: .message,
                message: message,
                card: ChatCardPayload.parse(message.content),
                text: "",
                isMine: isMine,
                showName: isGroup && !isMine,
                senderName: name,
                roleLabel: roleLabel(message.senderGroupRole)
            ))
        }
        return result
    }

    private static func senderName(_ message: Message, isGroup: Bool) -> String {
        guard isGroup else { return message.sender?.displayName ?? "对方" }
        let groupNickname = (message.senderGroupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !groupNickname.isEmpty { return groupNickname }
        let nickname = (message.sender?.nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return nickname.isEmpty ? "群成员" : nickname
    }

    private static func roleLabel(_ role: String?) -> String {
        switch (role ?? "").lowercased() {
        case "owner": return "群主"
        case "admin": return "管理员"
        default: return ""
        }
    }

    private static func systemText(_ message: Message) -> String {
        let text = (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "系统消息" : text
    }
}

// MARK: - 时间分隔 / 系统消息

private struct ChatTimeDivider: View {
    let text: String

    var body: some View {
        Text(text)
            .font(OCFont.captionSmall)
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct ChatSystemLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(OCFont.captionSmall)
            .foregroundColor(OCTheme.secondaryText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        .toolbar(.hidden, for: .tabBar)
    }
}

// MARK: - 弹层路由


private enum ChatInputPanel: Equatable {
    case none
    case emoji
    case plus

    var isOpen: Bool { self != .none }
}

/// 到底检测：iOS 18+ 用 onScrollGeometryChange 精确跟踪滚动位置；
/// iOS 16/17 退回底部哨兵视图的可见性（不依赖 GeometryReader + PreferenceKey）。
private struct ChatBottomDetector: ViewModifier {
    @Binding var isAtBottom: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: Bool.self) { geometry in
                // visibleRect.maxY 是当前可见区域底边在内容坐标系里的位置。
                let bottomGap = geometry.contentSize.height - geometry.visibleRect.maxY
                return bottomGap <= 36
            } action: { _, newValue in
                isAtBottom = newValue
            }
        } else {
            content
        }
    }
}

/// Android 表情面板常用表情子集（面板布局与 8 列网格一致）。
private let chatComposerEmojis: [String] = [
    "😀", "😁", "😂", "🤣", "😊", "😍", "😘", "😜",
    "🤔", "😎", "😭", "😡", "👍", "👏", "🙏", "💪",
    "🎉", "🌹", "❤️", "💔", "🍊", "☕", "🔥", "✨"
]

private enum ChatModal: Identifiable {
    case forward([Message])
    case card(ChatCardTarget)
    case money(MoneyComposerKind)
    case pinned

    var id: String {
        switch self {
        case .forward(let list):
            return "forward-" + list.map { String($0.id) }.joined(separator: "-")
        case .card(let target):
            return "card-\(target.id)"
        case .money(let kind):
            return "money-\(kind.rawValue)"
        case .pinned:
            return "pinned"
        }
    }
}

/// 全屏页（图片/视频查看、相机、通话）：同一视图只能挂一个 fullScreenCover，统一路由。
private enum ChatFullScreenTarget: Identifiable {
    case image(ChatImageTarget)
    /// 聊天图片查看器：带会话内全部图片，支持左右滑动与缩放手势。
    case gallery([ChatImageTarget], Int)
    case video(ChatImageTarget)
    case camera
    case call(CallPayload)
    case groupCall(GroupCallTarget)
    case groupMeeting(GroupMeetingTarget)
    /// 发起群会议（填主题）页。
    case meetingStart(MeetingStartTarget)

    var id: String {
        switch self {
        case .image(let item): return "image-\(item.id)"
        case .gallery(let items, let index): return "gallery-\(index)-\(items.count)"
        case .video(let item): return "video-\(item.id)"
        case .camera: return "camera"
        case .call(let payload): return "call-\(payload.call.id)"
        case .groupCall(let entry): return "groupcall-\(entry.id)"
        case .groupMeeting(let entry): return "groupmeeting-\(entry.id)"
        case .meetingStart(let entry): return "meetingstart-\(entry.groupId)"
        }
    }
}

/// 发起群会议传参。
struct MeetingStartTarget: Identifiable, Hashable {
    let groupId: Int
    var topic: String = ""
    var id: Int { groupId }
}

private struct GroupCallTarget: Identifiable {
    let id: Int
    let groupId: Int
    let sfu: SfuJoin
    let title: String
}

private enum ChatAlert: Identifiable {
    case delete(DeleteRequest)
    case report(Message)

    var id: String {
        switch self {
        case .delete(let request):
            return "delete-\(request.id)"
        case .report(let message):
            return "report-\(message.id)"
        }
    }
}

private enum DeleteRequest: Identifiable {
    case single(Message)
    case selected(Set<Int>)

    var id: String {
        switch self {
        case .single(let message):
            return "single-\(message.id)"
        case .selected(let ids):
            return "selected-" + ids.sorted().map { String($0) }.joined(separator: "-")
        }
    }
}

/// 聊天页点头像跳转的目标：群聊带 groupId（对齐 Android `Route.UserProfile(userId, groupId)`）。
struct ChatAvatarProfile: Identifiable {
    let id: Int
    var groupId: Int?
}

// MARK: - 卡片 / 号码 / 导航路由

/// 号码同时命中个人靓号与群靓号时的二选一弹窗数据（对齐 Android `LookupResult`）。
struct ChatLookupChoice: Identifiable {
    let number: String
    let user: User
    let group: GroupSummary
    var id: String { number }
}

/// 聊天页二级页统一路由：同一视图只挂一个 navigationDestination，避免互相覆盖。
enum ChatRouteTarget {
    case user(Int, Int?)
    case group(Int)
    case groupApply(Int, Bool)
    case groupNotice(Int)
    case vipShop
    case addFriend(String)
    case chat(Int)
}

/// 通话卡详情弹层目标：带卡片原始字段里的通话双方昵称。
struct ChatCallCardTarget: Identifiable {
    let id: Int
    let card: ChatCardPayload
    let callerName: String
    let calleeName: String
}

/// 群会议全屏目标（与群通话分开：会议用直播布局，通话用九宫格语音布局）。
struct GroupMeetingTarget: Identifiable {
    let id: Int
    let groupId: Int
    let sfu: SfuJoin
    let title: String
}
