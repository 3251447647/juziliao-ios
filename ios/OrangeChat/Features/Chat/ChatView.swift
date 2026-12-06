import SwiftUI
import Foundation
import PhotosUI
import UIKit
import UniformTypeIdentifiers
import AVFoundation
import Photos

private enum ChatSheet: Identifiable {
    case camera
    case forward(ChatMessage)
    case forwardBatch([ChatMessage])
    case report(ChatMessage)
    case cardComposer(CardComposerKind)
    case cardDetail(ChatCard)
    case pinnedList

    var id: String {
        switch self {
        case .camera:
            return "camera"
        case .forward(let message):
            return "forward-\(message.localId)"
        case .forwardBatch(let messages):
            return "forward-batch-\(messages.map { $0.localId }.joined(separator: "|"))"
        case .report(let message):
            return "report-\(message.localId)"
        case .cardComposer(let kind):
            return "card-compose-\(kind.rawValue)"
        case .cardDetail(let card):
            return "card-detail-\(card.kind)-\(card.redPacketId ?? 0)-\(card.transferId ?? 0)-\(card.giftOrderId ?? 0)-\(card.amount ?? "")-\(card.giftName ?? "")-\(card.note ?? "")"
        case .pinnedList:
            return "pinned-list"
        }
    }
}

private enum ChatEmojiTab: String, CaseIterable, Identifiable {
    case emoji = "Emoji"
    case sticker = "表情包"

    var id: String { rawValue }
}

// MARK: - 聊天列表行 / 滚动定位

/// 判断这一行上方是否需要插入时间分隔。
/// 条件与 Android 端保持一致：距上一条超过 5 分钟，或与上一条不是同一天（跨天必须显示）。
private func timeDivider(for row: ChatDisplayRow) -> String? {
    let ts = row.message.createdAt
    guard ts > 0 else { return nil }
    if let prev = row.previous?.createdAt, prev > 0 {
        let gap = ts.subtractingReportingOverflow(prev).partialValue
        if gap > 0 && gap <= 5 * 60 * 1000 {
            let calendar = Calendar.current
            let prevDate = Date(timeIntervalSince1970: Double(prev) / 1000)
            let date = Date(timeIntervalSince1970: Double(ts) / 1000)
            if calendar.isDate(prevDate, inSameDayAs: date) { return nil }
        }
    }
    return TimeText.messageSeparator(ts)
}

private struct ChatDisplayRow: Identifiable {
    let message: ChatMessage
    let previous: ChatMessage?

    var id: String { message.localId }
}

private struct ChatContentBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// 悬浮工具栏的行坐标：长按时按消息定位在气泡上方/下方。
private struct ChatRowFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private enum ChatMessageAction: String, CaseIterable, Identifiable {
    case copy
    case forward
    case reply
    case recall
    case favorite
    case pin
    case unpin
    case saveVideo
    case saveSticker
    case delete
    case select
    case report

    var id: String { rawValue }

    var title: String {
        switch self {
        case .copy: return "复制"
        case .forward: return "转发"
        case .favorite: return "收藏"
        case .pin: return "置顶"
        case .unpin: return "取消置顶"
        case .saveVideo: return "保存视频"
        case .saveSticker: return "存表情"
        case .delete: return "删除"
        case .select: return "多选"
        case .reply: return "引用"
        case .recall: return "撤回"
        case .report: return "举报"
        }
    }

    var icon: String {
        switch self {
        case .copy: return "doc.on.doc"
        case .forward: return "arrowshape.turn.up.right"
        case .favorite: return "star"
        case .pin: return "pin"
        case .unpin: return "pin.slash"
        case .saveVideo: return "arrow.down.to.line"
        case .saveSticker: return "face.smiling"
        case .delete: return "trash"
        case .select: return "checkmark.circle"
        case .reply: return "arrowshape.turn.up.left"
        case .recall: return "arrow.uturn.backward"
        case .report: return "exclamationmark.bubble"
        }
    }

    var destructive: Bool {
        self == .delete || self == .recall || self == .report
    }
}

/// 页内已读回执去重：ChatView 被重建（返回再进入、列表刷新）时 @State 会重置，
/// 用进程内缓存按会话记住已上报的最大 serverId，避免重复发送或丢失已读。
@MainActor
private enum ChatReadReceiptStore {
    private static var lastSent: [Int: Int] = [:]

    static func value(for conversationId: Int) -> Int {
        lastSent[conversationId] ?? 0
    }

    static func record(_ value: Int, for conversationId: Int) {
        lastSent[conversationId] = value
    }
}

@MainActor
struct ChatView: View {
    let conversation: Conversation

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var messages: [ChatMessage] = []
    @State private var hasMore = true
    @State private var isLoadingLatest = false
    @State private var isLoadingOlder = false
    @State private var errorText: String?
    @State private var inputText = ""
    @State private var showEmoji = false
    @State private var emojiTab: ChatEmojiTab = .emoji
    @State private var stickers: [Sticker] = []
    @State private var stickersLoading = false
    @State private var stickerUploading = false
    @State private var showStickerPicker = false
    @State private var stickerPickerItem: PhotosPickerItem?
    @State private var pendingDeleteSticker: Sticker?
    /// 存表情：并发点击去重（按媒体地址）与会话内已保存记录。
    @State private var savingStickerUrls: Set<String> = []
    @State private var savedStickerUrls: Set<String> = []
    @State private var showPlus = false
    @State private var isVoiceMode = false
    @State private var voiceCancel = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var permissionAlertMessage: String?
    @State private var showPhotoPicker = false
    @State private var viewerItem: ImageViewerItem?
    @State private var lastReadSent: Int
    @State private var didInitialScroll = false
    @State private var pinnedMessages: [Message] = []
    @State private var pendingScrollId: String?
    @State private var activeSheet: ChatSheet?
    @State private var replyTarget: ChatMessage?
    @State private var reportTarget: ChatMessage?
    @State private var reportReason = ""
    @State private var submittingReport = false
    @State private var lookupUserId: Int?
    @State private var lookupGroup: GroupSummary?
    @State private var lookupChoice: LookupResponse?
    @State private var showLookupUser = false
    @State private var showLookupGroup = false
    @State private var unknownNumber: String?
    @State private var lookingUp = false
    @State private var groupMembers: [GroupMember] = []
    @State private var myGroupRole: String?
    @State private var groupHasPrettyFromDetail: Bool?
    @State private var groupAllMutedFromDetail: Bool?
    @State private var profileGroupId: Int?
    @State private var showGroupMeetingStart = false
    @State private var highlightedId: String?
    @State private var highlightToken = 0
    @State private var jumpingToMessage = false
    @State private var groupCardId: Int?
    @State private var groupCardPreview: GroupSummary?
    @State private var isNearBottom = true
    @State private var newMessageCount = 0
    @State private var lastSeenMessageId: String?
    @State private var mentionDirectory: [String: Int] = [:]
    @State private var mentionRevision = 0
    @State private var mentionPanelVisible = false
    @State private var mentionFilter = ""
    @State private var mentionCandidates: [GroupMentionCandidate] = []
    @State private var mentionRestricted = false
    @State private var mentionLoading = false
    @State private var mentionLoadedGroupId: Int?
    @State private var mentionTriggerOffset: Int?
    /// 图片查看器关闭后保持原滚动位置：只在原本位于底部且有新消息时补滚。
    @State private var viewerOpenedNearBottom = true
    @State private var viewerOpenedLastId: String?
    @State private var suppressAutoScroll = false
    @State private var pendingScrollToBottom = false
    /// 群详情增量状态：成员隐藏 / 封禁 / 群主会员到期。
    @State private var groupInfoFromDetail: Group?
    @State private var activeMeetingFromDetail: ActiveMeeting?
    @State private var activeCallFromDetail: ActiveMeeting?
    @State private var membersHiddenFromDetail = false
    @State private var groupBannedFromDetail = false
    @State private var groupBanReasonFromDetail: String?
    @State private var showVipShop = false

    // 消息多选
    @State private var isSelecting = false
    @State private var selectedMessageIds: Set<String> = []
    @State private var batchBusy = false
    @State private var showBatchDeleteConfirm = false

    // 悬浮消息工具栏 / 键盘滚底
    @State private var actionTarget: ChatMessage?
    @State private var actionAnchor: CGRect = .zero
    @State private var rowFrames: [String: CGRect] = [:]
    @State private var didAppearOnce = false
    @State private var nearBottomBeforeFocus = true
    @State private var showGroupNotice = false

    @StateObject private var recorder = VoiceRecorder()
    @FocusState private var inputFocused: Bool

    init(conversation: Conversation) {
        CrashReporter.mark("ChatView.init id=\(conversation.id)")
        self.conversation = conversation
        _lastReadSent = State(initialValue: ChatReadReceiptStore.value(for: conversation.id))
    }

    let bottomID = "chat-bottom"
    let chatScrollSpace = "chat-scroll"
    let emojis = [
        "😀", "😄", "😁", "😊", "😍", "🥰", "😘", "😎",
        "🤗", "🤔", "😅", "😂", "🥲", "😭", "😡", "🥺",
        "👍", "👏", "🙏", "💪", "🤝", "👌", "✌️", "🤞",
        "❤️", "🧡", "💛", "💚", "💙", "💜", "🔥", "✨",
        "🎉", "🎂", "🌹", "🌻", "🍊", "🍀", "🌈", "☀️",
        "😴", "🤤", "😷", "🤒", "👋", "🤙", "🫶", "🤍"
    ]

    private var current: Conversation {
        app.conversations.first(where: { $0.id == conversation.id }) ?? conversation
    }

    private var isGroup: Bool { current.isGroup }
    private var myId: Int { app.me?.id ?? 0 }
    private var cacheKey: String { "messages-\(conversation.id)" }

    /// 群主或管理员：优先 conversation.myRole/groupOwnerId，群详情返回后再次校准。
    private var groupOwnerIdNow: Int? {
        if let owner = current.groupOwnerId, owner > 0 { return owner }
        if let owner = groupInfoFromDetail?.ownerId, owner > 0 { return owner }
        return groupMembers.first(where: { $0.isOwnerMember })?.user.id
    }

    private var myGroupRoleKey: String {
        let candidates = [
            myGroupRole,
            current.myRole,
            groupMembers.first(where: { $0.user.id == myId })?.role
        ]
        for candidate in candidates {
            let value = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !value.isEmpty { return value }
        }
        return ""
    }

    private var isGroupOwnerNow: Bool {
        guard isGroup else { return false }
        if myGroupRoleKey == "owner" { return true }
        guard let ownerId = groupOwnerIdNow else { return false }
        return myId > 0 && ownerId == myId
    }

    private var isGroupAdminNow: Bool {
        isGroup && myGroupRoleKey == "admin"
    }

    private var isGroupManager: Bool {
        guard isGroup else { return false }
        if isGroupOwnerNow || isGroupAdminNow { return true }
        return current.groupCanManage(myId: myId)
    }

    private var groupMemberRoleMap: [Int: String] {
        var roles: [Int: String] = [:]
        for member in groupMembers {
            let role = (member.role ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if role == "owner" || role == "admin" {
                roles[member.user.id] = role
            } else if member.isAdminMember {
                roles[member.user.id] = "admin"
            }
        }
        if let ownerId = groupOwnerIdNow, ownerId > 0 {
            roles[ownerId] = "owner"
        }
        if myId > 0, (myGroupRoleKey == "owner" || myGroupRoleKey == "admin") {
            roles[myId] = myGroupRoleKey
        }
        return roles
    }

    private func groupRole(of userId: Int) -> String? {
        groupMemberRoleMap[userId]
    }

    /// 全员禁言时，仅群主/管理员可以发言。
    private var allMutedBlocked: Bool {
        isGroup && (groupAllMutedFromDetail ?? current.isAllMuted) && !isGroupManager
    }

    /// 自己被单独禁言（groupMembers 中自己的 mutedUntil 未到期），群主/管理员不受限。
    private var selfMutedBlocked: Bool {
        guard isGroup, !isGroupManager, myId > 0 else { return false }
        guard let member = groupMembers.first(where: { $0.user.id == myId }) else { return false }
        return member.isMuted
    }

    /// 群成员信息是否隐藏（群详情优先，旧会话字段兜底）。
    private var membersHiddenNow: Bool {
        isGroup && (membersHiddenFromDetail || current.isMembersHidden)
    }

    /// 成员隐藏且当前用户不是群主/管理员：不允许查看成员资料。
    private var memberProfilesBlocked: Bool {
        membersHiddenNow && !isGroupManager
    }

    private var groupBannedNow: Bool {
        isGroup && (groupBannedFromDetail || current.isBanned)
    }

    private var groupBanText: String {
        let reason = (groupBanReasonFromDetail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !reason.isEmpty { return reason }
        let fallback = current.banReasonText
        return fallback.isEmpty ? "违反平台规范" : fallback
    }

    /// 群主会员到期 / 人数超限提示（群详情优先）。
    private var ownerVipExpiredNow: Bool {
        groupInfoFromDetail?.ownerVipExpired ?? current.ownerVipExpired ?? false
    }

    private var memberLimitExceededNow: Bool {
        groupInfoFromDetail?.memberLimitExceeded ?? current.memberLimitExceeded ?? false
    }

    private var ownerRenewRequiredNow: Bool {
        groupInfoFromDetail?.ownerRenewRequired ?? current.ownerRenewRequired ?? false
    }

    private var showsGroupLimitBanner: Bool {
        isGroup && !groupBannedNow && (memberLimitExceededNow || ownerRenewRequiredNow)
    }

    private var groupLimitBannerText: String {
        let info = groupInfoFromDetail
        let count = info?.memberCount ?? current.memberCount ?? 0
        let limit = info?.effectiveMemberLimit ?? current.effectiveMemberLimit
        let progress = (limit ?? 0) > 0 ? "\(count)/\(limit ?? 0)" : "\(count)"
        let exceeded = memberLimitExceededNow || ((limit ?? 0) > 0 && count > (limit ?? 0))
        if exceeded && (ownerVipExpiredNow || ownerRenewRequiredNow) {
            return "会员已到期，群人数 \(progress) 已超出上限，请续费"
        }
        if exceeded {
            return "群人数已达上限 \(progress)"
        }
        return "会员已到期，群人数 \(progress) 已超出上限，请续费"
    }

    /// 封禁 / 个人禁言 / 全员禁言均阻止发送。
    private var composerBlocked: Bool {
        groupBannedNow || selfMutedBlocked || allMutedBlocked
    }

    private var composerPlaceholder: String {
        if groupBannedNow { return "群聊已被封禁" }
        if selfMutedBlocked { return "你已被禁言，暂时无法发言" }
        if allMutedBlocked { return "全员禁言中…" }
        return "发消息…"
    }

    private var composerBlockedHint: String {
        if groupBannedNow { return "群聊已被封禁，无法发送消息" }
        if selfMutedBlocked { return "你已被禁言，暂时无法发言" }
        return "全员禁言中，仅群主或管理员可发言"
    }

    private var activeMeetingNow: ActiveMeeting? {
        activeMeetingFromDetail
            ?? current.activeMeeting
            ?? groupInfoFromDetail?.activeMeeting
    }

    /// 群通话优先于群会议展示：同一群同一时刻只会有一个 live 会话。
    private var activeCallNow: ActiveMeeting? {
        activeCallFromDetail
            ?? current.activeCall
            ?? groupInfoFromDetail?.activeCall
    }

    private var lastOwnMessageId: String? {
        messages.last(where: { $0.senderId == myId && $0.serverId != nil })?.localId
    }

    /// 预计算聊天行：id 使用 localId，加载旧消息（insert at 0）后既有行身份保持不变。
    private var displayRows: [ChatDisplayRow] {
        var rows: [ChatDisplayRow] = []
        rows.reserveCapacity(messages.count)
        var previous: ChatMessage?
        for message in messages {
            rows.append(ChatDisplayRow(message: message, previous: previous))
            previous = message
        }
        return rows
    }

    /// 当前长按消息可用的悬浮工具栏动作：复制 / 转发 / 引用 / 撤回 / 收藏 / 置顶 / 存表情 / 删除 / 多选 / 举报。
    private func actions(for message: ChatMessage) -> [ChatMessageAction] {
        var result: [ChatMessageAction] = []
        if message.isRecalled || message.isSystem { return result }
        let canCopy = (message.type == "text" && !message.isCard && !message.isGroupNotice)
            || message.isCard
            || message.isGroupNotice
            || (message.imageCaption != nil)
        if canCopy { result.append(.copy) }
        let hasServerId = (message.serverId ?? 0) > 0
        if hasServerId { result.append(.forward) }
        if hasServerId { result.append(.reply) }
        if canRecall(message) { result.append(.recall) }
        if hasServerId {
            result.append(.favorite)
            let isPinned = pinnedIds.contains(message.serverId ?? 0)
            result.append(isPinned ? .unpin : .pin)
        }
        if message.isVideo { result.append(.saveVideo) }
        if message.isSticker { result.append(.saveSticker) }
        result.append(.delete)
        if isSelectable(message) { result.append(.select) }
        if !isMine(message) { result.append(.report) }
        return result
    }

    private func canRecall(_ message: ChatMessage) -> Bool {
        guard !message.isRecalled, !message.isSystem else { return false }
        if message.canRecall == true { return true }
        if isMine(message) {
            if let allowed = message.canRecall { return allowed }
            return shouldShowRecall(message)
        }
        guard isGroup else { return false }
        if isGroupOwnerNow { return true }
        if isGroupAdminNow {
            let role = groupRole(of: message.senderId)
            return role != "owner" && role != "admin"
        }
        return false
    }

    private func isMine(_ message: ChatMessage) -> Bool { message.senderId == myId }

    private func presentActions(for message: ChatMessage) {
        guard !isSelecting, !batchBusy else { return }
        guard !actions(for: message).isEmpty else { return }
        inputFocused = false
        showEmoji = false
        showPlus = false
        actionAnchor = rowFrames[message.localId] ?? .zero
        withAnimation(.easeOut(duration: 0.14)) {
            actionTarget = message
        }
        // 键盘收起会改变可视区域，稍后按最新行坐标重新定位工具栏。
        let targetId = message.localId
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            guard actionTarget?.localId == targetId,
                  let frame = rowFrames[targetId],
                  frame.height > 0 else { return }
            actionAnchor = frame
        }
    }

    private func closeActions() {
        withAnimation(.easeOut(duration: 0.12)) {
            actionTarget = nil
        }
    }

    private func handleAction(_ action: ChatMessageAction, message: ChatMessage) {
        closeActions()
        switch action {
        case .copy:
            copyMessage(message)
        case .forward:
            beginForward(message)
        case .favorite:
            favorite(message)
        case .delete:
            deleteMessage(message)
        case .select:
            enterSelection(with: message)
        case .reply:
            beginReply(message)
        case .recall:
            recall(message)
        case .pin:
            pin(message)
        case .unpin:
            unpin(message)
        case .saveVideo:
            saveVideo(message)
        case .saveSticker:
            saveStickerFromMessage(message)
        case .report:
            beginReport(message)
        }
    }

    private func copyMessage(_ message: ChatMessage) {
        let text: String
        if let notice = message.groupNotice {
            text = notice.displaySummary
        } else if let card = message.card {
            text = card.previewText
        } else if let caption = message.imageCaption {
            text = caption
        } else {
            text = message.content
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        UIPasteboard.general.string = text
        app.showToast("已复制")
    }

    private func openGroupNotice() {
        guard isGroup, current.groupId != nil else { return }
        showGroupNotice = true
    }

    private var peerOrangeId: String {
        (current.peerOrangeId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 群成员昵称 → 用户 ID；加载失败时用已加载消息的发送者兜底。
    private func makeMentionDirectory() -> [String: Int] {
        var directory: [String: Int] = [:]
        for member in groupMembers {
            let name = member.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, member.user.id != myId else { continue }
            if directory[name] == nil {
                directory[name] = member.user.id
            }
        }
        for message in messages {
            let name = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, message.senderId != myId else { continue }
            if directory[name] == nil {
                directory[name] = message.senderId
            }
        }
        if !isGroup, let peerId = current.peerId, peerId != myId {
            let name = current.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                directory[name] = peerId
            }
        }
        return directory
    }

    /// 多选可选消息：本地好友提示行与已撤回消息不参与批量操作。
    private func isSelectable(_ message: ChatMessage) -> Bool {
        !message.isRecalled && FriendNotice.code(from: message.content) == nil
    }

    private var selectableMessages: [ChatMessage] {
        messages.filter { isSelectable($0) }
    }

    private var selectedMessages: [ChatMessage] {
        messages.filter { selectedMessageIds.contains($0.localId) }
    }

    private var selectedCount: Int { selectedMessages.count }

    private var allSelected: Bool {
        !selectableMessages.isEmpty
            && selectableMessages.allSatisfy { selectedMessageIds.contains($0.localId) }
    }

    private var chatTitleView: some View {
        HStack(spacing: 4) {
            Text(current.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(
                    isGroup
                        ? (current.groupIsPretty ? OCTheme.groupPretty : OCTheme.text)
                        : OCTheme.nicknameColor(
                            vipLevel: current.effectivePeerVipLevel,
                            pretty: current.peerIsPretty,
                            fallback: OCTheme.text
                        )
                )
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)
            if isGroup {
                // 有群靓号时只展示「群靓」胶囊，不把群靓号号码塞进徽章。
                if !current.groupPrettyNumber.isEmpty {
                    OCGroupPrettyBadge(height: 15)
                } else if !current.groupNumber.isEmpty {
                    OCOrangeIdBadge(number: current.groupNumber, pretty: false, height: 15)
                }
            } else {
                if current.effectivePeerVipLevel > 0 {
                    OCVipBadge(level: current.effectivePeerVipLevel, height: 13)
                }
                if current.peerIsPretty, !peerOrangeId.isEmpty {
                    OCPersonalPrettyBadge(number: peerOrangeId, height: 15)
                } else if !peerOrangeId.isEmpty {
                    OCOrangeIdBadge(number: peerOrangeId, pretty: false, height: 15)
                }
            }
        }
        .frame(maxWidth: 250)
        .allowsHitTesting(false)
    }

    var body: some View {
        chatSheets
    }

    private var chatBase: some View {
        let _ = CrashReporter.markOnce("chatBase")
        return messageList
            .simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .onEnded { value in
                        guard isSelecting, !batchBusy else { return }
                        guard value.startLocation.x <= 24,
                              value.translation.width >= 70,
                              abs(value.translation.height) <= value.translation.width * 0.5 else { return }
                        exitSelection()
                    }
            )
            .background(OCTheme.background.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .navigationBarBackButtonHidden(isSelecting)
            .toolbar {
                if isSelecting {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("取消") {
                            exitSelection()
                        }
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.text)
                        .disabled(batchBusy)
                    }
                    ToolbarItem(placement: .principal) {
                        Text("已选 \(selectedCount) 条")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(1)
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(allSelected ? "取消全选" : "全选") {
                            toggleSelectAll()
                        }
                        .font(.system(size: 15))
                        .foregroundColor(selectableMessages.isEmpty ? OCTheme.secondaryText : OCTheme.primary)
                        .disabled(selectableMessages.isEmpty || batchBusy)
                    }
                } else {
                    ToolbarItem(placement: .principal) {
                        chatTitleView
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        NavigationLink(destination: ChatInfoView(conversation: current)) {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(OCTheme.text)
                        }
                    }
                }
            }
            .toolbar(.hidden, for: .tabBar)
    }

    private var chatNavigation: some View {
        let _ = CrashReporter.markOnce("chatNavigation")
        return chatBase
            .navigationDestination(isPresented: $showLookupUser) {
                if let lookupUserId {
                    UserProfileView(userId: lookupUserId, groupId: profileGroupId)
                }
            }
            .navigationDestination(isPresented: $showVipShop) {
                VipShopView()
            }
            .navigationDestination(isPresented: $showLookupGroup) {
                if let lookupGroup {
                    GroupPreviewView(group: lookupGroup)
                }
            }
            .navigationDestination(
                isPresented: Binding(
                    get: { groupCardId != nil },
                    set: { if !$0 { groupCardId = nil } }
                )
            ) {
                if let groupCardId {
                    GroupProfileView(groupId: groupCardId)
                }
            }
            .navigationDestination(
                isPresented: Binding(
                    get: { groupCardPreview != nil },
                    set: { if !$0 { groupCardPreview = nil } }
                )
            ) {
                if let groupCardPreview {
                    GroupPreviewView(group: groupCardPreview)
                }
            }
            .navigationDestination(isPresented: $showGroupNotice) {
                if let gid = current.groupId {
                    GroupNoticeView(groupId: gid, groupName: current.title, canManage: isGroupManager)
                }
            }
            .navigationDestination(isPresented: $showGroupMeetingStart) {
                if let groupId = current.groupId {
                    GroupMeetingStartView(
                        groupId: groupId,
                        groupName: current.title,
                        groupAvatar: current.avatar
                    )
                }
            }
            .confirmationDialog(
                lookupChoice != nil ? "找到多个结果" : "未找到 \(unknownNumber ?? "")",
                isPresented: Binding(
                    get: { lookupChoice != nil || unknownNumber != nil },
                    set: {
                        if !$0 {
                            lookupChoice = nil
                            unknownNumber = nil
                        }
                    }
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
                if unknownNumber != nil {
                    Button("复制号码") {
                        if let value = unknownNumber {
                            UIPasteboard.general.string = value
                            app.showToast("号码已复制")
                        }
                        unknownNumber = nil
                    }
                    Button("拨号") {
                        if let value = unknownNumber {
                            let digits = value.filter { "0123456789+".contains($0) }
                            if let url = URL(string: "tel://\(digits)") {
                                UIApplication.shared.open(url)
                            }
                        }
                        unknownNumber = nil
                    }
                }
                Button("取消", role: .cancel) {
                    lookupChoice = nil
                    unknownNumber = nil
                }
            }
    }

    private var chatChrome: some View {
        let _ = CrashReporter.markOnce("chatChrome")
        // 用普通 VStack 组合代替 safeAreaInset：
        // safeAreaInset + TextField + NavigationStack 在 iOS 26 上会触发布局循环，
        // 表现为点进会话后主线程被反复布局拖死、最终被系统杀掉。
        return VStack(spacing: 0) {
            meetingLiveBar
            groupStatusBanner
            pinBanner
            chatNavigation
            if isSelecting {
                selectionActionBar
            } else {
                inputArea
            }
        }
        .overlay {
            if recorder.isRecording {
                recordingOverlay
            }
        }
        .overlay {
            messageActionOverlay
        }
    }

    private var chatLifecycle: some View {
        let _ = CrashReporter.markOnce("chatLifecycle")
        return chatChrome
            .onChange(of: inputFocused) { (focused: Bool) in
                if focused {
                    nearBottomBeforeFocus = isNearBottom
                    if isNearBottom {
                        pendingScrollToBottom = true
                    }
                }
            }
            .onChange(of: inputText) { (value: String) in
                updateMentionPanel(value)
                // 输入即落盘：空白等同无草稿，避免会话列表出现空的「[草稿]」。
                if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ChatDrafts.clear(conversationId: conversation.id)
                } else {
                    ChatDrafts.set(value, conversationId: conversation.id)
                }
            }
            .onAppear {
                CrashReporter.mark("ChatView.onAppear id=\(conversation.id)")
                app.currentChatId = conversation.id
                if !app.conversations.isEmpty,
                   !app.conversations.contains(where: { $0.id == conversation.id }) {
                    DispatchQueue.main.async { dismiss() }
                }
                if didAppearOnce {
                    if isGroup {
                        Task { await loadGroupMembers() }
                    }
                } else {
                    didAppearOnce = true
                }
                restoreDraftIfNeeded()
            }
            .onDisappear {
                // 返回/离开时再保存一次，避免输入后立刻返回导致草稿未落盘。
                if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ChatDrafts.set(inputText, conversationId: conversation.id)
                }
                if app.currentChatId == conversation.id {
                    app.currentChatId = nil
                }
                if recorder.isRecording {
                    recorder.cancel()
                }
                VoicePlayer.shared.stop()
            }
    }

    private var chatRealtime: some View {
        let _ = CrashReporter.markOnce("chatRealtime")
        return chatLifecycle
            .onReceive(NotificationCenter.default.publisher(for: .ocNewMessage)) { (notification: Notification) in
                guard let message = notification.userInfo?["message"] as? Message,
                      message.conversationId == conversation.id else { return }
                let isMeetingNotice = message.type == "system"
                    && ((message.content ?? "").contains("群会议")
                        || (message.content ?? "").contains("群通话"))
                handleIncoming(message)
                if isMeetingNotice {
                    Task {
                        await app.refreshConversations()
                        await loadGroupMembers()
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocConversationRemoved)) { (notification: Notification) in
                guard let id = notification.userInfo?["conversationId"] as? Int,
                      id == conversation.id else { return }
                dismiss()
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocReconnected)) { (_: Notification) in
                Task {
                    await refreshLatest()
                    await loadPins()
                    await loadGroupMembers()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupChanged)) { (notification: Notification) in
                guard isGroup else { return }
                if let group = notification.userInfo?["group"] as? Group,
                   group.id == current.groupId {
                    groupHasPrettyFromDetail = group.hasPrettyId
                    groupAllMutedFromDetail = group.isAllMuted
                    groupInfoFromDetail = group
                    if let meeting = group.activeMeeting {
                        activeMeetingFromDetail = meeting
                    }
                    if let call = group.activeCall {
                        activeCallFromDetail = call
                    }
                    if let hidden = group.membersHidden {
                        membersHiddenFromDetail = hidden
                    }
                    if let banned = group.banned {
                        groupBannedFromDetail = banned
                    }
                    let reason = group.banReasonText.trimmingCharacters(in: .whitespacesAndNewlines)
                    groupBanReasonFromDetail = reason.isEmpty ? nil : reason
                    Task { await loadGroupMembers() }
                } else if let gid = notification.userInfo?["groupId"] as? Int,
                          gid == current.groupId {
                    Task { await loadGroupMembers() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupMemberUpdated)) { (notification: Notification) in
                guard isGroup,
                      let gid = notification.userInfo?["groupId"] as? Int,
                      gid == current.groupId,
                      let member = notification.userInfo?["member"] as? GroupMember else { return }
                applyGroupNickname(member)
                if let index = groupMembers.firstIndex(where: { $0.user.id == member.user.id }) {
                    groupMembers[index] = member
                }
                Task { await loadGroupMembers() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupMemberMuted)) { (notification: Notification) in
                guard isGroup,
                      let gid = notification.userInfo?["groupId"] as? Int,
                      gid == current.groupId,
                      let userId = notification.userInfo?["userId"] as? Int,
                      let mutedUntil = notification.userInfo?["mutedUntil"] as? Int64 else { return }
                if let index = groupMembers.firstIndex(where: { $0.user.id == userId }) {
                    groupMembers[index].mutedUntil = mutedUntil
                } else if userId == myId {
                    Task { await loadGroupMembers() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocMessageUpdated)) { (notification: Notification) in
                guard let id = notification.userInfo?["conversationId"] as? Int,
                      id == conversation.id,
                      let message = notification.userInfo?["message"] as? Message else { return }
                let converted = ChatMessage.from(message)
                if let index = messages.firstIndex(where: { $0.serverId == converted.serverId }) {
                    messages[index] = converted
                    saveMessages()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocMessageRecalled)) { (notification: Notification) in
                guard let id = notification.userInfo?["conversationId"] as? Int,
                      id == conversation.id else { return }
                handleRecalled(notification.userInfo)
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocMessagePinned)) { (notification: Notification) in
                guard let id = notification.userInfo?["conversationId"] as? Int,
                      id == conversation.id else { return }
                Task { await loadPins() }
            }
    }

    private var chatRealtimeMore: some View {
        let _ = CrashReporter.markOnce("chatRealtimeMore")
        return chatRealtime
            .onReceive(NotificationCenter.default.publisher(for: .ocJumpToChatMessage)) { (notification: Notification) in
                guard let id = notification.userInfo?["conversationId"] as? Int,
                      id == conversation.id else { return }
                let serverId = notification.userInfo?["messageId"] as? Int ?? 0
                let localId = notification.userInfo?["localId"] as? String
                Task { @MainActor in
                    // 等搜索页与聊天信息页退场后再滚动，避免转场动画中定位失效。
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    if let localId, messages.contains(where: { $0.localId == localId }) {
                        focusMessage(localId: localId)
                    } else if serverId > 0 {
                        jumpToMessage(serverId)
                    } else if let localId {
                        // 只有 localId 时也要等首屏缓存落地后再确认一次。
                        await waitForInitialLoadIfNeeded()
                        if let match = messages.first(where: { $0.localId == localId }) {
                            focusMessage(localId: match.localId)
                        } else {
                            app.showToast("消息已不在当前聊天记录中")
                        }
                    } else {
                        app.showToast("消息已不在当前聊天记录中")
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocCallFinished)) { (notification: Notification) in
                // 通话结束后服务端会落一条通话系统消息，刷新当前会话消息与列表。
                guard let id = notification.userInfo?["conversationId"] as? Int,
                      id == conversation.id else { return }
                Task { await refreshLatest() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupCallStarted)) { (notification: Notification) in
                guard isGroup,
                      let gid = notification.userInfo?["groupId"] as? Int,
                      gid == current.groupId else { return }
                Task {
                    await app.refreshConversations()
                    await refreshLatest()
                    await loadGroupMembers()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ocGroupSessionEnded)) { (notification: Notification) in
                guard isGroup,
                      let gid = notification.userInfo?["groupId"] as? Int,
                      gid == current.groupId else { return }
                Task {
                    await refreshLatest()
                    await app.refreshConversations()
                    await loadGroupMembers()
                }
            }
    }

    private var chatSheets: some View {
        let _ = CrashReporter.markOnce("chatSheets")
        return chatRealtimeMore
            .photosPicker(
                isPresented: $showPhotoPicker,
                selection: $photoItems,
                maxSelectionCount: 9,
                matching: .any(of: [.images, .videos])
            )
            .onChange(of: photoItems) { (newValues: [PhotosPickerItem]) in
                guard !newValues.isEmpty else { return }
                let items = newValues
                Task { @MainActor in
                    photoItems = []
                    await sendPickedMedia(items)
                }
            }
            .fullScreenCover(item: $viewerItem) { item in
                ImageViewer(item: item)
            }
            .onChange(of: viewerItem == nil) { (isClosed: Bool) in
                guard isClosed else { return }
                handleViewerDismissed()
            }
            .alert(
                "需要权限",
                isPresented: Binding(
                    get: { permissionAlertMessage != nil },
                    set: { if !$0 { permissionAlertMessage = nil } }
                )
            ) {
                Button("去设置") {
                    permissionAlertMessage = nil
                    OCPermission.openSettings()
                }
                Button("取消", role: .cancel) {
                    permissionAlertMessage = nil
                }
            } message: {
                Text(permissionAlertMessage ?? "")
            }
            .sheet(item: $activeSheet, onDismiss: { batchBusy = false }) { sheet in
                switch sheet {
                case .camera:
                    CameraPicker { image in
                        sendImage(image)
                    }
                    .ignoresSafeArea()
                case .forward(let message):
                    ForwardPickerView(message: message)
                case .forwardBatch(let batch):
                    ForwardPickerView(messages: batch) { sent, failed, error in
                        batchBusy = false
                        guard sent > 0 else {
                            app.showToast(error ?? "转发失败")
                            return
                        }
                        exitSelection()
                        if failed > 0 {
                            app.showToast("已转发 \(sent) 条，\(failed) 条失败")
                        } else {
                            app.showToast("已转发 \(sent) 条")
                        }
                    }
                case .report:
                    reportSheet
                case .cardComposer(let kind):
                    MoneyComposerSheet(
                        kind: kind,
                        conversationId: conversation.id,
                        isGroup: isGroup,
                        peerId: current.peerId ?? 0,
                        peerName: current.title,
                        members: groupMembers,
                        myId: myId
                    ) { message in
                        activeSheet = nil
                        if let message {
                            insertSentMessage(message)
                        } else {
                            app.showToast("已发送")
                            Task { await refreshLatest() }
                        }
                    }
                case .cardDetail(let card):
                    cardDetailSheet(card)
                case .pinnedList:
                    pinnedListSheet
                }
            }
    }

    // MARK: - 消息悬浮工具栏

    @ViewBuilder
    private var messageActionOverlay: some View {
        if let target = actionTarget {
            GeometryReader { geo in
                let items = actions(for: target)
                let barSize = ChatFloatingActionBar.layoutSize(for: items.count)
                let barWidth = min(geo.size.width - 16, barSize.width)
                let barHeight = barSize.height
                let origin = geo.frame(in: .global).origin
                let anchor = CGRect(
                    x: actionAnchor.minX - origin.x,
                    y: actionAnchor.minY - origin.y,
                    width: actionAnchor.width,
                    height: actionAnchor.height
                )
                let hasAnchor = actionAnchor.width > 0 && actionAnchor.height > 0
                let gap: CGFloat = 10
                let pointerWidth: CGFloat = 14
                let pointerHeight: CGFloat = 8
                let spaceAbove = anchor.minY - gap - 4
                let spaceBelow = geo.size.height - anchor.maxY - gap - 8
                let fitsAbove = spaceAbove >= barHeight
                let fitsBelow = spaceBelow >= barHeight
                let showAbove = hasAnchor
                    ? (fitsAbove || (!fitsBelow && anchor.minY > geo.size.height - anchor.maxY))
                    : true
                let rawY = hasAnchor
                    ? (showAbove ? anchor.minY - gap - barHeight / 2 : anchor.maxY + gap + barHeight / 2)
                    : barHeight / 2 + 20
                let rawX = hasAnchor ? anchor.midX : geo.size.width / 2
                let minCenterX = barWidth / 2 + 8
                let maxCenterX = max(minCenterX, geo.size.width - barWidth / 2 - 8)
                let centerX = min(max(rawX, minCenterX), maxCenterX)
                let minCenterY = showAbove
                    ? barHeight / 2 + 4
                    : barHeight / 2 + pointerHeight + 6
                let maxCenterY = max(
                    minCenterY,
                    showAbove
                        ? geo.size.height - barHeight / 2 - pointerHeight - 6
                        : geo.size.height - barHeight / 2 - 8
                )
                let centerY = min(max(rawY, minCenterY), maxCenterY)
                let pointerLeft = pointerWidth / 2 + 4
                let pointerRight = max(pointerLeft, barWidth - pointerWidth / 2 - 4)
                let pointerX = min(
                    max((hasAnchor ? anchor.midX : centerX) - (centerX - barWidth / 2), pointerLeft),
                    pointerRight
                )

                ZStack(alignment: .topLeading) {
                    Color.clear
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            closeActions()
                        }

                    ZStack {
                        ChatFloatingActionBar(items: items, disabled: batchBusy) { action in
                            handleAction(action, message: target)
                        }
                        .frame(width: barWidth, height: barHeight)

                        if hasAnchor {
                            ChatActionBarPointer(pointsDown: showAbove)
                                .fill(ChatFloatingActionBar.fill)
                                .frame(width: pointerWidth, height: pointerHeight)
                                .position(
                                    x: pointerX,
                                    y: showAbove
                                        ? barHeight + pointerHeight / 2
                                        : -pointerHeight / 2
                                )
                        }
                    }
                    .frame(width: barWidth, height: barHeight)
                    .position(x: centerX, y: centerY)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
        }
    }

    // MARK: - 消息列表

    private var messageList: some View {
        let _ = CrashReporter.markOnce("messageList")
        return GeometryReader { viewport in
            ScrollViewReader { proxy in
                let mentions = mentionDirectory
                ScrollView {
                    LazyVStack(spacing: 20) {
                        if hasMore && !messages.isEmpty {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .scaleEffect(0.7)
                                Text(isLoadingOlder ? "加载中…" : "上拉加载更多")
                                    .font(.system(size: 12))
                                    .foregroundColor(OCTheme.secondaryText)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .onAppear {
                                guard didInitialScroll else { return }
                                Task { await loadOlder(proxy: proxy) }
                            }
                        }

                        if isLoadingLatest && messages.isEmpty {
                            OCLoadingView()
                                .padding(.top, 100)
                        }

                        if messages.isEmpty && !isLoadingLatest {
                            if let errorText {
                                OCErrorView(message: errorText) {
                                    Task { await refreshLatest() }
                                }
                                .padding(.top, 80)
                            } else {
                                OCEmptyState(
                                    icon: "bubble.left.and.bubble.right",
                                    title: "还没有消息，打个招呼吧",
                                    subtitle: "发送第一条消息，开启这段聊天",
                                    actionTitle: "打招呼"
                                ) {
                                    inputFocused = true
                                }
                                .padding(.top, 60)
                            }
                        }

                        ForEach(displayRows) { row in
                            // 时间分隔：与上一条间隔超过 5 分钟、或跨了天，就插入一行日期。
                            // 之前 displayRows 只把 previous 一路透传，没有任何一处真正渲染它，
                            // 所以聊天记录里完全没有时间参照，翻旧消息看不出是哪天说的。
                            if let divider = timeDivider(for: row) {
                                Text(divider)
                                    .font(.system(size: 11))
                                    .foregroundColor(OCTheme.secondaryText)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(OCTheme.fieldBackground)
                                    .clipShape(Capsule())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 2)
                                    .id("time-\(row.id)")
                            }
                            messageRow(
                                row.message,
                                previous: row.previous,
                                mentions: mentions
                            )
                            .id(row.id)
                            .transition(
                                .asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .opacity
                                )
                            )
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(bottomID)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    .background(
                        GeometryReader { geometry in
                            Color.clear.preference(
                                key: ChatContentBottomKey.self,
                                value: geometry.frame(in: .named(chatScrollSpace)).maxY
                            )
                        }
                    )
                }
                .coordinateSpace(name: chatScrollSpace)
                .scrollDismissesKeyboard(.interactively)
                .refreshable {
                    await refreshLatest()
                }
                .onPreferenceChange(ChatContentBottomKey.self) { contentBottom in
                    updateNearBottom(
                        contentBottom: contentBottom,
                        viewportHeight: viewport.size.height
                    )
                }
                .onPreferenceChange(ChatRowFrameKey.self) { frames in
                    // 行坐标每次布局都会重算，值不变时不要再写 @State，避免布局循环。
                    if frames != rowFrames {
                        rowFrames = frames
                    }
                }
                .onChange(of: viewport.size.height) { _ in
                    // 键盘弹出/收起：原本在底部附近时保持贴底，用户上滑后不再自动跟随。
                    if inputFocused && nearBottomBeforeFocus {
                        pendingScrollToBottom = true
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { _ in
                            if actionTarget != nil {
                                closeActions()
                            }
                        }
                )
                .overlay(alignment: .bottomTrailing) {
                    scrollToBottomButton(proxy: proxy)
                }
                .onChange(of: messages.last?.localId) { value in
                    handleLastMessageChange(value, proxy: proxy)
                }
                .onChange(of: pendingScrollId) { value in
                    guard let value else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(value, anchor: .center)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(value, anchor: .center)
                        }
                    }
                    pendingScrollId = nil
                }
                .onChange(of: pendingScrollToBottom) { value in
                    guard value else { return }
                    pendingScrollToBottom = false
                    scrollToBottom(proxy, animated: true)
                }
                .task {
                    CrashReporter.mark("messageList task")
                    rebuildMentionDirectory()
                    await initialLoad(proxy: proxy)
                }
                .onChange(of: messages.map { $0.localId }) { _ in
                    rebuildMentionDirectory()
                }
                .onChange(of: groupMembers.map { $0.user.id }) { _ in
                    rebuildMentionDirectory()
                }
                .onChange(of: current.title) { _ in
                    rebuildMentionDirectory()
                }
            }
        }
    }

    // MARK: - 滚动 / 新消息提示

    @ViewBuilder
    private func scrollToBottomButton(proxy: ScrollViewProxy) -> some View {
        if didInitialScroll && !isNearBottom {
            Button {
                OCHaptics.selection()
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    newMessageCount = 0
                }
                isNearBottom = true
                lastSeenMessageId = messages.last?.localId
                scrollToBottom(proxy, animated: true)
            } label: {
                ZStack(alignment: .topTrailing) {
                    Circle()
                        .fill(OCTheme.card)
                        .frame(width: 42, height: 42)
                        .overlay(Circle().stroke(OCTheme.separator.opacity(0.6), lineWidth: 0.7))
                        .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 4)
                    Image(systemName: "arrow.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                        .frame(width: 42, height: 42)
                    if newMessageCount > 0 {
                        Text(newMessageCount > 99 ? "99+" : "\(newMessageCount)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(OCTheme.danger)
                            .clipShape(Capsule())
                            .offset(x: 7, y: -7)
                    }
                }
                .contentShape(Circle())
            }
            .buttonStyle(OCPressButtonStyle())
            .padding(.trailing, 14)
            .padding(.bottom, 12)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
            .accessibilityLabel(
                newMessageCount > 0
                    ? Text("有 \(newMessageCount) 条新消息，回到底部")
                    : Text("回到底部")
            )
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        DispatchQueue.main.async {
            if animated && !reduceMotion {
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo(bottomID, anchor: .bottom)
                }
            } else {
                proxy.scrollTo(bottomID, anchor: .bottom)
            }
        }
    }

    private func updateNearBottom(contentBottom: CGFloat, viewportHeight: CGFloat) {
        guard didInitialScroll, !suppressAutoScroll else { return }
        let near = contentBottom - viewportHeight < 150
        if near != isNearBottom {
            isNearBottom = near
        }
        if inputFocused {
            // 键盘展开期间以用户当前是否贴底为准，手动上滑后不再自动跟随。
            nearBottomBeforeFocus = near
        }
        if near {
            if newMessageCount != 0 {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    newMessageCount = 0
                }
            }
            if lastSeenMessageId != messages.last?.localId {
                lastSeenMessageId = messages.last?.localId
            }
        }
    }

    private func handleLastMessageChange(_ value: String?, proxy: ScrollViewProxy) {
        guard let value, didInitialScroll else { return }
        let latestIsSystem = messages.last?.isSystem == true
        let latestIsMine = messages.last?.senderId == myId
        let followsKeyboard = inputFocused && nearBottomBeforeFocus
        if latestIsSystem {
            guard !suppressAutoScroll else { return }
            if newMessageCount != 0 {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    newMessageCount = 0
                }
            }
            lastSeenMessageId = value
            scrollToBottom(proxy, animated: true)
            return
        }
        if latestIsMine || isNearBottom || followsKeyboard {
            guard !suppressAutoScroll else { return }
            if newMessageCount != 0 {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    newMessageCount = 0
                }
            }
            lastSeenMessageId = value
            scrollToBottom(proxy, animated: true)
            return
        }
        var count = max(1, newMessageCount + 1)
        if let anchor = lastSeenMessageId,
           let anchorIndex = messages.firstIndex(where: { $0.localId == anchor }),
           let latestIndex = messages.firstIndex(where: { $0.localId == value }) {
            count = max(1, latestIndex - anchorIndex)
        }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            newMessageCount = count
        }
    }

    /// 关闭图片查看器：保持打开前的滚动位置；只有原本在底部且期间来了新消息才补滚到底。
    private func handleViewerDismissed() {
        let latest = messages.last?.localId
        let wasNearBottom = viewerOpenedNearBottom
        isNearBottom = wasNearBottom
        suppressAutoScroll = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            suppressAutoScroll = false
        }
        if wasNearBottom {
            newMessageCount = 0
            lastSeenMessageId = latest
            if latest != viewerOpenedLastId {
                pendingScrollToBottom = true
            }
        } else if let openedId = viewerOpenedLastId, let latest,
                  let openedIndex = messages.firstIndex(where: { $0.localId == openedId }),
                  let latestIndex = messages.firstIndex(where: { $0.localId == latest }),
                  latestIndex > openedIndex {
            let delta = max(1, latestIndex - openedIndex)
            newMessageCount = max(newMessageCount, delta)
        }
        viewerOpenedLastId = nil
    }

    private func rebuildMentionDirectory() {
        let next = makeMentionDirectory()
        guard next != mentionDirectory else { return }
        mentionDirectory = next
        mentionRevision += 1
    }

    // MARK: - 消息行 / 长按菜单

    @ViewBuilder
    private func messageRow(
        _ message: ChatMessage,
        previous: ChatMessage?,
        mentions: [String: Int]
    ) -> some View {
        if isSelecting {
            HStack(alignment: .top, spacing: 0) {
                if isSelectable(message) {
                    selectionIndicator(message)
                }
                messageRowContent(message, previous: previous, mentions: mentions)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                toggleSelection(message)
            }
        } else {
            messageRowContent(message, previous: previous, mentions: mentions)
        }
    }

    /// 多选左侧勾选圈；选择模式下气泡内容禁用命中，点击整行切换选中。
    private func selectionIndicator(_ message: ChatMessage) -> some View {
        let selected = selectedMessageIds.contains(message.localId)
        return Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 22))
            .foregroundColor(selected ? OCTheme.primary : OCTheme.separator)
            .frame(width: 26)
            .padding(.top, 10)
            .accessibilityLabel(selected ? Text("取消选择") : Text("选择消息"))
    }

    @ViewBuilder
    private func messageRowContent(
        _ message: ChatMessage,
        previous: ChatMessage?,
        mentions: [String: Int]
    ) -> some View {
        if let code = FriendNotice.code(from: message.content) {
            friendNoticeRow(code)
        } else if message.isSystem {
            ChatMessageRow(
                message: message,
                previous: previous,
                isGroup: isGroup,
                isMine: message.senderId == myId,
                peerReadId: app.peerReads[current.id] ?? 0,
                showReadState: false,
                onRetry: { retry(message) },
                onImageTap: { openImage(message) },
                onVoiceTap: { playVoice(message) },
                onLookup: { performLookup($0) },
                onLongPress: { presentActions(for: message) },
                mentionDirectory: mentions,
                mentionRevision: mentionRevision,
                isHighlighted: highlightedId == message.localId,
                isActionSelected: actionTarget?.localId == message.localId
            )
        } else {
            ChatMessageRow(
                message: message,
                previous: previous,
                isGroup: isGroup,
                isMine: message.senderId == myId,
                peerReadId: app.peerReads[current.id] ?? 0,
                showReadState: !isGroup && message.localId == lastOwnMessageId,
                onRetry: { retry(message) },
                onImageTap: { openImage(message) },
                onVoiceTap: { playVoice(message) },
                onLookup: { performLookup($0) },
                onAvatarTap: { openSenderProfile(message) },
                onMention: { mentionSender(message) },
                onLongPress: { presentActions(for: message) },
                onReplyTap: { jumpToMessage($0) },
                onMentionUser: { openProfile(userId: $0) },
                onCardTap: { activeSheet = .cardDetail($0) },
                onCallCardTap: { openCallCard($0) },
                onNoticeTap: { openGroupNotice() },
                onGroupCardTap: { openGroupCard($0) },
                onUserCardTap: { openUserCard($0) },
                mentionDirectory: mentions,
                mentionRevision: mentionRevision,
                isHighlighted: highlightedId == message.localId,
                isActionSelected: actionTarget?.localId == message.localId,
                peerName: current.title
            )
            .contentShape(Rectangle())
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: ChatRowFrameKey.self,
                        value: [message.localId: proxy.frame(in: .global)]
                    )
                }
            )
        }
    }

    private func performLookup(_ value: String) {
        let q = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !lookingUp else { return }
        lookingUp = true
        Task {
            do {
                let response: LookupResponse = try await APIClient.shared.lookup(q)
                if response.user != nil, response.group != nil {
                    lookupChoice = response
                } else if let user = response.user {
                    profileGroupId = nil
                    lookupUserId = user.id
                    showLookupUser = true
                } else if let group = response.group {
                    lookupGroup = group
                    showLookupGroup = true
                } else {
                    unknownNumber = q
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

    @ViewBuilder
    private func beginReply(_ message: ChatMessage) {
        guard !message.isRecalled, !message.isSystem, (message.serverId ?? 0) > 0 else {
            app.showToast("该消息暂不能回复")
            return
        }
        replyTarget = message
        appendReplyMention(message)
        isVoiceMode = false
        showEmoji = false
        showPlus = false
        Task { @MainActor in
            inputFocused = true
        }
    }

    private func appendReplyMention(_ message: ChatMessage) {
        guard message.senderId != myId else { return }
        let name = replySenderName(message).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let token = "@\(name)"
        let alreadyMentioned = inputText.contains(token + " ")
            || inputText.contains(token + "\n")
            || inputText.hasSuffix(token)
        if alreadyMentioned {
            if !inputText.hasSuffix(" ") && !inputText.hasSuffix("\n") {
                inputText += " "
            }
            return
        }
        if !inputText.isEmpty && !inputText.hasSuffix(" ") && !inputText.hasSuffix("\n") {
            inputText += " "
        }
        inputText += token + " "
    }

    private func mentionSender(_ message: ChatMessage) {
        guard isGroup, message.senderId != myId else { return }
        let name = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            app.showToast("暂时无法获取昵称")
            return
        }
        let token = "@\(name) "
        if inputText.isEmpty || inputText.hasSuffix(" ") || inputText.hasSuffix("\n") {
            inputText += token
        } else {
            inputText += " " + token
        }
        isVoiceMode = false
        showEmoji = false
        showPlus = false
        Task { @MainActor in
            inputFocused = true
        }
    }

    private func updateMentionPanel(_ text: String) {
        guard isGroup, !composerBlocked, let at = text.lastIndex(of: "@") else {
            closeMentionPanel()
            return
        }
        let suffix = String(text[text.index(after: at)...])
        guard !suffix.contains("\n"), !suffix.contains(" "), suffix.count <= 40 else {
            closeMentionPanel()
            return
        }
        if at != text.startIndex {
            let previous = text[text.index(before: at)]
            guard previous.isWhitespace else {
                closeMentionPanel()
                return
            }
        }
        mentionTriggerOffset = text.distance(from: text.startIndex, to: at)
        mentionFilter = suffix
        mentionPanelVisible = true
        loadMentionCandidatesIfNeeded()
    }

    /// 进入会话（含从下级页面返回）时回填未发送的草稿；TextField 拿到文本后聚焦，光标自然落在末尾。
    private func restoreDraftIfNeeded() {
        guard inputText.isEmpty,
              let draft = ChatDrafts.get(conversationId: conversation.id) else { return }
        inputText = draft
        Task { @MainActor in
            inputFocused = true
        }
    }

    private func closeMentionPanel() {
        mentionPanelVisible = false
        mentionFilter = ""
        mentionTriggerOffset = nil
    }

    private func cancelMention() {
        if let offset = mentionTriggerOffset,
           offset >= 0,
           offset <= inputText.count {
            let start = inputText.index(inputText.startIndex, offsetBy: offset)
            inputText = String(inputText[..<start])
        }
        closeMentionPanel()
    }

    private func loadMentionCandidatesIfNeeded() {
        guard isGroup, let groupId = current.groupId else { return }
        if mentionLoadedGroupId == groupId { return }
        mentionLoading = true
        Task {
            do {
                let response = try await APIClient.shared.fetchGroupMentionCandidates(groupId: groupId)
                mentionCandidates = response.members
                mentionRestricted = response.restricted
                mentionLoadedGroupId = groupId
            } catch {
                mentionCandidates = localMentionCandidates()
                mentionRestricted = false
                mentionLoadedGroupId = groupId
            }
            mentionLoading = false
        }
    }

    private func localMentionCandidates() -> [GroupMentionCandidate] {
        groupMembers
            .filter { $0.user.id != myId }
            .map { member in
                GroupMentionCandidate(
                    id: member.user.id,
                    nickname: member.user.nickname,
                    avatar: member.user.avatar,
                    orangeId: member.user.orangeId,
                    prettyId: member.user.isPretty,
                    role: member.role,
                    groupNickname: member.groupNickname
                )
            }
    }

    private var filteredMentionCandidates: [GroupMentionCandidate] {
        let query = mentionFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return mentionCandidates }
        return mentionCandidates.filter { candidate in
            let names = [
                candidate.displayName,
                candidate.nickname ?? "",
                candidate.groupNickname ?? ""
            ]
            return names.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    private var showsMentionAll: Bool {
        guard isGroupManager else { return false }
        let query = mentionFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || "全体成员".localizedCaseInsensitiveContains(query)
    }

    private func insertMention(_ name: String) {
        let token = "@\(name) "
        if let offset = mentionTriggerOffset,
           offset >= 0,
           offset <= inputText.count {
            let start = inputText.index(inputText.startIndex, offsetBy: offset)
            inputText = String(inputText[..<start]) + token
        } else if inputText.isEmpty || inputText.hasSuffix(" ") || inputText.hasSuffix("\n") {
            inputText += token
        } else {
            inputText += " " + token
        }
        mentionLoadedGroupId = current.groupId
        closeMentionPanel()
        isVoiceMode = false
        showEmoji = false
        showPlus = false
        Task { @MainActor in
            inputFocused = true
        }
    }

    private func openSenderProfile(_ message: ChatMessage) {
        guard message.senderId != myId, message.senderId > 0 else { return }
        guard !memberProfilesBlocked else {
            app.showToast("群成员信息已隐藏")
            return
        }
        profileGroupId = isGroup ? current.groupId : nil
        lookupUserId = message.senderId
        showLookupUser = true
    }

    private func replySenderName(_ message: ChatMessage) -> String {
        let name = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        if message.senderId == myId { return "我" }
        if isGroup { return "群成员" }
        let title = current.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "对方" : title
    }

    private func replyContext(for message: ChatMessage) -> ReplyTo? {
        guard !message.isRecalled, !message.isSystem, let serverId = message.serverId, serverId > 0 else { return nil }
        return ReplyTo(
            messageId: serverId,
            senderId: message.senderId,
            senderName: replySenderName(message),
            type: message.type,
            preview: ChatPreview.preview(message)
        )
    }

    private var pinnedIds: Set<Int> {
        Set(pinnedMessages.map { $0.id })
    }

    private func shouldShowRecall(_ message: ChatMessage) -> Bool {
        guard message.senderId == myId, !message.isRecalled else { return false }
        if message.serverId == nil {
            return message.status == .sending
        }
        guard message.status == .sent else { return false }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        return now >= message.createdAt && now - message.createdAt <= 120_000
    }

    private func beginForward(_ message: ChatMessage) {
        activeSheet = .forward(message)
    }

    private func beginReport(_ message: ChatMessage) {
        guard message.serverId != nil else {
            app.showToast("消息发送中，请稍后")
            return
        }
        reportTarget = message
        reportReason = ""
        activeSheet = .report(message)
    }

    private func favorite(_ message: ChatMessage) {
        guard let id = message.serverId else {
            app.showToast("消息发送中，请稍后")
            return
        }
        Task {
            do {
                try await app.favoriteMessage(id: id)
                app.showToast("已收藏")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "收藏失败")
            }
        }
    }

    /// 长按自定义表情「存表情」：并发点击只发一次请求，已在表情包中的地址直接提示。
    private func saveStickerFromMessage(_ message: ChatMessage) {
        let rawUrl = message.mediaUrl.isEmpty
            ? (MediaContent.mediaURL(from: message.content) ?? "")
            : message.mediaUrl
        let url = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else {
            app.showToast("表情地址无效")
            return
        }
        guard !savingStickerUrls.contains(url) else { return }
        if savedStickerUrls.contains(url) || stickers.contains(where: { $0.url == url }) {
            app.showToast("该表情已在表情包中")
            return
        }
        let size = MediaContent.size(from: message.content) ?? message.mediaSize
        savingStickerUrls.insert(url)
        Task {
            defer { savingStickerUrls.remove(url) }
            // 未打开过表情面板时先拉一次，避免重复收藏同一张表情。
            if stickers.isEmpty {
                await loadStickers()
                if stickers.contains(where: { $0.url == url }) {
                    app.showToast("该表情已在表情包中")
                    return
                }
            }
            do {
                if let created = try await APIClient.shared.addSticker(
                    url: url,
                    width: size?.width,
                    height: size?.height
                ) {
                    stickers.removeAll { $0.id == created.id || $0.url == created.url }
                    stickers.insert(created, at: 0)
                } else {
                    await loadStickers(force: true)
                }
                savedStickerUrls.insert(url)
                app.showToast("已添加到表情")
            } catch let error as ApiError {
                app.showToast(error.message)
            } catch {
                app.showToast("存表情失败，请重试")
            }
        }
    }

    private func pin(_ message: ChatMessage) {
        guard let id = message.serverId else {
            app.showToast("消息发送中，请稍后")
            return
        }
        Task {
            do {
                try await app.pinMessage(id: id)
                await loadPins()
                app.showToast("已置顶")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "置顶失败")
            }
        }
    }

    private func unpin(_ message: ChatMessage) {
        guard let id = message.serverId else { return }
        Task {
            do {
                try await app.unpinMessage(id: id)
                pinnedMessages.removeAll(where: { $0.id == id })
                await loadPins()
                app.showToast("已取消置顶")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "取消置顶失败")
            }
        }
    }

    private func unpinPinned(_ message: Message) {
        Task {
            do {
                try await app.unpinMessage(id: message.id)
                pinnedMessages.removeAll(where: { $0.id == message.id })
                await loadPins()
                app.showToast("已取消置顶")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "取消置顶失败")
            }
        }
    }

    private func recall(_ message: ChatMessage) {
        guard let id = message.serverId else {
            app.showToast("消息发送中，请稍后")
            return
        }
        guard message.status == .sent else {
            app.showToast("消息发送中，请稍后")
            return
        }
        guard canRecall(message) else {
            app.showToast("没有撤回该消息的权限")
            return
        }
        Task {
            do {
                _ = try await app.recallMessage(id: id)
                if let index = messages.firstIndex(where: { $0.serverId == id }) {
                    messages[index].recalled = true
                    messages[index].content = ""
                    messages[index].mediaUrl = ""
                    messages[index].canRecall = false
                    if messages[index].senderId != myId {
                        messages[index].recalledByRole = isGroupManager
                            ? (isGroupOwnerNow ? "owner" : "admin")
                            : nil
                        messages[index].recalledByName = app.me?.nickname
                    }
                    saveMessages()
                }
                pinnedMessages.removeAll(where: { $0.id == id })
                if replyTarget?.serverId == id {
                    replyTarget = nil
                }
                app.showToast("已撤回")
                await app.refreshConversations()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "撤回失败")
            }
        }
    }

    private func deleteMessage(_ message: ChatMessage) {
        guard let id = message.serverId else {
            messages.removeAll(where: { $0.localId == message.localId })
            saveMessages()
            return
        }
        Task {
            do {
                try await app.deleteMessage(id: id)
                messages.removeAll(where: { $0.serverId == id })
                pinnedMessages.removeAll(where: { $0.id == id })
                if replyTarget?.serverId == id {
                    replyTarget = nil
                }
                saveMessages()
                app.showToast("已删除")
                await app.refreshConversations()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "删除失败")
            }
        }
    }

    private func handleRecalled(_ info: [AnyHashable: Any]?) {
        guard let messageId = info?["messageId"] as? Int else { return }
        if replyTarget?.serverId == messageId {
            replyTarget = nil
        }
        if let index = messages.firstIndex(where: { $0.serverId == messageId }) {
            messages[index].recalled = true
            messages[index].content = ""
            messages[index].mediaUrl = ""
            messages[index].canRecall = false
            saveMessages()
        }
        pinnedMessages.removeAll(where: { $0.id == messageId })
    }

    private func loadPins() async {
        do {
            let response: PinListResponse = try await APIClient.shared.fetchPins(conversationId: conversation.id)
            pinnedMessages = response.messages
        } catch {
            // 置顶拉取失败不阻断聊天
        }
    }

    private func scrollToPinned(_ message: Message) {
        jumpToMessage(message.id)
    }

    /// 点击回复引用/置顶：按 serverId 定位已加载消息，滚动并短暂高亮。
    private func jumpToMessage(_ serverId: Int) {
        guard serverId > 0 else {
            app.showToast("原消息不可用")
            return
        }
        if let match = messages.first(where: { $0.serverId == serverId }) {
            focusMessage(localId: match.localId)
            return
        }
        Task { @MainActor in
            // 搜索页在聊天页首屏加载完成前就可能把跳转通知发过来，先等首屏落地再补历史。
            await waitForInitialLoadIfNeeded()
            if let match = messages.first(where: { $0.serverId == serverId }) {
                focusMessage(localId: match.localId)
                return
            }
            await loadUntilMessageFound(serverId)
        }
    }

    private func waitForInitialLoadIfNeeded() async {
        var waited = 0
        while !didInitialScroll && waited < 60 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            waited += 1
        }
    }

    private func focusMessage(localId: String) {
        highlightToken += 1
        let token = highlightToken
        withAnimation(.easeInOut(duration: 0.18)) {
            highlightedId = localId
        }
        pendingScrollId = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            guard highlightToken == token else { return }
            pendingScrollId = localId
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            guard highlightToken == token else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                highlightedId = nil
            }
        }
    }

    /// 原消息不在当前 30 条里时，向前补拉最多 8 页（与 Android requestMessageHighlight 对齐）再定位。
    private func loadUntilMessageFound(_ serverId: Int) async {
        guard !jumpingToMessage else { return }
        jumpingToMessage = true
        defer { jumpingToMessage = false }

        var attempts = 0
        // 列表正在自动加载历史时先等它结束，避免定位与翻页互相抢占。
        var waitTicks = 0
        while isLoadingOlder && waitTicks < 30 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waitTicks += 1
        }
        while attempts < 8 {
            guard hasMore, !isLoadingOlder,
                  let oldest = messages.first(where: { $0.serverId != nil })?.serverId else { break }
            attempts += 1
            isLoadingOlder = true
            do {
                let page: MessagePage = try await APIClient.shared.get(
                    "/conversations/\(conversation.id)/messages",
                    query: ["before": "\(oldest)", "limit": "30"]
                )
                let older = page.messages.reversed().map { ChatMessage.from($0) }
                let existing = Set(messages.compactMap { $0.serverId })
                let unique = older.filter { message in
                    guard let id = message.serverId else { return true }
                    return !existing.contains(id)
                }
                if !unique.isEmpty {
                    messages.insert(contentsOf: unique, at: 0)
                    saveMessages()
                }
                hasMore = page.hasMore ?? false
                isLoadingOlder = false
                if let match = messages.first(where: { $0.serverId == serverId }) {
                    focusMessage(localId: match.localId)
                    return
                }
            } catch {
                isLoadingOlder = false
                break
            }
        }
        isLoadingOlder = false
        app.showToast("原消息不在当前聊天记录中")
    }

    private func loadGroupMembers() async {
        guard isGroup, let groupId = current.groupId else { return }
        do {
            let detail: GroupDetailResponse = try await APIClient.shared.get("/groups/\(groupId)")
            groupMembers = detail.isMembersHidden ? [] : detail.members
            groupInfoFromDetail = detail.group
            activeMeetingFromDetail = detail.activeMeeting
            activeCallFromDetail = detail.activeCall
            membersHiddenFromDetail = detail.isMembersHidden
            groupBannedFromDetail = detail.group.isBanned
            groupBanReasonFromDetail = detail.group.banReasonText.isEmpty ? nil : detail.group.banReasonText
            groupHasPrettyFromDetail = detail.group.hasPrettyId
            groupAllMutedFromDetail = detail.group.isAllMuted
            if let role = detail.myRole, !role.isEmpty {
                myGroupRole = role
            } else if let member = detail.members.first(where: { $0.user.id == myId }) {
                myGroupRole = member.role
            }
            syncGroupStateToConversation(detail.group)
        } catch let error as ApiError {
            // 403 GROUP_MEMBERS_HIDDEN：成员已隐藏，统一提示。
            if error.code == "GROUP_MEMBERS_HIDDEN" {
                membersHiddenFromDetail = true
                app.showToast(error.message)
            }
            // 成员列表拉取失败时，@ 匹配退化为已加载消息的发送者
        } catch {
            // 成员列表拉取失败时，@ 匹配退化为已加载消息的发送者
        }
    }

    /// 把群详情中的成员隐藏/封禁/会员到期状态同步到会话，供列表与其它页面读取。
    private func syncGroupStateToConversation(_ group: Group) {
        guard var conversation = app.conversations.first(where: { $0.id == current.id }) else { return }
        let changed = conversation.membersHidden != group.membersHidden
            || conversation.banned != group.banned
            || conversation.banReason != group.banReason
            || conversation.ownerVipExpired != group.ownerVipExpired
            || conversation.memberLimitExceeded != group.memberLimitExceeded
            || conversation.ownerRenewRequired != group.ownerRenewRequired
            || conversation.effectiveMemberLimit != group.effectiveMemberLimit
        guard changed else { return }
        conversation.membersHidden = group.membersHidden
        conversation.banned = group.banned
        conversation.banReason = group.banReason
        conversation.ownerVipExpired = group.ownerVipExpired
        conversation.ownerVipLevel = group.ownerVipLevel
        conversation.effectiveMemberLimit = group.effectiveMemberLimit
        conversation.memberLimitExceeded = group.memberLimitExceeded
        conversation.ownerRenewRequired = group.ownerRenewRequired
        app.upsertConversation(conversation)
    }

    /// 群昵称变更后同步已加载消息的发送者展示名，避免旧名字残留到下次进入聊天。
    private func applyGroupNickname(_ member: GroupMember) {
        let displayName = member.displayName
        let nickname = (member.groupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let groupNickname: String? = nickname.isEmpty ? nil : nickname
        var changed = false
        for index in messages.indices where messages[index].senderId == member.user.id {
            if messages[index].senderName != displayName {
                messages[index].senderName = displayName
                changed = true
            }
            if messages[index].senderGroupNickname != groupNickname {
                messages[index].senderGroupNickname = groupNickname
                changed = true
            }
        }
        if changed {
            saveMessages()
        }
    }

    private func openProfile(userId: Int) {
        guard userId > 0, userId != myId else { return }
        guard !memberProfilesBlocked else {
            app.showToast("群成员信息已隐藏")
            return
        }
        profileGroupId = isGroup ? current.groupId : nil
        lookupUserId = userId
        showLookupUser = true
    }

    /// 好友名片点击：好友名片不属于群成员，不受成员隐藏限制。
    private func openGroupCard(_ card: ChatCard) {
        guard let groupId = card.groupId, groupId > 0 else {
            app.showToast("群名片信息已失效")
            return
        }
        let isMember = app.conversations.contains { $0.isGroup && $0.groupId == groupId }
        groupCardPreview = nil
        groupCardId = nil
        if isMember {
            groupCardId = groupId
            return
        }
        let pretty = (card.prettyId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        groupCardPreview = GroupSummary(
            id: groupId,
            name: ChatCardStyle.groupName(card),
            prettyId: pretty.isEmpty ? nil : pretty,
            memberCount: card.memberCount,
            isMember: false,
            requestPending: nil,
            avatar: card.groupAvatarURL,
            groupType: nil,
            memberLimit: nil,
            groupNo: card.groupNo
        )
    }

    private func openUserCard(_ card: ChatCard) {
        guard let userId = card.userId, userId > 0 else {
            app.showToast("名片信息已失效")
            return
        }
        guard userId != myId else {
            app.showToast("这是你自己的名片")
            return
        }
        profileGroupId = nil
        lookupUserId = userId
        showLookupUser = true
    }

    @ViewBuilder
    private var groupStatusBanner: some View {
        if groupBannedNow {
            HStack(spacing: 7) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text("群聊已被封禁：\(groupBanText)")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .foregroundColor(OCTheme.danger)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(OCTheme.dangerSoftFill)
        } else if showsGroupLimitBanner {
            HStack(spacing: 7) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(hex: 0xB7791F))
                Text(groupLimitBannerText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color(hex: 0x8A5A12))
                    .lineLimit(2)
                Spacer(minLength: 4)
                if isGroupManager {
                    Button {
                        showVipShop = true
                    } label: {
                        Text("去续费")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(OCTheme.primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(OCTheme.dynamic(light: 0xFFF6E6, dark: 0x3A2D18))
        }
    }

    @ViewBuilder
    private var pinBanner: some View {
        if let pinned = pinnedMessages.first {
            HStack(spacing: 0) {
                Button {
                    activeSheet = .pinnedList
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(OCTheme.primary)
                        Text(pinnedMessages.count > 1 ? "置顶消息 \(pinnedMessages.count)" : "置顶消息")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(OCTheme.primary)
                        Text(ChatPreview.preview(ChatMessage.from(pinned)))
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.6))
                    }
                    .padding(.leading, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 38)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    unpinAllPinned()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 40, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("取消全部置顶")
            }
            .frame(maxWidth: .infinity)
            .background(OCTheme.pinnedBarFill)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(OCTheme.separator)
                    .frame(height: 0.5)
            }
        }
    }

    @ViewBuilder
    private var meetingLiveBar: some View {
        if let call = activeCallNow {
            liveSessionBar(meeting: call, isCall: true)
        } else if let meeting = activeMeetingNow {
            liveSessionBar(meeting: meeting, isCall: false)
        }
    }

    private func liveSessionBar(meeting: ActiveMeeting, isCall: Bool) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(OCTheme.primary.opacity(0.18))
                    .frame(width: 34, height: 34)
                Image(systemName: isCall ? "phone.fill" : "video.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(isCall ? "群通话中 · 加入" : "会议直播中 · \(meeting.displayTitle)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(meetingStatusText(meeting, isCall: isCall))
                    .font(.system(size: 10.5))
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button {
                joinLiveSession(isCall: isCall)
            } label: {
                Text("加入")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .background(OCTheme.primary)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [Color(hex: 0x2B1B0E), Color(hex: 0x1A120B)],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OCTheme.primary.opacity(0.35))
                .frame(height: 0.5)
        }
    }

    private func meetingStatusText(_ meeting: ActiveMeeting, isCall: Bool) -> String {
        let starter = (meeting.starterName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if starter.isEmpty {
            return isCall ? "点击加入群通话" : "点击加入会议"
        }
        return isCall ? "\(starter) 正在通话" : "\(starter) 正在直播"
    }

    private func joinLiveSession(isCall: Bool) {
        guard let groupId = current.groupId else { return }
        OCHaptics.selection()
        let meeting = isCall ? activeCallNow : activeMeetingNow
        Task { @MainActor in
            await MeetingSession.shared.begin(
                groupId: groupId,
                groupName: current.title,
                groupAvatar: current.avatar,
                kind: isCall ? "call" : "meeting",
                isHost: meeting?.isHost(userId: myId) ?? false,
                meeting: meeting,
                conversationId: conversation.id
            )
        }
    }

    private func unpinAllPinned() {
        guard !pinnedMessages.isEmpty else { return }
        let ids = pinnedMessages.map { $0.id }
        Task {
            var failed = false
            for id in ids {
                do {
                    try await app.unpinMessage(id: id)
                } catch {
                    failed = true
                }
            }
            await loadPins()
            app.showToast(failed ? "部分置顶取消失败" : "已取消全部置顶")
        }
    }

    private var pinnedListSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if pinnedMessages.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "pin.slash")
                            .font(.system(size: 28))
                            .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                        Text("暂无置顶消息")
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(pinnedMessages) { message in
                                HStack(spacing: 10) {
                                    Button {
                                        activeSheet = nil
                                        scrollToPinned(message)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(message.sender?.nickname ?? "置顶消息")
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundColor(OCTheme.secondaryText)
                                                .lineLimit(1)
                                            Text(ChatPreview.preview(ChatMessage.from(message)))
                                                .font(.system(size: 14))
                                                .foregroundColor(OCTheme.text)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        unpinPinned(message)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 20))
                                            .foregroundColor(OCTheme.secondaryText.opacity(0.55))
                                            .frame(width: 36, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("取消置顶")
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)

                                Rectangle()
                                    .fill(OCTheme.separator)
                                    .frame(height: 0.5)
                                    .padding(.leading, 16)
                            }
                        }
                    }
                }
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("置顶消息")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        activeSheet = nil
                    }
                    .foregroundColor(OCTheme.primary)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var reportSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                if let reportTarget {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("举报消息")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        Text(ChatPreview.preview(reportTarget))
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Text("举报原因")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.text)

                TextField("请填写举报原因（1-200 字）", text: $reportReason, axis: .vertical)
                    .font(.system(size: 15))
                    .lineLimit(3...6)
                    .padding(12)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["骚扰", "广告", "色情", "诈骗", "其他"], id: \.self) { reason in
                            Button {
                                reportReason = reason
                            } label: {
                                Text(reason)
                                    .font(.system(size: 13))
                                    .foregroundColor(reportReason == reason ? .white : OCTheme.text)
                                    .padding(.horizontal, 12)
                                    .frame(height: 30)
                                    .background(reportReason == reason ? OCTheme.primary : OCTheme.fieldBackground)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                OCPrimaryButton(
                    title: submittingReport ? "提交中…" : "提交举报",
                    loading: submittingReport,
                    enabled: !reportReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !submittingReport
                ) {
                    submitReport()
                }
                .padding(.top, 4)

                Spacer(minLength: 0)
            }
            .padding(16)
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("举报")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        activeSheet = nil
                    }
                }
            }
            .onChange(of: reportReason) { value in
                if value.count > 200 {
                    reportReason = String(value.prefix(200))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submitReport() {
        guard let reportTarget, let id = reportTarget.serverId else {
            app.showToast("消息发送中，请稍后")
            return
        }
        let reason = reportReason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else {
            app.showToast("请填写举报原因")
            return
        }
        submittingReport = true
        Task {
            do {
                try await app.reportMessage(id: id, reason: reason)
                activeSheet = nil
                reportReason = ""
                app.showToast("举报成功")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "举报失败")
            }
            submittingReport = false
        }
    }

    // MARK: - 卡片详情

    private func cardDetailSheet(_ card: ChatCard) -> some View {
        ChatCardDetailSheet(
            card: card,
            isGroup: isGroup,
            peerId: current.peerId,
            peerVipLevel: current.effectivePeerVipLevel,
            peerPretty: current.peerIsPretty,
            peerOrangeId: current.peerOrangeId ?? ""
        ) {
            activeSheet = nil
        }
    }

    // MARK: - 多选

    private var selectionActionBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
            HStack(spacing: 0) {
                selectionActionButton(title: "转发", icon: "arrowshape.turn.up.right", destructive: false) {
                    beginBatchForward()
                }
                selectionActionButton(title: "收藏", icon: "star", destructive: false) {
                    performBatchFavorite()
                }
                selectionActionButton(title: "删除", icon: "trash", destructive: true) {
                    showBatchDeleteConfirm = true
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 4)
        }
        .background(OCTheme.inputBarFill)
        .confirmationDialog(
            "删除 \(selectedCount) 条消息？",
            isPresented: $showBatchDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                performBatchDelete()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后仅对自己隐藏")
        }
    }

    private func selectionActionButton(
        title: String,
        icon: String,
        destructive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let disabled = selectedCount == 0 || batchBusy
        return Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                Text(title)
                    .font(.system(size: 11))
            }
            .foregroundColor(
                disabled
                    ? OCTheme.secondaryText.opacity(0.45)
                    : (destructive ? OCTheme.danger : OCTheme.text)
            )
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    /// 进入多选：关闭输入栏与面板，默认选中当前长按的消息。
    private func enterSelection(with message: ChatMessage) {
        guard !batchBusy, !isSelecting else { return }
        inputFocused = false
        showEmoji = false
        showPlus = false
        if recorder.isRecording {
            recorder.cancel()
        }
        isSelecting = true
        selectedMessageIds = isSelectable(message) ? [message.localId] : []
    }

    private func exitSelection() {
        isSelecting = false
        selectedMessageIds.removeAll()
        showBatchDeleteConfirm = false
    }

    private func toggleSelection(_ message: ChatMessage) {
        guard isSelecting, !batchBusy, isSelectable(message) else { return }
        OCHaptics.selection()
        if selectedMessageIds.contains(message.localId) {
            selectedMessageIds.remove(message.localId)
        } else {
            selectedMessageIds.insert(message.localId)
        }
    }

    private func toggleSelectAll() {
        guard !batchBusy else { return }
        OCHaptics.selection()
        if allSelected {
            selectedMessageIds.removeAll()
        } else {
            selectedMessageIds = Set(selectableMessages.map { $0.localId })
        }
    }

    private func beginBatchForward() {
        guard !batchBusy else { return }
        let targets = selectedMessages.filter { !$0.isSystem && !$0.isRecalled }
        guard !targets.isEmpty else {
            app.showToast("所选消息不支持转发")
            return
        }
        batchBusy = true
        activeSheet = .forwardBatch(targets)
    }

    /// 多选删除：逐条隐藏，失败汇总。
    private func performBatchDelete() {
        guard !batchBusy else { return }
        showBatchDeleteConfirm = false
        let targets = selectedMessages
        guard !targets.isEmpty else { return }
        batchBusy = true
        Task {
            var failed = 0
            var firstError: String?
            for message in targets {
                guard let id = message.serverId else {
                    messages.removeAll { $0.localId == message.localId }
                    continue
                }
                do {
                    try await app.deleteMessage(id: id)
                    messages.removeAll { $0.serverId == id }
                    pinnedMessages.removeAll { $0.id == id }
                } catch {
                    failed += 1
                    if firstError == nil {
                        firstError = (error as? ApiError)?.message
                    }
                }
            }
            if let target = replyTarget,
               targets.contains(where: { $0.serverId == target.serverId }) {
                replyTarget = nil
            }
            saveMessages()
            batchBusy = false
            exitSelection()
            let succeeded = targets.count - failed
            if failed == 0 {
                app.showToast("已删除 \(succeeded) 条")
            } else if succeeded == 0 {
                app.showToast(firstError ?? "删除失败")
            } else {
                app.showToast("已删除 \(succeeded) 条，\(failed) 条失败")
            }
            await refreshLatest()
            await app.refreshConversations()
        }
    }

    /// 多选收藏：逐条调用收藏接口。
    private func performBatchFavorite() {
        guard !batchBusy else { return }
        let targets = selectedMessages.filter { ($0.serverId ?? 0) > 0 }
        guard !targets.isEmpty else {
            app.showToast("消息发送中，请稍后")
            return
        }
        batchBusy = true
        Task {
            var failed = 0
            var firstError: String?
            for message in targets {
                guard let id = message.serverId else { continue }
                do {
                    try await app.favoriteMessage(id: id)
                } catch {
                    failed += 1
                    if firstError == nil {
                        firstError = (error as? ApiError)?.message
                    }
                }
            }
            batchBusy = false
            exitSelection()
            let succeeded = targets.count - failed
            if failed == 0 {
                app.showToast("已收藏 \(succeeded) 条")
            } else if succeeded == 0 {
                app.showToast(firstError ?? "收藏失败")
            } else {
                app.showToast("已收藏 \(succeeded) 条，\(failed) 条失败")
            }
        }
    }

    // MARK: - 输入栏

    private var inputArea: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)

            if mentionPanelVisible {
                mentionPanel
            }

            replyBar

            if composerBlocked {
                HStack(spacing: 6) {
                    Image(systemName: groupBannedNow ? "hand.raised.fill" : "mic.slash.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text(composerBlockedHint)
                        .font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                }
                .foregroundColor(groupBannedNow ? OCTheme.danger : OCTheme.secondaryText)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 34)
                .background(groupBannedNow ? OCTheme.dangerSoftFill : OCTheme.fieldBackground)
            }

            HStack(alignment: .bottom, spacing: 8) {
                Button {
                    toggleVoiceMode()
                } label: {
                    Image(systemName: isVoiceMode ? "keyboard" : "mic")
                        .font(.system(size: 19))
                        .foregroundColor(composerBlocked ? OCTheme.secondaryText.opacity(0.5) : OCTheme.text)
                        .frame(width: 32, height: 36)
                }
                .buttonStyle(.plain)
                .disabled(composerBlocked)

                if isVoiceMode {
                    VoiceRecordButton(
                        onStart: startRecording,
                        onEnd: endRecording,
                        onCancelChanged: { voiceCancel = $0 }
                    )
                    .disabled(composerBlocked)
                } else {
                    TextField(composerPlaceholder, text: $inputText, axis: .vertical)
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1...4)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(OCTheme.fieldBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .focused($inputFocused)
                        .submitLabel(.send)
                        .onSubmit { sendText() }
                        .disabled(composerBlocked)
                }

                Button {
                    toggleEmoji()
                } label: {
                    Image(systemName: showEmoji ? "keyboard" : "face.smiling")
                        .font(.system(size: 20))
                        .foregroundColor(OCTheme.text)
                        .frame(width: 30, height: 36)
                }
                .buttonStyle(.plain)

                if inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        togglePlus()
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 21))
                            .foregroundColor(OCTheme.text)
                            .frame(width: 30, height: 36)
                    }
                    .buttonStyle(.plain)
                } else {
                    // 保留加号入口：输入文字后仍可添加图片并把文字作为图片说明。
                    Button {
                        togglePlus()
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 21))
                            .foregroundColor(OCTheme.text)
                            .frame(width: 30, height: 36)
                    }
                    .buttonStyle(.plain)

                    Button {
                        sendText()
                    } label: {
                        Text("发送")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(OCTheme.gradient)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            if showEmoji {
                emojiPanel
            }
            if showPlus {
                plusPanel
            }
        }
        .background(OCTheme.inputBarFill)
    }

    @ViewBuilder
    private var mentionPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                TextField("搜索成员", text: $mentionFilter)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                if mentionLoading {
                    ProgressView()
                        .scaleEffect(0.65)
                }
                Button("取消") {
                    cancelMention()
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.primary)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(OCTheme.fieldBackground.opacity(0.6))

            if mentionRestricted {
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text("已开启群成员信息保护，仅显示群主和管理员")
                        .font(.system(size: 11))
                    Spacer(minLength: 0)
                }
                .foregroundColor(OCTheme.secondaryText)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(OCTheme.pinnedBarFill)
            }

            ScrollView {
                LazyVStack(spacing: 0) {
                    if showsMentionAll {
                        Button {
                            insertMention("全体成员")
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill(OCTheme.primary.opacity(0.14))
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "megaphone.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(OCTheme.primary)
                                }
                                Text("@全体成员")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                                Spacer(minLength: 0)
                                Text("全部成员")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(OCTheme.primary)
                                    .padding(.horizontal, 8)
                                    .frame(height: 20)
                                    .background(OCTheme.primary.opacity(0.12))
                                    .clipShape(Capsule())
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Rectangle()
                            .fill(OCTheme.separator)
                            .frame(height: 0.5)
                            .padding(.leading, 56)
                    }

                    ForEach(filteredMentionCandidates) { candidate in
                        Button {
                            insertMention(candidate.displayName)
                        } label: {
                            HStack(spacing: 10) {
                                OCAvatar(
                                    url: candidate.avatar,
                                    size: 32,
                                    corner: 10,
                                    name: candidate.displayName,
                                    vipLevel: candidate.effectiveVipLevel,
                                    pretty: candidate.isPrettyCandidate
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.displayName)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(OCTheme.text)
                                        .lineLimit(1)
                                    if let nickname = candidate.nickname,
                                       !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                       nickname != candidate.displayName {
                                        Text(nickname)
                                            .font(.system(size: 11))
                                            .foregroundColor(OCTheme.secondaryText)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                Text(candidate.roleLabel)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(mentionRoleColor(candidate))
                                    .padding(.horizontal, 8)
                                    .frame(height: 20)
                                    .background(mentionRoleColor(candidate).opacity(0.12))
                                    .clipShape(Capsule())
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if filteredMentionCandidates.isEmpty && !mentionLoading {
                        Text("没有匹配的成员")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    }
                }
            }
            .frame(maxHeight: 220)
        }
        .background(OCTheme.inputBarFill)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private func mentionRoleColor(_ candidate: GroupMentionCandidate) -> Color {
        if candidate.isOwnerCandidate { return Color(hex: 0xB7791F) }
        if candidate.isAdminCandidate { return OCTheme.primary }
        return OCTheme.secondaryText
    }

    @ViewBuilder
    private var replyBar: some View {
        if let target = replyTarget {
            HStack(spacing: 10) {
                Capsule()
                    .fill(OCTheme.primary)
                    .frame(width: 3, height: 32)
                Text("回复 \(replySenderName(target))：\(ChatPreview.preview(target))")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    replyTarget = nil
                } label: {
                    Text("取消")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(height: 32)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(OCTheme.pinnedBarFill)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(OCTheme.separator)
                    .frame(height: 0.5)
            }
        }
    }

    private var emojiPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ForEach(ChatEmojiTab.allCases) { tab in
                    Button {
                        emojiTab = tab
                        if tab == .sticker {
                            Task { await loadStickers() }
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: emojiTab == tab ? .semibold : .regular))
                                .foregroundColor(emojiTab == tab ? OCTheme.text : OCTheme.secondaryText)
                            Capsule()
                                .fill(emojiTab == tab ? OCTheme.primary : Color.clear)
                                .frame(width: 18, height: 2.5)
                        }
                        .frame(height: 34)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if emojiTab == .sticker {
                    Button {
                        guard ensureCanSend() else { return }
                        showStickerPicker = true
                    } label: {
                        ZStack {
                            if stickerUploading {
                                ProgressView()
                                    .scaleEffect(0.65)
                            } else {
                                Image(systemName: "plus")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(OCTheme.primary)
                            }
                        }
                        .frame(width: 26, height: 26)
                        .background(OCTheme.card)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(OCTheme.primary.opacity(0.35), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(stickerUploading)
                    .accessibilityLabel("添加表情")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 40)

            if emojiTab == .emoji {
                emojiGrid
            } else {
                stickerPanel
            }
        }
        .frame(height: 190)
        .background(OCTheme.fieldBackground.opacity(0.55))
        .photosPicker(
            isPresented: $showStickerPicker,
            selection: $stickerPickerItem,
            matching: .images
        )
        .onChange(of: stickerPickerItem) { item in
            guard let item else { return }
            Task { @MainActor in
                defer { stickerPickerItem = nil }
                await uploadSticker(item)
            }
        }
        .confirmationDialog(
            "删除该表情？",
            isPresented: Binding(
                get: { pendingDeleteSticker != nil },
                set: { if !$0 { pendingDeleteSticker = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let sticker = pendingDeleteSticker {
                Button("删除", role: .destructive) {
                    deleteSticker(sticker)
                    pendingDeleteSticker = nil
                }
            }
            Button("取消", role: .cancel) {
                pendingDeleteSticker = nil
            }
        }
    }

    private var emojiGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8),
                spacing: 10
            ) {
                ForEach(emojis, id: \.self) { emoji in
                    Button {
                        inputText += emoji
                    } label: {
                        Text(emoji)
                            .font(.system(size: 24))
                            .frame(height: 34)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var stickerPanel: some View {
        if stickersLoading && stickers.isEmpty {
            VStack {
                Spacer()
                ProgressView()
                    .scaleEffect(0.8)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else if stickers.isEmpty {
            VStack(spacing: 6) {
                Spacer()
                Image(systemName: "face.smiling")
                    .font(.system(size: 22, weight: .light))
                    .foregroundColor(OCTheme.secondaryText)
                Text("还没有表情包，点击右上角 + 添加")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                Text("支持 GIF，单个不超过 2MB")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .onAppear {
                Task { await loadStickers() }
            }
        } else {
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5),
                    spacing: 10
                ) {
                    ForEach(stickers) { sticker in
                        StickerThumb(url: Endpoints.mediaURL(sticker.url))
                            .frame(width: 56, height: 56)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                sendSticker(sticker)
                            }
                            .onLongPressGesture(minimumDuration: 0.4) {
                                OCHaptics.impact(.medium)
                                pendingDeleteSticker = sticker
                            }
                            .accessibilityLabel("发送表情")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .onAppear {
                Task { await loadStickers() }
            }
        }
    }

    // MARK: - 表情包数据

    private func loadStickers(force: Bool = false) async {
        guard !stickersLoading else { return }
        if !force && !stickers.isEmpty { return }
        stickersLoading = true
        defer { stickersLoading = false }
        do {
            stickers = try await APIClient.shared.fetchStickers()
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if stickers.isEmpty { app.showToast(error.message) }
        } catch {
            if stickers.isEmpty { app.showToast("表情包加载失败") }
        }
    }

    /// 选图上传：GIF 保留原始字节，其它格式统一压成 JPEG；单张上限 2MB。
    private func uploadSticker(_ item: PhotosPickerItem) async {
        guard !stickerUploading else { return }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self) else {
                app.showToast("图片读取失败")
                return
            }
            guard let image = UIImage(data: raw) else {
                app.showToast("图片读取失败")
                return
            }
            let pixelWidth = max(1, Int((image.size.width * image.scale).rounded()))
            let pixelHeight = max(1, Int((image.size.height * image.scale).rounded()))
            let rawExtension = stickerExtension(from: raw)
            let keepsRaw = rawExtension == "gif" || rawExtension == "png" || rawExtension == "webp"
            let data: Data
            let fileExtension: String
            if keepsRaw {
                data = raw
                fileExtension = rawExtension
            } else if let jpeg = ImageUtil.jpegData(image, maxDimension: 1024) {
                data = jpeg
                fileExtension = "jpg"
            } else {
                app.showToast("图片处理失败")
                return
            }
            guard data.count <= 2 * 1024 * 1024 else {
                app.showToast("表情图片不能超过 2MB")
                return
            }

            stickerUploading = true
            defer { stickerUploading = false }
            let url = try await APIClient.shared.uploadSticker(data: data, fileExtension: fileExtension)
            if let created = try await APIClient.shared.addSticker(
                url: url,
                width: pixelWidth,
                height: pixelHeight
            ) {
                stickers.removeAll { $0.id == created.id || $0.url == created.url }
                stickers.insert(created, at: 0)
            } else {
                await loadStickers(force: true)
            }
            app.showToast("已添加表情")
        } catch let error as ApiError {
            app.showToast(error.message)
        } catch {
            app.showToast("表情上传失败，请重试")
        }
    }

    private func stickerExtension(from data: Data) -> String {
        let bytes = [UInt8](data.prefix(12))
        if bytes.count >= 6,
           String(bytes: bytes[0..<6], encoding: .ascii)?.hasPrefix("GIF8") == true {
            return "gif"
        }
        if bytes.count >= 12,
           String(bytes: bytes[0..<4], encoding: .ascii) == "RIFF",
           String(bytes: bytes[8..<12], encoding: .ascii) == "WEBP" {
            return "webp"
        }
        if bytes.count >= 8,
           bytes[0] == 0x89,
           String(bytes: bytes[1..<4], encoding: .ascii) == "PNG" {
            return "png"
        }
        return "jpg"
    }

    private func deleteSticker(_ sticker: Sticker) {
        Task {
            do {
                _ = try await APIClient.shared.deleteSticker(id: sticker.id)
                stickers.removeAll { $0.id == sticker.id }
                app.showToast("已删除表情")
            } catch let error as ApiError {
                app.showToast(error.message)
            } catch {
                app.showToast("删除失败，请重试")
            }
        }
    }

    /// 点击表情直接以 image 消息发送，content 带 sticker:true。
    private func sendSticker(_ sticker: Sticker) {
        guard ensureCanSend() else { return }
        let url = sticker.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        let width = max(0, sticker.width)
        let height = max(0, sticker.height)
        let reply = replyTarget.flatMap { replyContext(for: $0) }
        replyTarget = nil
        ChatDrafts.clear(conversationId: conversation.id)
        let local = ChatMessage(
            localId: UUID().uuidString,
            serverId: nil,
            conversationId: conversation.id,
            senderId: myId,
            senderName: app.me?.nickname ?? "",
            senderAvatar: app.me?.avatar ?? "",
            type: "image",
            content: mediaContentJSON(url: url, width: width, height: height, sticker: true),
            mediaUrl: url,
            duration: 0,
            createdAt: currentMillis(),
            status: .sending,
            localMediaPath: nil,
            recalled: false,
            senderVipLevel: app.me?.effectiveVipLevel,
            senderPretty: app.me?.isPretty,
            replyTo: reply,
            mediaWidth: width > 0 ? width : nil,
            mediaHeight: height > 0 ? height : nil
        )
        appendLocal(local)
        dispatch(local)
    }

    private var plusItems: [ChatPlusItem] {
        var items: [ChatPlusItem] = [
            ChatPlusItem(id: "album", title: "相册", icon: "photo.on.rectangle", tint: OCTheme.primaryDark) {
                guard ensureCanSend() else { return }
                showPlus = false
                showPhotoPicker = true
            },
            ChatPlusItem(id: "camera", title: "拍摄", icon: "camera.fill", tint: Color(hex: 0x4C8DFF)) {
                guard ensureCanSend() else { return }
                showPlus = false
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    activeSheet = .camera
                } else {
                    app.showToast("当前设备不支持拍照")
                }
            }
        ]

        if isGroup {
            items.append(ChatPlusItem(id: "group-call", title: "群通话", icon: "phone.fill", tint: Color(hex: 0x34C759)) {
                startGroupCall()
            })
            items.append(ChatPlusItem(id: "group-meeting", title: "群会议", icon: "person.3.fill", tint: Color(hex: 0x6E5BFF)) {
                startGroupMeeting()
            })
        } else {
            items.append(ChatPlusItem(id: "voice-call", title: "语音通话", icon: "phone.fill", tint: Color(hex: 0x34C759)) {
                startPersonalCall(kind: "voice")
            })
            items.append(ChatPlusItem(id: "video-call", title: "视频通话", icon: "video.fill", tint: Color(hex: 0x4C8DFF)) {
                startPersonalCall(kind: "video")
            })
        }

        items.append(ChatPlusItem(id: "red-packet", title: "红包", icon: "yensign.circle.fill", tint: Color(hex: 0xE5484D)) {
            presentCardComposer(.redPacket)
        })
        if !isGroup {
            items.append(ChatPlusItem(id: "transfer", title: "转账", icon: "arrow.left.arrow.right", tint: Color(hex: 0xFF8A1E)) {
                presentCardComposer(.transfer)
            })
        }
        items.append(ChatPlusItem(id: "gift", title: "礼物", icon: "gift.fill", tint: Color(hex: 0xE86AA6)) {
            presentCardComposer(.gift)
        })
        return items
    }

    private var plusPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Text(isGroup ? "群聊工具" : "聊天工具")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
                Text(isGroup ? "群通话 · 群会议" : "通话 · 卡片")
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.7))
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4),
                spacing: 16
            ) {
                ForEach(plusItems) { item in
                    plusButton(item)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 18)
        .background(OCTheme.inputBarFill)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func plusButton(_ item: ChatPlusItem) -> some View {
        Button(action: item.action) {
            VStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(item.tint.opacity(0.12))
                    Image(systemName: item.icon)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundColor(item.tint)
                }
                .frame(width: 54, height: 54)
                Text(item.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var recordingOverlay: some View {
        VStack(spacing: 10) {
            Image(systemName: voiceCancel ? "xmark.circle.fill" : "waveform")
                .font(.system(size: 30))
                .foregroundColor(voiceCancel ? OCTheme.danger : .white)
            Text("\(recorder.elapsed)\"")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.white)
            Text(voiceCancel ? "松开取消" : "松开发送 / 上滑取消")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.85))
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .background(Color.black.opacity(0.78))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .allowsHitTesting(false)
    }

    // MARK: - 加载

    private func initialLoad(proxy: ScrollViewProxy) async {
        CrashReporter.mark("initialLoad start")
        app.currentChatId = conversation.id
        loadCache()
        // 冷启动先按本地缓存补一次已读，避免刷新失败时已读回执丢失。
        markReadIfNeeded()
        await refreshLatest()
        await loadPins()
        Task { await loadGroupMembers() }
        markReadIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            if !messages.isEmpty {
                proxy.scrollTo(bottomID, anchor: .bottom)
            }
            didInitialScroll = true
            isNearBottom = true
            newMessageCount = 0
            lastSeenMessageId = messages.last?.localId
        }
    }

    private func loadCache() {
        guard let cached = CacheStore.shared.load(MessagesCache.self, key: cacheKey) else { return }
        messages = cached.messages.map { cachedMessage in
            var message = cachedMessage
            if message.status == .sending {
                message.status = .failed
            }
            return message
        }
        hasMore = cached.hasMore
    }

    private func refreshLatest() async {
        CrashReporter.mark("refreshLatest begin")
        defer { CrashReporter.mark("refreshLatest done") }
        if messages.isEmpty {
            isLoadingLatest = true
        }
        defer { isLoadingLatest = false }
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversation.id)/messages",
                query: ["limit": "30"]
            )
            let incoming = page.messages.reversed().map { ChatMessage.from($0) }
            if didInitialScroll && isNearBottom && !reduceMotion {
                withAnimation(.easeOut(duration: 0.2)) {
                    merge(incoming)
                }
            } else {
                merge(incoming)
            }
            hasMore = page.hasMore ?? hasMore
            errorText = nil
            saveMessages()
            markReadIfNeeded()
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if messages.isEmpty {
                errorText = error.message
            }
        } catch {
            if messages.isEmpty {
                errorText = "网络异常，请稍后重试"
            }
        }
    }

    private func loadOlder(proxy: ScrollViewProxy) async {
        guard hasMore, !isLoadingOlder else { return }
        guard let oldest = messages.first(where: { $0.serverId != nil })?.serverId else {
            hasMore = false
            return
        }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        let anchor = messages.first?.localId
        do {
            let page: MessagePage = try await APIClient.shared.get(
                "/conversations/\(conversation.id)/messages",
                query: ["before": "\(oldest)", "limit": "30"]
            )
            let older = page.messages.reversed().map { ChatMessage.from($0) }
            let existing = Set(messages.compactMap { $0.serverId })
            let unique = older.filter { message in
                guard let id = message.serverId else { return true }
                return !existing.contains(id)
            }
            if !unique.isEmpty {
                messages.insert(contentsOf: unique, at: 0)
                saveMessages()
            }
            hasMore = page.hasMore ?? false
            if let anchor {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                    proxy.scrollTo(anchor, anchor: .top)
                }
            }
        } catch let error as ApiError {
            app.showToast(error.message)
        } catch {
            app.showToast("网络异常，请稍后重试")
        }
    }

    private func merge(_ incoming: [ChatMessage]) {
        var serverMessages = messages.filter { $0.serverId != nil }
        let localNotices = messages.filter {
            $0.serverId == nil && FriendNotice.code(from: $0.content) != nil
        }
        var pending = messages.filter {
            $0.serverId == nil && FriendNotice.code(from: $0.content) == nil
        }

        for item in incoming {
            if let index = serverMessages.firstIndex(where: { $0.serverId == item.serverId }) {
                var updated = item
                if updated.canRecall == nil {
                    updated.canRecall = serverMessages[index].canRecall
                }
                updated.localMediaPath = nil
                serverMessages[index] = updated
            } else if let index = pending.firstIndex(where: { $0.localId == item.localId }) {
                var updated = item
                updated.status = .sent
                updated.localMediaPath = nil
                ImageUtil.removeTemp(path: pending[index].localMediaPath)
                pending.remove(at: index)
                serverMessages.append(updated)
            } else {
                serverMessages.append(item)
            }
        }

        serverMessages.append(contentsOf: localNotices)
        serverMessages.sort { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return (lhs.serverId ?? 0) < (rhs.serverId ?? 0)
            }
            return lhs.createdAt < rhs.createdAt
        }
        pending.sort { $0.createdAt < $1.createdAt }
        messages = serverMessages + pending
        if isSelecting {
            let validIds = Set(messages.map { $0.localId })
            selectedMessageIds.formIntersection(validIds)
        }
    }

    private func saveMessages() {
        let cache = MessagesCache(
            messages: messages.filter { $0.status != .sending },
            hasMore: hasMore
        )
        CacheStore.shared.save(cache, key: cacheKey)
    }

    private func markReadIfNeeded() {
        let maxId = messages.compactMap { $0.serverId }.max() ?? 0
        guard maxId > 0 else { return }
        if maxId > lastReadSent {
            lastReadSent = maxId
            ChatReadReceiptStore.record(maxId, for: conversation.id)
        }
        // AppState 内部按 readSent 去重网络请求（失败会重置以便重试），并负责清角标；
        // 这里不因页面重建后的 lastReadSent 已是最新而跳过，避免漏发已读。
        app.markConversationRead(conversation.id, lastMessageId: maxId)
    }

    // MARK: - 发送

    private func sendText() {
        guard ensureCanSend() else { return }
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let reply = replyTarget.flatMap { replyContext(for: $0) }
        inputText = ""
        replyTarget = nil
        ChatDrafts.clear(conversationId: conversation.id)
        let local = ChatMessage(
            localId: UUID().uuidString,
            serverId: nil,
            conversationId: conversation.id,
            senderId: myId,
            senderName: app.me?.nickname ?? "",
            senderAvatar: app.me?.avatar ?? "",
            type: "text",
            content: text,
            mediaUrl: "",
            duration: 0,
            createdAt: currentMillis(),
            status: .sending,
            localMediaPath: nil,
            recalled: false,
            senderVipLevel: app.me?.effectiveVipLevel,
            senderPretty: app.me?.isPretty,
            replyTo: reply
        )
        appendLocal(local)
        dispatch(local)
    }

    /// 相册多选（最多 9 项）：逐条读取，复用现有图片 / 视频发送通道。
    private func sendPickedMedia(_ items: [PhotosPickerItem]) async {
        for item in items {
            guard ensureCanSend() else { return }
            let isVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    app.showToast(isVideo ? "视频读取失败" : "图片读取失败")
                    continue
                }
                if isVideo {
                    guard data.count <= 50 * 1024 * 1024 else {
                        app.showToast("视频不能超过 50MB")
                        continue
                    }
                    let videoType = item.supportedContentTypes.first { $0.conforms(to: .movie) }
                    await sendVideo(data: data, fileExtension: videoType?.preferredFilenameExtension ?? "mp4")
                } else if let image = UIImage(data: data) {
                    sendImage(image)
                } else {
                    app.showToast("图片读取失败")
                }
            } catch {
                app.showToast(isVideo ? "视频读取失败" : "图片读取失败")
            }
        }
    }

    private func sendImage(_ image: UIImage) {
        guard ensureCanSend() else { return }
        guard let data = ImageUtil.jpegData(image, maxDimension: 1600) else {
            app.showToast("图片处理失败")
            return
        }
        guard let fileURL = ImageUtil.saveTemp(data: data, ext: "jpg") else {
            app.showToast("图片处理失败")
            return
        }
        let pixelWidth = max(1, Int((image.size.width * image.scale).rounded()))
        let pixelHeight = max(1, Int((image.size.height * image.scale).rounded()))
        let caption = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let reply = replyTarget.flatMap { replyContext(for: $0) }
        inputText = ""
        replyTarget = nil
        ChatDrafts.clear(conversationId: conversation.id)
        let local = ChatMessage(
            localId: UUID().uuidString,
            serverId: nil,
            conversationId: conversation.id,
            senderId: myId,
            senderName: app.me?.nickname ?? "",
            senderAvatar: app.me?.avatar ?? "",
            type: "image",
            content: mediaContentJSON(url: "", width: pixelWidth, height: pixelHeight, text: caption),
            mediaUrl: "",
            duration: 0,
            createdAt: currentMillis(),
            status: .sending,
            localMediaPath: fileURL.path,
            recalled: false,
            senderVipLevel: app.me?.effectiveVipLevel,
            senderPretty: app.me?.isPretty,
            replyTo: reply,
            mediaWidth: pixelWidth,
            mediaHeight: pixelHeight
        )
        appendLocal(local)
        dispatch(local)
    }

    private func sendVideo(data: Data, fileExtension: String) async {
        guard ensureCanSend() else { return }
        guard let fileURL = ImageUtil.saveTemp(data: data, ext: fileExtension) else {
            app.showToast("视频处理失败")
            return
        }
        let size = await videoPixelSize(url: fileURL)
        let duration = await videoDurationSeconds(url: fileURL)
        let pixelWidth = size.width > 0 ? Int(size.width.rounded()) : nil
        let pixelHeight = size.height > 0 ? Int(size.height.rounded()) : nil
        let reply = replyTarget.flatMap { replyContext(for: $0) }
        replyTarget = nil
        ChatDrafts.clear(conversationId: conversation.id)
        let local = ChatMessage(
            localId: UUID().uuidString,
            serverId: nil,
            conversationId: conversation.id,
            senderId: myId,
            senderName: app.me?.nickname ?? "",
            senderAvatar: app.me?.avatar ?? "",
            type: "video",
            content: mediaContentJSON(url: "", width: pixelWidth ?? 0, height: pixelHeight ?? 0),
            mediaUrl: "",
            duration: duration,
            createdAt: currentMillis(),
            status: .sending,
            localMediaPath: fileURL.path,
            recalled: false,
            senderVipLevel: app.me?.effectiveVipLevel,
            senderPretty: app.me?.isPretty,
            replyTo: reply,
            mediaWidth: pixelWidth,
            mediaHeight: pixelHeight
        )
        appendLocal(local)
        dispatch(local)
    }

    /// 用视频轨道尺寸 + 旋转矩阵还原真实显示宽高，供气泡等比缩放。
    private func videoPixelSize(url: URL) async -> CGSize {
        let asset = AVURLAsset(url: url)
        let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        guard let track = tracks.first else {
            return .zero
        }
        let natural = (try? await track.load(.naturalSize)) ?? .zero
        let transform = (try? await track.load(.preferredTransform)) ?? .identity
        let transformed = natural.applying(transform)
        return CGSize(width: abs(transformed.width), height: abs(transformed.height))
    }

    /// 视频时长（秒，向上取整）：读不到时返回 0，不阻塞发送。
    private func videoDurationSeconds(url: URL) async -> Int {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return 0 }
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return min(3600, max(1, Int(seconds.rounded())))
    }

    private func mediaContentJSON(url: String, width: Int, height: Int, text: String? = nil, sticker: Bool = false) -> String {
        var object: [String: Any] = ["url": url]
        if width > 0, height > 0 {
            object["width"] = width
            object["height"] = height
        }
        let caption = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !caption.isEmpty {
            object["text"] = caption
        }
        if sticker {
            object["sticker"] = true
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let output = String(data: data, encoding: .utf8) else {
            return url
        }
        return output
    }

    private func sendVoice(url: URL, duration: Int) {
        guard ensureCanSend() else { return }
        let reply = replyTarget.flatMap { replyContext(for: $0) }
        replyTarget = nil
        ChatDrafts.clear(conversationId: conversation.id)
        let local = ChatMessage(
            localId: UUID().uuidString,
            serverId: nil,
            conversationId: conversation.id,
            senderId: myId,
            senderName: app.me?.nickname ?? "",
            senderAvatar: app.me?.avatar ?? "",
            type: "voice",
            content: "",
            mediaUrl: "",
            duration: max(1, duration),
            createdAt: currentMillis(),
            status: .sending,
            localMediaPath: url.path,
            recalled: false,
            senderVipLevel: app.me?.effectiveVipLevel,
            senderPretty: app.me?.isPretty,
            replyTo: reply
        )
        appendLocal(local)
        dispatch(local)
    }

    private func sendCard(_ card: ChatCard) {
        let content = ChatCard.encode(card)
        guard !content.isEmpty else {
            app.showToast("卡片发送失败")
            return
        }
        let reply = replyTarget.flatMap { replyContext(for: $0) }
        replyTarget = nil
        ChatDrafts.clear(conversationId: conversation.id)
        let local = ChatMessage(
            localId: UUID().uuidString,
            serverId: nil,
            conversationId: conversation.id,
            senderId: myId,
            senderName: app.me?.nickname ?? "",
            senderAvatar: app.me?.avatar ?? "",
            type: "text",
            content: content,
            mediaUrl: "",
            duration: 0,
            createdAt: currentMillis(),
            status: .sending,
            localMediaPath: nil,
            recalled: false,
            senderVipLevel: app.me?.effectiveVipLevel,
            senderPretty: app.me?.isPretty,
            replyTo: reply
        )
        appendLocal(local)
        dispatch(local)
    }

    /// 自己的消息：轻触觉 + 接近底部时的插入动画；历史消息不做动画。
    private func appendLocal(_ message: ChatMessage) {
        if message.senderId == myId {
            OCHaptics.impact(.light)
        }
        let animated = !reduceMotion && (isNearBottom || message.senderId == myId)
        if animated {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                messages.append(message)
            }
        } else {
            messages.append(message)
        }
        saveMessages()
    }

    private func dispatch(_ message: ChatMessage) {
        Task { await performSend(message) }
    }

    private func performSend(_ local: ChatMessage) async {
        do {
            var mediaURL = local.mediaUrl
            if local.type != "text" {
                if let path = local.localMediaPath,
                   let data = FileManager.default.contents(atPath: path) {
                    if local.type == "image" {
                        mediaURL = try await APIClient.shared.upload(
                            data: data,
                            filename: "image-\(local.localId).jpg",
                            mimeType: "image/jpeg"
                        )
                    } else if local.type == "video" {
                        mediaURL = try await APIClient.shared.uploadVideo(
                            data: data,
                            clientId: local.localId
                        )
                    } else {
                        mediaURL = try await APIClient.shared.upload(
                            data: data,
                            filename: "voice-\(local.localId).m4a",
                            mimeType: "audio/mp4"
                        )
                    }
                } else if mediaURL.isEmpty {
                    markFailed(local.localId, message: "文件已失效，请重新发送")
                    return
                }
            }
            let content: String
            if local.type == "text" {
                content = local.content
            } else if local.type == "image" || local.type == "video" {
                content = mediaContentJSON(
                    url: mediaURL,
                    width: local.mediaWidth ?? 0,
                    height: local.mediaHeight ?? 0,
                    text: MediaContent.text(from: local.content),
                    sticker: local.isSticker
                )
            } else {
                content = ""
            }
            let response = try await APIClient.shared.sendMessage(
                conversationId: conversation.id,
                type: local.type,
                content: content,
                mediaUrl: mediaURL,
                duration: (local.type == "voice" || local.type == "video") ? local.duration : 0,
                clientId: local.localId,
                replyToMessageId: local.replyTo?.messageId
            )
            applySent(local.localId, response.message)
        } catch let error as ApiError {
            if error.code == "MUTED" || error.code == "GROUP_ALL_MUTED" {
                messages.removeAll(where: { $0.localId == local.localId })
                saveMessages()
                app.showToast(
                    error.code == "GROUP_ALL_MUTED"
                        ? (error.message.isEmpty ? "全员禁言中，暂时无法发送消息" : error.message)
                        : error.message
                )
                return
            }
            if error.code == "GROUP_MEETING_REQUIRES_PRETTY" || error.code == "GROUP_MEETING_FORBIDDEN" {
                messages.removeAll(where: { $0.localId == local.localId })
                saveMessages()
                app.showToast(
                    error.code == "GROUP_MEETING_REQUIRES_PRETTY"
                        ? "开通群靓号后才能发起群会议"
                        : "仅群主或管理员可发起群会议"
                )
                return
            }
            if let code = error.code, FriendNotice.isNoticeCode(code) {
                insertFriendNotice(code)
            }
            markFailed(local.localId, message: error.message)
        } catch {
            markFailed(local.localId, message: "网络异常，请稍后重试")
        }
    }

    private func insertFriendNotice(_ code: String) {
        guard !isGroup else { return }
        let localId = FriendNotice.localKey(conversationId: conversation.id, code: code)
        guard !messages.contains(where: { $0.localId == localId }) else { return }
        let notice = ChatMessage(
            localId: localId,
            serverId: nil,
            conversationId: conversation.id,
            senderId: 0,
            senderName: "",
            senderAvatar: "",
            type: "system",
            content: FriendNotice.encode(code),
            mediaUrl: "",
            duration: 0,
            createdAt: currentMillis(),
            status: .sent,
            localMediaPath: nil,
            recalled: false
        )
        messages.append(notice)
        saveMessages()
    }

    @ViewBuilder
    private func friendNoticeRow(_ code: String) -> some View {
        VStack(spacing: 8) {
            Text(FriendNotice.text(code))
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
            if code == FriendNotice.notFriends {
                Button {
                    reAddFriend()
                } label: {
                    Text("重新添加")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(OCTheme.dynamic(light: 0x2563EB, dark: 0x6FA8FF))
                        .padding(.horizontal, 14)
                        .frame(height: 28)
                        .background(OCTheme.dynamic(light: 0x2563EB, dark: 0x6FA8FF).opacity(0.10))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            } else if code == FriendNotice.blockedUser {
                Button {
                    unblockPeer()
                } label: {
                    Text("解除拉黑")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(OCTheme.dynamic(light: 0x2563EB, dark: 0x6FA8FF))
                        .padding(.horizontal, 14)
                        .frame(height: 28)
                        .background(OCTheme.dynamic(light: 0x2563EB, dark: 0x6FA8FF).opacity(0.10))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 2)
    }

    private func reAddFriend() {
        guard !isGroup, let peerId = current.peerId, peerId > 0 else {
            app.showToast("对方资料加载中，请稍后重试")
            return
        }
        let name = app.me?.nickname ?? ""
        Task {
            do {
                _ = try await app.sendFriendRequest(to: peerId, message: "我是\(name)")
                app.showToast("好友申请已发送")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "好友申请发送失败")
            }
        }
    }

    private func unblockPeer() {
        guard !isGroup, let peerId = current.peerId, peerId > 0 else {
            app.showToast("对方资料加载中，请稍后重试")
            return
        }
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.unblockUser(userId: peerId)
                let localId = FriendNotice.localKey(
                    conversationId: conversation.id,
                    code: FriendNotice.blockedUser
                )
                messages.removeAll(where: { $0.localId == localId })
                saveMessages()
                app.showToast("已解除拉黑")
                await app.refreshFriends()
                await app.refreshConversations()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "解除拉黑失败")
            }
        }
    }

    private func insertSentMessage(_ serverMessage: Message) {
        let converted = ChatMessage.from(serverMessage)
        if let index = messages.firstIndex(where: {
            $0.localId == converted.localId
                || ($0.serverId != nil && $0.serverId == converted.serverId)
        }) {
            messages[index] = converted
        } else if !messages.contains(where: { $0.serverId == converted.serverId }) {
            appendIncoming(converted)
        }
        sortMessages()
        saveMessages()
        Task { await app.refreshConversations() }
    }

    /// 收到对方消息：在底部时带插入动画，离开底部时保持不动并累计「新消息」。
    private func appendIncoming(_ message: ChatMessage) {
        if !reduceMotion && isNearBottom {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                messages.append(message)
            }
        } else {
            messages.append(message)
        }
    }

    private func applySent(_ localId: String, _ serverMessage: Message) {
        let converted = ChatMessage.from(serverMessage)
        if let index = messages.firstIndex(where: { $0.localId == localId }) {
            let oldPath = messages[index].localMediaPath
            messages[index].serverId = converted.serverId
            messages[index].senderId = converted.senderId
            if !converted.senderName.isEmpty {
                messages[index].senderName = converted.senderName
            }
            messages[index].senderAvatar = converted.senderAvatar
            messages[index].createdAt = converted.createdAt
            messages[index].mediaUrl = converted.mediaUrl
            if !converted.content.isEmpty {
                messages[index].content = converted.content
            }
            messages[index].mediaWidth = converted.mediaWidth ?? messages[index].mediaWidth
            messages[index].mediaHeight = converted.mediaHeight ?? messages[index].mediaHeight
            messages[index].senderVipLevel = converted.senderVipLevel
            messages[index].senderPretty = converted.senderPretty
            messages[index].replyTo = converted.replyTo
            messages[index].status = .sent
            messages[index].localMediaPath = nil
            ImageUtil.removeTemp(path: oldPath)
        } else if !messages.contains(where: { $0.serverId == converted.serverId }) {
            appendIncoming(converted)
        }
        sortMessages()
        saveMessages()
        markReadIfNeeded()
    }

    private func markFailed(_ localId: String, message: String) {
        if let index = messages.firstIndex(where: { $0.localId == localId }) {
            messages[index].status = .failed
            saveMessages()
        }
        OCHaptics.error()
        app.showToast(message)
    }

    private func retry(_ message: ChatMessage) {
        guard let index = messages.firstIndex(where: { $0.localId == message.localId }) else { return }
        messages[index].status = .sending
        saveMessages()
        dispatch(messages[index])
    }

    private func sortMessages() {
        messages.sort { lhs, rhs in
            if lhs.createdAt == rhs.createdAt {
                return (lhs.serverId ?? 0) < (rhs.serverId ?? 0)
            }
            return lhs.createdAt < rhs.createdAt
        }
    }

    private func handleIncoming(_ message: Message) {
        let converted = ChatMessage.from(message)
        if let index = messages.firstIndex(where: {
            ($0.serverId != nil && $0.serverId == converted.serverId) || $0.localId == converted.localId
        }) {
            let oldPath = messages[index].localMediaPath
            let oldLocalId = messages[index].localId
            var updated = converted
            updated.localId = oldLocalId
            if updated.canRecall == nil {
                updated.canRecall = messages[index].canRecall
            }
            if messages[index].status == .sent {
                updated.localMediaPath = nil
            } else {
                updated.localMediaPath = oldPath
            }
            messages[index] = updated
            if updated.status == .sent && updated.localMediaPath == nil {
                ImageUtil.removeTemp(path: oldPath)
            }
        } else {
            appendIncoming(converted)
        }
        sortMessages()
        saveMessages()
        markReadIfNeeded()
    }

    // MARK: - 交互

    private func toggleVoiceMode() {
        guard ensureCanSend() else { return }
        isVoiceMode.toggle()
        if isVoiceMode {
            closeMentionPanel()
            inputFocused = false
            showEmoji = false
            showPlus = false
            Task {
                if recorder.permissionDenied {
                    await recorder.preparePermission(force: true)
                } else {
                    await recorder.preparePermission()
                }
                if recorder.permissionDenied {
                    isVoiceMode = false
                    permissionAlertMessage = "录制语音消息需要使用麦克风，请在系统设置中允许橘子聊访问麦克风。"
                }
            }
        } else {
            if recorder.isRecording {
                recorder.cancel()
            }
        }
    }

    private func startRecording() {
        guard ensureCanSend() else { return }
        voiceCancel = false
        if recorder.permissionDenied {
            permissionAlertMessage = "录制语音消息需要使用麦克风，请在系统设置中允许橘子聊访问麦克风。"
            Task { await recorder.preparePermission(force: true) }
            return
        }
        if !recorder.start() {
            app.showToast("无法开始录音，请稍后重试")
        }
    }

    private func endRecording(cancelled: Bool) {
        if cancelled {
            recorder.cancel()
            voiceCancel = false
            return
        }
        guard let result = recorder.stop() else {
            app.showToast("说话时间太短")
            voiceCancel = false
            return
        }
        voiceCancel = false
        sendVoice(url: result.0, duration: result.1)
    }

    private func toggleEmoji() {
        showEmoji.toggle()
        if showEmoji {
            closeMentionPanel()
            showPlus = false
            inputFocused = false
            if emojiTab == .sticker {
                Task { await loadStickers() }
            }
        } else {
            inputFocused = true
        }
    }

    private func togglePlus() {
        withAnimation(.easeInOut(duration: 0.18)) {
            showPlus.toggle()
        }
        if showPlus {
            closeMentionPanel()
            showEmoji = false
            inputFocused = false
        }
    }

    private func presentCardComposer(_ kind: CardComposerKind) {
        guard ensureCanSend() else { return }
        showPlus = false
        showEmoji = false
        inputFocused = false
        activeSheet = .cardComposer(kind)
    }

    /// 封禁 / 个人禁言 / 全员禁言时拦截发送入口，并统一提示。
    private func ensureCanSend() -> Bool {
        if groupBannedNow {
            app.showToast("群聊已被封禁，无法发送消息")
            return false
        }
        if selfMutedBlocked {
            app.showToast("你已被禁言，暂时无法发言")
            return false
        }
        if allMutedBlocked {
            app.showToast("全员禁言中，暂时无法发送消息")
            return false
        }
        return true
    }

    /// 个人语音/视频通话：走 /calls 信令，通话界面由 RootView 顶层的 CallOverlayView 统一承载。
    private func startPersonalCall(kind: String) {
        guard ensureCanSend() else { return }
        guard !isGroup else {
            startGroupCall()
            return
        }
        showPlus = false
        showEmoji = false
        inputFocused = false
        guard app.startCall(conversation: current, kind: kind) else { return }
    }

    /// 群通话：服务端创建 kind=call 会话并广播系统消息，发起者直接进入通话页。
    private func startGroupCall() {
        guard isGroup else { return }
        guard ensureCanSend() else { return }
        guard let groupId = current.groupId else {
            app.showToast("群信息异常")
            return
        }
        showPlus = false
        showEmoji = false
        inputFocused = false
        let groupName = current.title
        let groupAvatar = current.avatar
        Task { @MainActor in
            guard let response = await app.startGroupCall(groupId: groupId, kind: "voice"),
                  let meeting = response.meeting else { return }
            await MeetingSession.shared.begin(
                groupId: groupId,
                groupName: groupName,
                groupAvatar: groupAvatar,
                kind: "call",
                isHost: true,
                meeting: meeting,
                conversationId: conversation.id
            )
        }
    }

    private func startGroupMeeting() {
        guard isGroup else { return }
        guard isGroupManager else {
            app.showToast("仅群主或管理员可发起群会议")
            return
        }
        guard ensureCanSend() else { return }
        guard current.groupId != nil else {
            app.showToast("群信息异常")
            return
        }
        showPlus = false
        showEmoji = false
        inputFocused = false
        showGroupMeetingStart = true
    }

    /// 点击历史通话卡片：个人会话按原类型真正发起呼叫；群会话发起群通话。
    private func openCallCard(_ card: ChatCard) {
        if card.kind == "meeting" {
            app.showToast("群会议已并入群通话，请使用群通话发起")
            return
        }
        if isGroup {
            startGroupCall()
            return
        }
        startPersonalCall(kind: card.callType == "video" ? "video" : "voice")
    }

    private func openImage(_ message: ChatMessage) {
        // 图片与视频成一个连续序列，支持左右滑与 1/12 计数。
        let media = messages.filter { item in
            guard !item.isRecalled, !item.isSticker else { return false }
            let isMedia = item.type == "image" || item.type == "video" || item.isVideo
            guard isMedia else { return false }
            return Endpoints.mediaURL(item.mediaUrl) != nil || item.localMediaPath != nil
        }
        guard let index = media.firstIndex(where: { $0.localId == message.localId }) else {
            app.showToast("图片加载失败")
            return
        }
        let sources = media.map { item in
            if item.isVideo {
                return ImageViewerSource(
                    url: nil,
                    videoUrl: Endpoints.mediaURL(item.mediaUrl),
                    videoLocalPath: item.localMediaPath
                )
            }
            return ImageViewerSource(
                url: Endpoints.mediaURL(item.mediaUrl),
                localPath: item.localMediaPath
            )
        }
        viewerOpenedNearBottom = isNearBottom
        viewerOpenedLastId = messages.last?.localId
        viewerItem = ImageViewerItem(sources: sources, initialIndex: index)
    }

    /// 保存视频到相册（与图片保存共用 addOnly 权限）。
    private func saveVideo(_ message: ChatMessage) {
        let local = message.localMediaPath
        let remote = Endpoints.mediaURL(message.mediaUrl)
        guard local != nil || remote != nil else {
            app.showToast("视频加载失败")
            return
        }
        app.showToast("正在保存视频…")
        Task {
            let sourceURL: URL?
            if let local, FileManager.default.fileExists(atPath: local) {
                sourceURL = URL(fileURLWithPath: local)
            } else if let remote {
                sourceURL = try? await downloadVideoFile(remote)
            } else {
                sourceURL = nil
            }
            guard let sourceURL else {
                await MainActor.run { app.showToast("视频保存失败") }
                return
            }

            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                await MainActor.run {
                    permissionAlertMessage = "保存视频需要使用相册权限，请在系统设置中允许橘子聊添加视频。"
                }
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: sourceURL)
                }
                await MainActor.run { app.showToast("已保存到相册") }
            } catch {
                await MainActor.run { app.showToast("视频保存失败") }
            }
        }
    }

    private func downloadVideoFile(_ url: URL) async throws -> URL {
        let (temp, response) = try await URLSession.shared.download(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ApiError.network
        }
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("oc-save-\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temp, to: target)
        return target
    }

    private func playVoice(_ message: ChatMessage) {
        let remote = Endpoints.mediaURL(message.mediaUrl)
        let local = message.localMediaPath.map { URL(fileURLWithPath: $0) }
        VoicePlayer.shared.toggle(key: message.localId, url: remote ?? local)
    }

    private func currentMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}

/// 表情包缩略图：首次加载失败显示占位图标。
private struct StickerThumb: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFit()
            case .failure:
                Image(systemName: "photo")
                    .font(.system(size: 18, weight: .light))
                    .foregroundColor(OCTheme.secondaryText)
            default:
                ProgressView()
                    .scaleEffect(0.6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OCTheme.card.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// 单聊发送失败（对方删除 / 拉黑）时的本地系统提示，不提交服务端。
private enum FriendNotice {
    static let prefix = "__jz_friend_notice__:"
    static let notFriends = "NOT_FRIENDS"
    static let blockedByUser = "BLOCKED_BY_USER"
    static let blockedUser = "BLOCKED_USER"

    static func isNoticeCode(_ code: String) -> Bool {
        code == notFriends || code == blockedByUser || code == blockedUser
    }

    static func encode(_ code: String) -> String {
        prefix + code
    }

    static func code(from content: String) -> String? {
        guard content.hasPrefix(prefix) else { return nil }
        let value = String(content.dropFirst(prefix.count))
        return isNoticeCode(value) ? value : nil
    }

    static func localKey(conversationId: Int, code: String) -> String {
        "friend-notice:\(conversationId):\(code)"
    }

    static func text(_ code: String) -> String {
        switch code {
        case notFriends:
            return "对方已经将你删除，请重新添加好友验证"
        case blockedByUser:
            return "对方已经将你拉黑"
        case blockedUser:
            return "你已将对方拉黑，请先解除拉黑"
        default:
            return "消息发送失败"
        }
    }
}

struct VoiceRecordButton: View {
    var onStart: () -> Void
    var onEnd: (_ cancelled: Bool) -> Void
    var onCancelChanged: (Bool) -> Void

    @State private var pressing = false
    @State private var cancelled = false

    var body: some View {
        Text(pressing ? (cancelled ? "松开取消" : "松开发送") : "按住说话")
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(pressing ? OCTheme.primary : OCTheme.text)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(pressing ? OCTheme.primary.opacity(0.12) : OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !pressing {
                            pressing = true
                            cancelled = false
                            onStart()
                        }
                        let shouldCancel = value.translation.height < -60
                        if shouldCancel != cancelled {
                            cancelled = shouldCancel
                            onCancelChanged(shouldCancel)
                        }
                    }
                    .onEnded { _ in
                        guard pressing else { return }
                        pressing = false
                        let wasCancelled = cancelled
                        cancelled = false
                        onCancelChanged(false)
                        onEnd(wasCancelled)
                    }
            )
    }
}

// MARK: - 加号面板

private struct ChatPlusItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    let tint: Color
    let action: () -> Void
}

// MARK: - 卡片编辑

private enum CardComposerKind: String, Identifiable, Hashable {
    case redPacket = "red_packet"
    case transfer = "transfer"
    case gift = "gift"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .redPacket: return "发红包"
        case .transfer: return "转账"
        case .gift: return "送礼物"
        }
    }

    var icon: String {
        switch self {
        case .redPacket: return "yensign.circle.fill"
        case .transfer: return "arrow.left.arrow.right"
        case .gift: return "gift.fill"
        }
    }

    var tint: Color {
        switch self {
        case .redPacket: return Color(hex: 0xE5484D)
        case .transfer: return Color(hex: 0xFF8A1E)
        case .gift: return Color(hex: 0xE86AA6)
        }
    }

    var buttonTitle: String {
        switch self {
        case .redPacket: return "发送红包"
        case .transfer: return "发送转账"
        case .gift: return "发送礼物"
        }
    }
}

private enum MoneyDraft {
    case redPacket(kind: String, amount: Int, count: Int, targetUserId: Int, greeting: String, isDirect: Bool)
    case transfer(amount: Int, note: String)
    case gift(receiverId: Int, receiverName: String, giftType: String, prettyId: Int?, vipLevel: Int?)

    var summary: String {
        switch self {
        case .redPacket(let kind, let amount, let count, _, _, let isDirect):
            if isDirect { return "红包 · \(amount) 橘子币" }
            let name: String
            switch kind {
            case "exclusive": name = "专属红包"
            case "average": name = "平均红包"
            default: name = "拼手气红包"
            }
            return "\(name) · \(amount) 橘子币 · \(count) 个"
        case .transfer(let amount, let note):
            let text = note.isEmpty ? "" : " · \(note)"
            return "转账 \(amount) 橘子币\(text)"
        case .gift(_, let receiverName, _, _, _):
            return "礼物送给 \(receiverName)"
        }
    }
}

private enum MoneyStep: Equatable {
    case form
    case password
    case setPassword
}

private enum MoneyErrorText {
    static func text(_ error: ApiError) -> String {
        switch error.code ?? "" {
        case "PAYMENT_PASSWORD_NOT_SET":
            return "请先设置支付密码"
        case "PAYMENT_PASSWORD_INVALID":
            return "支付密码错误，请重试"
        case "INSUFFICIENT_COINS":
            return "橘子币不足"
        case "RED_PACKET_EXCLUSIVE":
            return "这是专属红包，仅指定好友可领取"
        case "RED_PACKET_CLAIMED":
            return "你已经领取过该红包"
        case "RED_PACKET_FINISHED":
            return "红包已被领完"
        case "RED_PACKET_EXPIRED":
            return "红包已过期"
        case "TRANSFER_SELF":
            return "不能给自己转账"
        case "TRANSFER_ACCEPTED":
            return "该转账已被领取"
        case "TRANSFER_REFUNDED":
            return "该转账已退回"
        case "GIFT_SELF":
            return "不能给自己赠送礼物"
        case "GROUP_ALL_MUTED":
            return "全员禁言中，暂时无法发送消息"
        case "GROUP_MEETING_REQUIRES_PRETTY":
            return "开通群靓号后才能发起群会议"
        case "GROUP_MEETING_FORBIDDEN":
            return "仅群主或管理员可发起群会议"
        default:
            return error.message
        }
    }

    static func text(_ error: Error) -> String {
        if let apiError = error as? ApiError {
            return text(apiError)
        }
        return "网络异常，请稍后重试"
    }
}

@MainActor
private struct MoneyComposerSheet: View {
    let kind: CardComposerKind
    let conversationId: Int
    let isGroup: Bool
    let peerId: Int
    let peerName: String
    let members: [GroupMember]
    let myId: Int
    let onSent: (Message?) -> Void

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var step: MoneyStep = .form
    @State private var packetKind = "lucky"
    @State private var amount = ""
    @State private var count = ""
    @State private var greeting = "恭喜发财，大吉大利"
    @State private var note = ""
    @State private var targetUserId = 0
    @State private var memberQuery = ""

    @State private var catalog: GiftCatalogResponse?
    @State private var catalogLoading = false
    @State private var catalogError: String?
    @State private var giftTab = "pretty"
    @State private var selectedPretty: GiftPrettyID?
    @State private var selectedVip: VipLevel?
    @State private var receiverId = 0

    @State private var pendingDraft: MoneyDraft?
    @State private var password = ""
    @State private var passwordWasSet = false
    @State private var sending = false
    @State private var formError: String?
    @State private var sendError: String?

    private var groupMembers: [GroupMember] {
        members.filter { $0.user.id != myId }
    }

    /// 红包/礼物接收人搜索：昵称、群昵称、橘子号均可匹配。
    private var filteredMembers: [GroupMember] {
        let keyword = memberQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return groupMembers }
        return groupMembers.filter { member in
            let nickname = member.user.displayName
            let groupNickname = (member.groupNickname ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let orangeNumber = member.user.orangeNumber
            return nickname.localizedCaseInsensitiveContains(keyword)
                || groupNickname.localizedCaseInsensitiveContains(keyword)
                || orangeNumber.localizedCaseInsensitiveContains(keyword)
        }
    }

    private var peerLabel: String {
        let value = peerName.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "对方" : value
    }

    /// 单聊红包不展示专属/平均/拼手气类型，统一叫「红包」。
    private var composerTitle: String {
        kind == .redPacket && !isGroup ? "红包" : kind.title
    }

    private var hasPaymentPassword: Bool {
        passwordWasSet || (app.me?.hasPaymentPasswordSet ?? false)
    }

    private var parsedAmount: Int {
        Int(amount.filter { $0.isNumber }) ?? 0
    }

    private var balance: Int {
        app.me?.coinBalance ?? 0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header

                    switch step {
                    case .form:
                        formContent
                    case .password, .setPassword:
                        passwordContent
                    }
                }
                .padding(16)
            }
            .background(OCTheme.background)
            .ocNavigationTitle(composerTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(sending)
                }
            }
            .task {
                if kind == .redPacket && !isGroup {
                    packetKind = "exclusive"
                    count = "1"
                    if peerId > 0 { targetUserId = peerId }
                }
                if kind == .gift, catalog == nil {
                    await loadCatalog()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(kind.tint.opacity(0.12))
                Image(systemName: kind.icon)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundColor(kind.tint)
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text(composerTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text("余额 \(balance) 橘子币")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var formContent: some View {
        switch kind {
        case .redPacket:
            redPacketForm
        case .transfer:
            transferForm
        case .gift:
            giftForm
        }

        if let formError {
            OCFieldError(text: formError)
        }

        OCPrimaryButton(title: kind.buttonTitle, enabled: !sending) {
            goPassword()
        }

        Text("金额以整数橘子币结算，发送后立即从余额扣除。")
            .font(.system(size: 11))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var redPacketForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isGroup {
                HStack(spacing: 8) {
                    packetChip("专属", value: "exclusive")
                    packetChip("平均", value: "average")
                    packetChip("拼手气", value: "lucky")
                    Spacer(minLength: 0)
                }
            }

            moneyField(title: "金额（橘子币）", text: $amount, placeholder: "1 - 100000")

            if isGroup {
                if packetKind == "exclusive" {
                    Text("个数：1 个（专属红包固定一个）")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    receiverSection(title: "领取人")
                } else {
                    moneyField(title: "红包个数", text: $count, placeholder: "2 - 100")
                }
            }

            greetingSection
        }
    }

    private var greetingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("祝福语")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            TextField("恭喜发财，大吉大利", text: $greeting)
                .font(.system(size: 15))
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: greeting) { value in
                    if value.count > 50 {
                        greeting = String(value.prefix(50))
                    }
                }
        }
    }

    private var transferForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("转给 \(peerLabel)")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.text)

            moneyField(title: "转账金额（橘子币）", text: $amount, placeholder: "1 - 100000")

            VStack(alignment: .leading, spacing: 8) {
                Text("转账说明（选填）")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                TextField("对方 24 小时内未收款将自动退回", text: $note)
                    .font(.system(size: 15))
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onChange(of: note) { value in
                        if value.count > 40 {
                            note = String(value.prefix(40))
                        }
                    }
            }
        }
    }

    private var giftForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                giftChip("靓号", value: "pretty")
                giftChip("会员", value: "vip")
                Spacer(minLength: 0)
            }

            if catalogLoading {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("礼物加载中…")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if let catalogError {
                VStack(alignment: .leading, spacing: 8) {
                    Text(catalogError)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.danger)
                    Button("重试") {
                        Task { await loadCatalog() }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.primary)
                }
            } else {
                giftList
            }

            if isGroup {
                receiverSection(title: "接收人")
            } else {
                HStack(spacing: 4) {
                    Text("接收人：")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                    Text(peerLabel)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.text)
                }
            }
        }
    }

    @ViewBuilder
    private var giftList: some View {
        if giftTab == "pretty" {
            let items = catalog?.prettyList ?? []
            if items.isEmpty {
                Text("暂无可赠送的靓号")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            } else {
                VStack(spacing: 8) {
                    ForEach(items) { item in
                        giftRow(
                            title: item.displayNumber,
                            subtitle: item.displayTitle,
                            price: item.price,
                            selected: selectedPretty?.id == item.id
                        ) {
                            selectedPretty = item
                            selectedVip = nil
                        }
                    }
                }
            }
        } else {
            let items = catalog?.vipList ?? []
            if items.isEmpty {
                Text("暂无可赠送的会员")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            } else {
                VStack(spacing: 8) {
                    ForEach(items) { item in
                        giftRow(
                            title: item.name,
                            subtitle: "\(item.durationDays) 天",
                            price: item.priceCoins,
                            selected: selectedVip?.level == item.level
                        ) {
                            selectedVip = item
                            selectedPretty = nil
                        }
                    }
                }
            }
        }
    }

    private func giftRow(
        title: String,
        subtitle: String,
        price: Int,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text("\(price) 橘子币")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(kind.tint)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17))
                    .foregroundColor(selected ? kind.tint : OCTheme.secondaryText.opacity(0.4))
            }
            .padding(.horizontal, 12)
            .frame(height: 54)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? kind.tint.opacity(0.55) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func receiverSection(title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            if groupMembers.isEmpty {
                Text("群成员加载中，请稍后重试")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText)
                    TextField("搜索昵称 / 群昵称 / 橘子号", text: $memberQuery)
                        .font(.system(size: 13))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    if !memberQuery.isEmpty {
                        Button {
                            memberQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                if filteredMembers.isEmpty {
                    Text("没有匹配的成员")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.vertical, 4)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(filteredMembers) { member in
                                Button {
                                    receiverId = member.user.id
                                    if packetKind == "exclusive" {
                                        targetUserId = member.user.id
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        OCAvatar(
                                            url: member.user.avatar,
                                            size: 22,
                                            corner: 7,
                                            name: member.displayName
                                        )
                                        Text(member.displayName)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(
                                                isSelectedMember(member)
                                                    ? .white
                                                    : OCTheme.text
                                            )
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 9)
                                    .frame(height: 32)
                                    .background(
                                        isSelectedMember(member)
                                            ? kind.tint
                                            : OCTheme.fieldBackground
                                    )
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    private func isSelectedMember(_ member: GroupMember) -> Bool {
        if kind == .redPacket && packetKind == "exclusive" {
            return targetUserId == member.user.id
        }
        return receiverId == member.user.id
    }

    private func packetChip(_ title: String, value: String) -> some View {
        Button {
            packetKind = value
            formError = nil
            if value == "exclusive" {
                count = "1"
                if !isGroup {
                    targetUserId = peerId
                }
            }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(packetKind == value ? .white : OCTheme.text)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(packetKind == value ? kind.tint : OCTheme.fieldBackground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func giftChip(_ title: String, value: String) -> some View {
        Button {
            giftTab = value
            formError = nil
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(giftTab == value ? .white : OCTheme.text)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(giftTab == value ? kind.tint : OCTheme.fieldBackground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func moneyField(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
            TextField(placeholder, text: text)
                .keyboardType(.numberPad)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundColor(OCTheme.text)
                .padding(.horizontal, 14)
                .frame(height: 54)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: text.wrappedValue) { value in
                    let digits = String(value.filter { $0.isNumber }.prefix(6))
                    if digits != value {
                        text.wrappedValue = digits
                    }
                }
        }
    }

    private var passwordContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let draft = pendingDraft {
                Text(draft.summary)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(OCTheme.text)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(OCTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Text(step == .setPassword ? "设置 6 位支付密码" : "输入 6 位支付密码")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.text)

            SecureField("6 位数字", text: $password)
                .keyboardType(.numberPad)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .frame(height: 54)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: password) { value in
                    let digits = String(value.filter { $0.isNumber }.prefix(6))
                    if digits != value {
                        password = digits
                    }
                }

            if step == .setPassword {
                Text("设置后立即用于本次支付，可在「编辑资料 - 支付密码」中修改。")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            if let sendError {
                Text(sendError)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
            }

            OCPrimaryButton(
                title: step == .setPassword ? "设置并支付" : "确认支付",
                loading: sending,
                enabled: password.count == 6 && !sending
            ) {
                confirmPassword()
            }

            Button {
                step = .form
                password = ""
                sendError = nil
            } label: {
                Text("返回修改")
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
            }
            .buttonStyle(.plain)
            .disabled(sending)
        }
    }

    private func goPassword() {
        guard let draft = buildDraft() else { return }
        pendingDraft = draft
        password = ""
        sendError = nil
        step = hasPaymentPassword ? .password : .setPassword
    }

    private func buildDraft() -> MoneyDraft? {
        formError = nil
        switch kind {
        case .redPacket:
            let value = parsedAmount
            guard value > 0 else {
                formError = "请输入红包金额"
                return nil
            }
            guard value <= 100000 else {
                formError = "红包金额不能超过 100000"
                return nil
            }
            if !isGroup {
                guard peerId > 0 else {
                    formError = "对方资料加载中，请稍后重试"
                    return nil
                }
                return .redPacket(
                    kind: "exclusive",
                    amount: value,
                    count: 1,
                    targetUserId: peerId,
                    greeting: greeting.trimmingCharacters(in: .whitespacesAndNewlines),
                    isDirect: true
                )
            }
            if packetKind == "exclusive" {
                guard targetUserId > 0 else {
                    formError = "请选择领取人"
                    return nil
                }
                return .redPacket(
                    kind: packetKind,
                    amount: value,
                    count: 1,
                    targetUserId: targetUserId,
                    greeting: greeting.trimmingCharacters(in: .whitespacesAndNewlines),
                    isDirect: false
                )
            }
            let countValue = Int(count.filter { $0.isNumber }) ?? 0
            guard (2...100).contains(countValue) else {
                formError = "红包个数需为 2–100"
                return nil
            }
            guard value >= countValue else {
                formError = "红包金额不能少于红包个数"
                return nil
            }
            return .redPacket(
                kind: packetKind,
                amount: value,
                count: countValue,
                targetUserId: 0,
                greeting: greeting.trimmingCharacters(in: .whitespacesAndNewlines),
                isDirect: false
            )
        case .transfer:
            let value = parsedAmount
            guard value > 0 else {
                formError = "请输入转账金额"
                return nil
            }
            guard value <= 100000 else {
                formError = "转账金额不能超过 100000"
                return nil
            }
            guard peerId > 0 else {
                formError = "对方资料加载中，请稍后重试"
                return nil
            }
            return .transfer(
                amount: value,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        case .gift:
            let receiver = isGroup ? receiverId : peerId
            guard receiver > 0 else {
                formError = "请选择接收人"
                return nil
            }
            guard receiver != myId else {
                formError = "不能给自己赠送礼物"
                return nil
            }
            if giftTab == "pretty" {
                guard let item = selectedPretty else {
                    formError = "请选择礼物"
                    return nil
                }
                return .gift(
                    receiverId: receiver,
                    receiverName: receiverName(receiver),
                    giftType: "pretty_id",
                    prettyId: item.id,
                    vipLevel: nil
                )
            }
            guard let item = selectedVip else {
                formError = "请选择礼物"
                return nil
            }
            return .gift(
                receiverId: receiver,
                receiverName: receiverName(receiver),
                giftType: "vip",
                prettyId: nil,
                vipLevel: item.level
            )
        }
    }

    private func receiverName(_ userId: Int) -> String {
        members.first(where: { $0.id == userId })?.displayName ?? peerLabel
    }

    private func loadCatalog() async {
        catalogLoading = true
        catalogError = nil
        do {
            let response = try await APIClient.shared.fetchGiftCatalog()
            catalog = response
            if response.prettyList.isEmpty && !response.vipList.isEmpty {
                giftTab = "vip"
            }
        } catch {
            catalogError = MoneyErrorText.text(error)
        }
        catalogLoading = false
    }

    private func confirmPassword() {
        guard let draft = pendingDraft, password.count == 6, !sending else { return }
        sending = true
        sendError = nil
        Task {
            if step == .setPassword {
                do {
                    _ = try await app.changePaymentPassword(oldPassword: nil, newPassword: password)
                    passwordWasSet = true
                } catch {
                    sendError = MoneyErrorText.text(error)
                    sending = false
                    return
                }
            }
            do {
                let clientId = UUID().uuidString
                var message: Message?
                switch draft {
                case let .redPacket(kind, amount, count, targetUserId, greeting, _):
                    let response = try await APIClient.shared.sendRedPacket(
                        conversationId: conversationId,
                        kind: kind,
                        amount: amount,
                        count: count,
                        targetUserId: targetUserId > 0 ? targetUserId : nil,
                        greeting: greeting.isEmpty ? nil : greeting,
                        scope: isGroup ? nil : "direct",
                        paymentPassword: password,
                        clientId: clientId
                    )
                    if let coins = response.coins {
                        app.updateCoins(coins)
                    }
                    message = response.message
                case let .transfer(amount, note):
                    let response = try await APIClient.shared.sendTransfer(
                        conversationId: conversationId,
                        amount: amount,
                        note: note.isEmpty ? nil : note,
                        paymentPassword: password,
                        clientId: clientId
                    )
                    if let coins = response.coins {
                        app.updateCoins(coins)
                    }
                    message = response.message
                case let .gift(receiverId, _, giftType, prettyId, vipLevel):
                    let response = try await APIClient.shared.sendGift(
                        conversationId: conversationId,
                        receiverId: receiverId,
                        giftType: giftType,
                        prettyId: prettyId,
                        vipLevel: vipLevel,
                        paymentPassword: password,
                        clientId: clientId
                    )
                    if let coins = response.coins {
                        app.updateCoins(coins)
                    }
                    message = response.message
                }
                sending = false
                onSent(message)
            } catch let error as ApiError {
                sending = false
                sendError = MoneyErrorText.text(error)
                if error.code == "GROUP_ALL_MUTED" {
                    app.showToast("全员禁言中，暂时无法发送消息")
                }
                switch error.code ?? "" {
                case "PAYMENT_PASSWORD_NOT_SET":
                    step = .setPassword
                    password = ""
                case "PAYMENT_PASSWORD_INVALID":
                    password = ""
                default:
                    break
                }
            } catch {
                sending = false
                sendError = MoneyErrorText.text(error)
            }
        }
    }
}

private struct GiftReceiverInfo {
    var name: String
    var avatar: String?
    var vipLevel: Int = 0
    var pretty: Bool = false
    var prettyNumber: String = ""
}

@MainActor
private struct ChatCardDetailSheet: View {
    let card: ChatCard
    let isGroup: Bool
    var peerId: Int? = nil
    var peerVipLevel: Int = 0
    var peerPretty: Bool = false
    var peerOrangeId: String = ""
    let onClose: () -> Void

    @EnvironmentObject private var app: AppState

    @State private var loading = true
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var redPacketDetail: RedPacketDetailResponse?
    @State private var transfer: Transfer?
    @State private var claimed = false
    @State private var claimedAmount = 0
    @State private var claiming = false
    @State private var claimSuccess = false
    @State private var accepting = false
    @State private var refunding = false

    private var myId: Int { app.me?.id ?? 0 }

    private var packet: RedPacket? { redPacketDetail?.redPacket }

    private var isSender: Bool {
        guard let packet, myId > 0 else { return false }
        return packet.senderId == myId
    }

    private var viewerClaimAmount: Int {
        claimedAmount > 0 ? claimedAmount : (redPacketDetail?.claimAmount ?? 0)
    }

    private var alreadyClaimed: Bool {
        claimed || (redPacketDetail?.isClaimed ?? false) || claimedAmount > 0
    }

    private var canClaim: Bool {
        guard let packet, packet.isActive, !alreadyClaimed, !isSender else { return false }
        guard (packet.remainingCount ?? 0) > 0 else { return false }
        if packet.kind == "exclusive" {
            return packet.targetUserId == myId
        }
        return true
    }

    private var exclusiveBlocked: Bool {
        guard let packet, !alreadyClaimed, !isSender, packet.kind == "exclusive" else { return false }
        return packet.targetUserId != myId
    }

    private var canAcceptTransfer: Bool {
        guard let transfer = transfer, transfer.isPending else { return false }
        return transfer.receiverId == myId && transfer.senderId != myId
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if card.kind == "gift" {
                        giftHero
                    } else if card.kind != "red_packet" && card.kind != "transfer" {
                        hero
                    }

                    switch card.kind {
                    case "red_packet":
                        redPacketContent
                    case "transfer":
                        transferContent
                    case "gift":
                        giftContent
                    default:
                        defaultContent
                    }

                    if let actionError, card.kind != "red_packet" {
                        Text(actionError)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                    }

                    if card.kind != "red_packet" && card.kind != "gift" && card.kind != "transfer" {
                        OCPrimaryButton(title: "关闭", action: onClose)
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 16)
            }
            .background(OCTheme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if card.kind == "gift" {
                    OCPrimaryButton(title: "知道了", action: onClose)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 12)
                        .background(OCTheme.background)
                }
            }
            .ocNavigationTitle(card.kind == "gift" ? "礼物详情" : (card.kind == "red_packet" ? "红包详情" : (card.kind == "transfer" ? "转账详情" : "卡片详情")))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", action: onClose)
                }
            }
            .task(id: card.kind) {
                await load()
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var redPacketContent: some View {
        if loading {
            progress
        } else if let packet = packet {
            VStack(spacing: 14) {
                redPacketHeaderCard(packet)
                redPacketClaimList(packet)
            }
        } else {
            fallbackContent
        }
    }

    private func redPacketHeaderCard(_ packet: RedPacket) -> some View {
        let vip = packet.effectiveSenderVipLevel
        let pretty = packet.senderIsPretty
        return VStack(spacing: 14) {
            HStack(spacing: 12) {
                OCAvatar(url: packet.senderAvatar, size: 64, name: packet.senderDisplayName)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        Text(packet.senderDisplayName)
                            .font(.system(size: 17, weight: .semibold))
                            .ocNameStyle(vipLevel: vip, pretty: pretty, fallback: OCTheme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if vip > 0 {
                            OCVipBadge(level: vip, height: 15, animated: false, shimmer: false)
                                .fixedSize()
                        }
                        if pretty {
                            OCPersonalPrettyBadge(
                                number: isGroup ? "" : packet.senderOrangeNumber,
                                height: 16,
                                animated: false
                            )
                            .fixedSize()
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(OCTheme.card)
                    .clipShape(Capsule())
                    Text(isSender ? "你发出的红包" : "给你发了一个红包")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.82))
                }
                Spacer(minLength: 0)
            }

            Text(packet.greetingText)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.white.opacity(0.96))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .frame(maxWidth: .infinity)

            redPacketAmountBlock(packet)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(redPacketGradientBackground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
        )
        .shadow(color: Color(hex: 0xC42F36).opacity(0.24), radius: 16, x: 0, y: 8)
        .padding(.horizontal, 16)
    }

    private var redPacketGradientBackground: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xFF8A6E), Color(hex: 0xE5484D), Color(hex: 0xB8262D)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 190, height: 190)
                .offset(x: 120, y: -110)
            Circle()
                .fill(Color(hex: 0xFFD36E).opacity(0.14))
                .frame(width: 150, height: 150)
                .offset(x: -120, y: 140)
        }
    }

    @ViewBuilder
    private func redPacketAmountBlock(_ packet: RedPacket) -> some View {
        VStack(spacing: 8) {
            if claimSuccess {
                Text("\(claimedAmount)")
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.45)
                    .lineLimit(1)
                    .transition(.scale(scale: 0.55, anchor: .center).combined(with: .opacity))
                Text("已存入橘子币")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Color(hex: 0xFFF1C9))
                    .transition(.opacity)
                redPacketStatusPill(packet)
            } else if alreadyClaimed || isSender {
                Text(packetAmountText(packet))
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.45)
                    .lineLimit(1)
                Text("橘子币")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.82))
                redPacketStatusPill(packet)
                if alreadyClaimed {
                    Text("你已领取 \(viewerClaimAmount) 橘子币")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color(hex: 0xFFF1C9))
                }
            } else {
                Text("?")
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text(canClaim || exclusiveBlocked ? "金额待领取" : packetStatusText(packet))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                if canClaim {
                    redPacketOpenButton
                    Text("领取后存入橘子币")
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.75))
                } else if exclusiveBlocked {
                    Text("仅指定好友可领取")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }
            }

            Text("\(packetKindText(packet.kind)) · \(packet.count ?? 0) 个")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.72))
                .padding(.top, 2)
        }
    }

    private var redPacketOpenButton: some View {
        Button {
            claimRedPacket()
        } label: {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 104, height: 104)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0xFFE7A6), Color(hex: 0xFFB13D), Color(hex: 0xE5484D)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 86, height: 86)
                    .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1.2))
                if claiming {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else {
                    Text("開")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundColor(.white)
                        .shadow(color: Color(hex: 0x8C1D20).opacity(0.35), radius: 2, x: 0, y: 1)
                }
            }
            .frame(width: 104, height: 104)
            .contentShape(Circle())
        }
        .buttonStyle(RedPacketOpenButtonStyle())
        .disabled(claiming)
        .padding(.top, 2)
        .accessibilityLabel(claiming ? "正在领取红包" : "开红包")
    }

    private func redPacketStatusPill(_ packet: RedPacket) -> some View {
        Text(packetStatusText(packet))
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .frame(height: 23)
            .background(Color.white.opacity(0.18))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.7))
    }

    private func packetAmountText(_ packet: RedPacket) -> String {
        packet.isAmountHidden ? "?" : "\(packet.amount ?? 0)"
    }

    @ViewBuilder
    private func redPacketClaimList(_ packet: RedPacket) -> some View {
        if !packet.claimList.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("已领取")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Text("\(max(0, (packet.count ?? 0) - (packet.remainingCount ?? 0)))/\(packet.count ?? 0)")
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                    Spacer(minLength: 0)
                    if !packet.isAmountHidden {
                        Text("剩余 \(packet.remainingCoins ?? 0) 橘子币")
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                ForEach(packet.claimList) { claim in
                    redPacketClaimRow(claim, hidden: packet.isAmountHidden)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 16)
        }
    }

    private func redPacketClaimRow(_ claim: RedPacketClaim, hidden: Bool) -> some View {
        HStack(spacing: 8) {
            OCAvatar(url: claim.avatar, size: 24, name: claim.displayName)
            OCUserNameLine(
                name: claim.displayName,
                vipLevel: claim.effectiveVipLevel,
                pretty: claim.isPretty,
                prettyNumber: isGroup ? nil : claim.orangeNumber,
                font: .system(size: 13),
                badgeHeight: 12
            )
            .layoutPriority(1)
            Spacer(minLength: 6)
            Text(hidden ? "?" : "\(claim.amount ?? 0) 橘子币")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(hidden ? OCTheme.secondaryText : OCTheme.goldText)
                .lineLimit(1)
                .layoutPriority(2)
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var transferContent: some View {
        if loading {
            progress
        } else if let transfer = transfer {
            VStack(spacing: 14) {
                transferHero(transfer)
                transferParties(transfer)
                transferNoteCard(transfer)
                transferExpiryHint(transfer)
                transferActions(transfer)
            }
        } else {
            fallbackContent
        }
    }

    private struct TransferParty {
        var id: Int
        var name: String
        var avatar: String?
        var vipLevel: Int
        var pretty: Bool
        var prettyNumber: String
    }

    /// 发送人 / 收款人的头像、昵称与 VIP / 靓号；群内只保号「靓」不展示号码。
    private func transferParty(userId: Int?, name: String?, avatar: String?, fallback: String) -> TransferParty {
        let id = userId ?? 0
        var displayName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var resolvedAvatar = avatar
        var vipLevel = 0
        var pretty = false
        var prettyNumber = ""
        if id > 0 {
            if let me = app.me, me.id == id {
                if displayName.isEmpty { displayName = me.displayName }
                if (resolvedAvatar ?? "").isEmpty { resolvedAvatar = me.avatar }
                vipLevel = me.effectiveVipLevel
                pretty = me.isPretty
                prettyNumber = me.orangeNumber
            } else if let friend = app.friends.first(where: { $0.user.id == id }) {
                if displayName.isEmpty { displayName = friend.displayName }
                if (resolvedAvatar ?? "").isEmpty { resolvedAvatar = friend.user.avatar }
                vipLevel = friend.user.effectiveVipLevel
                pretty = friend.user.isPretty
                prettyNumber = friend.user.orangeNumber
            } else if let peerId, peerId == id {
                vipLevel = peerVipLevel
                pretty = peerPretty
                prettyNumber = peerOrangeId
            }
        }
        return TransferParty(
            id: id,
            name: displayName.isEmpty ? fallback : displayName,
            avatar: resolvedAvatar,
            vipLevel: vipLevel,
            pretty: pretty,
            prettyNumber: isGroup ? "" : prettyNumber
        )
    }

    private func transferHero(_ transfer: Transfer) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let sender = transferParty(
            userId: transfer.senderId,
            name: transfer.senderName,
            avatar: transfer.senderAvatar,
            fallback: transfer.senderId == myId ? "我" : "好友"
        )
        let receiver = transferParty(
            userId: transfer.receiverId,
            name: transfer.receiverName,
            avatar: transfer.receiverAvatar,
            fallback: transfer.receiverId == myId ? "我" : "对方"
        )
        let mine = transfer.senderId == myId
        return VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.left.arrow.right.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                Text(mine ? "转账给 \(receiver.name)" : "来自 \(sender.name) 的转账")
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundColor(.white.opacity(0.94))

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(transfer.amount ?? 0)")
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.45)
                    .lineLimit(1)
                Text("橘子币")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.82))
            }
            .frame(maxWidth: .infinity)

            Text(transferStatusText(transfer))
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .frame(height: 24)
                .background(Color.white.opacity(0.18))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.24), lineWidth: 0.7))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .background(
            ZStack {
                Image("CardTransfer")
                    .resizable()
                    .scaledToFill()
                    .clipped()
                LinearGradient(
                    colors: [Color.black.opacity(0.46), Color.black.opacity(0.22)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        )
        .clipShape(shape)
        .overlay(shape.stroke(Color.white.opacity(0.14), lineWidth: 0.8))
        .shadow(color: Color(hex: 0xE0660A).opacity(0.22), radius: 16, x: 0, y: 8)
        .padding(.horizontal, 16)
    }

    private func transferParties(_ transfer: Transfer) -> some View {
        let sender = transferParty(
            userId: transfer.senderId,
            name: transfer.senderName,
            avatar: transfer.senderAvatar,
            fallback: transfer.senderId == myId ? "我" : "好友"
        )
        let receiver = transferParty(
            userId: transfer.receiverId,
            name: transfer.receiverName,
            avatar: transfer.receiverAvatar,
            fallback: transfer.receiverId == myId ? "我" : "对方"
        )
        return VStack(spacing: 0) {
            transferPartyRow(sender, role: "发送人")
            OCRowDivider(leading: 66)
            transferPartyRow(receiver, role: "收款人")
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func transferPartyRow(_ party: TransferParty, role: String) -> some View {
        HStack(spacing: 11) {
            OCAvatar(
                url: party.avatar,
                size: 44,
                corner: 12,
                name: party.name,
                vipLevel: party.vipLevel,
                pretty: party.pretty
            )
            VStack(alignment: .leading, spacing: 3) {
                OCUserNameLine(
                    name: party.name,
                    vipLevel: party.vipLevel,
                    pretty: party.pretty,
                    prettyNumber: party.prettyNumber,
                    font: .system(size: 15, weight: .semibold),
                    badgeHeight: 13
                )
                Text(role)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Spacer(minLength: 6)
            if party.id == myId {
                Text("我")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(OCTheme.primaryDark)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func transferNoteCard(_ transfer: Transfer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("备注")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            Text(transfer.noteText.isEmpty ? "无备注" : transfer.noteText)
                .font(.system(size: 14))
                .foregroundColor(transfer.noteText.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func transferExpiryHint(_ transfer: Transfer) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: transfer.isRefunded ? "arrow.uturn.backward.circle" : "clock.arrow.circlepath")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.goldText)
            Text(transferExpiryText(transfer))
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
    }

    private func transferExpiryText(_ transfer: Transfer) -> String {
        switch transfer.statusKey {
        case "accepted":
            if let acceptedAt = transfer.acceptedAt, acceptedAt > 0 {
                return "收款人已于 \(TimeText.feed(acceptedAt)) 领取，转账已完成"
            }
            return "收款人已领取，转账已完成"
        case "refunded":
            if let refundedAt = transfer.refundedAt, refundedAt > 0 {
                return "转账已于 \(TimeText.feed(refundedAt)) 退回给发送人"
            }
            return "转账已退回给发送人"
        default:
            if let expiresAt = transfer.expiresAt, expiresAt > 0 {
                return "24 小时内未领取，将于 \(TimeText.feed(expiresAt)) 自动退回给发送人"
            }
            return "24 小时内未领取将自动退回给发送人"
        }
    }

    @ViewBuilder
    private func transferActions(_ transfer: Transfer) -> some View {
        if canAcceptTransfer {
            HStack(spacing: 10) {
                Button {
                    refundTransferAction()
                } label: {
                    Text(refunding ? "退回中…" : "退回")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(OCTheme.primaryDark)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(OCTheme.primary.opacity(0.1))
                        .clipShape(Capsule())
                        .opacity(refunding ? 0.5 : 1)
                }
                .buttonStyle(OCPressButtonStyle())
                .disabled(refunding || accepting)

                OCPrimaryButton(
                    title: accepting ? "收款中…" : "确认收款",
                    loading: accepting,
                    enabled: !accepting && !refunding
                ) {
                    acceptTransfer()
                }
            }
            .padding(.horizontal, 16)
        } else if transfer.isPending && transfer.senderId == myId {
            Button {
                refundTransferAction()
            } label: {
                Text(refunding ? "退回中…" : "退回转账")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(OCTheme.primaryDark)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(OCTheme.primary.opacity(0.1))
                    .clipShape(Capsule())
                    .opacity(refunding ? 0.5 : 1)
            }
            .buttonStyle(OCPressButtonStyle())
            .disabled(refunding)
            .padding(.horizontal, 16)
        } else {
            OCPrimaryButton(title: "关闭", action: onClose)
                .padding(.horizontal, 16)
        }
    }

    private var giftContent: some View {
        giftInfoCard
    }

    private var giftHero: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return ZStack {
            Image("CardGift")
                .resizable()
                .scaledToFill()

            LinearGradient(
                colors: [Color.black.opacity(0.42), Color.black.opacity(0.30)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [Color(hex: 0xE86AA6).opacity(0.26), Color.clear],
                center: .bottomTrailing,
                startRadius: 0,
                endRadius: 220
            )

            VStack(spacing: 10) {
                Image(systemName: "gift.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundColor(.white)
                    .shadow(color: Color.black.opacity(0.26), radius: 6, x: 0, y: 2)

                Text(giftDisplayName)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                Text("礼物已送达")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.8))
            }
            .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 190)
        .clipped()
        .clipShape(shape)
        .overlay(shape.stroke(Color.white.opacity(0.16), lineWidth: 0.8))
        .shadow(color: Color(hex: 0xB94C86).opacity(0.24), radius: 16, x: 0, y: 8)
        .padding(.horizontal, 16)
    }

    private var giftInfoCard: some View {
        let receiver = giftReceiver
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                OCAvatar(url: receiver.avatar, size: 40, name: receiver.name)
                VStack(alignment: .leading, spacing: 4) {
                    Text("接收人")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText)
                    OCUserNameLine(
                        name: receiver.name,
                        vipLevel: receiver.vipLevel,
                        pretty: receiver.pretty,
                        prettyNumber: isGroup ? nil : receiver.prettyNumber,
                        font: .system(size: 16, weight: .semibold),
                        badgeHeight: 14
                    )
                }
                Spacer(minLength: 0)
            }

            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)

            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color(hex: 0xE86AA6).opacity(0.12))
                        .frame(width: 34, height: 34)
                    Image(systemName: "gift.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Color(hex: 0xE86AA6))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("礼物内容")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText)
                    Text(giftContentText)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }

            if let note = giftNote {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "text.quote")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 1)
                    Text(note)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                }
                .padding(12)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack(spacing: 8) {
                Text("状态")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(OCTheme.secondaryText)
                giftStatusPill
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
        .clipShape(shape)
        .overlay(shape.stroke(OCTheme.separator, lineWidth: 0.7))
        .padding(.horizontal, 16)
    }

    private var giftStatusPill: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(OCTheme.online)
                .frame(width: 5, height: 5)
            Text(giftStatusText)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(OCTheme.online)
        }
        .padding(.horizontal, 9)
        .frame(height: 23)
        .background(OCTheme.online.opacity(0.12))
        .clipShape(Capsule())
    }

    private var giftStatusText: String {
        let status = (card.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch status.lowercased() {
        case "", "delivered", "success": return "已送达"
        case "pending": return "待送达"
        case "refunded": return "已退回"
        default: return status
        }
    }

    private var giftDisplayName: String {
        let name = ChatCardStyle.giftText(card)
        return name.isEmpty ? "橘子礼物" : name
    }

    private var giftContentText: String {
        let type = (card.giftType ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let value = (card.giftValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if type.hasPrefix("vip") {
            let level = Int(value) ?? (card.vipLevel ?? 0)
            return level > 0 ? "\(app.vipName(for: level))礼物" : "会员礼物"
        }
        if type.hasPrefix("pretty") {
            let number = value.isEmpty ? prettyNumberFromGiftName : value
            return number.isEmpty ? "靓号礼物" : "靓号 \(number)"
        }
        return giftDisplayName
    }

    private var prettyNumberFromGiftName: String {
        let name = giftDisplayName
        for prefix in ["靓号", "Pretty", "pretty"] where name.hasPrefix(prefix) {
            return String(name.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    private var giftNote: String? {
        let note = (card.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return note.isEmpty ? nil : note
    }

    private var giftReceiver: GiftReceiverInfo {
        let targetId = card.receiverId ?? 0
        let cardName = (card.receiverName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if targetId > 0, let me = app.me, me.id == targetId {
            return GiftReceiverInfo(
                name: me.displayName,
                avatar: me.avatar,
                vipLevel: me.effectiveVipLevel,
                pretty: me.isPretty,
                prettyNumber: me.orangeNumber
            )
        }
        if targetId > 0, let friend = app.friends.first(where: { $0.user.id == targetId }) {
            let user = friend.user
            return GiftReceiverInfo(
                name: friend.displayName,
                avatar: user.avatar,
                vipLevel: user.effectiveVipLevel,
                pretty: user.isPretty,
                prettyNumber: user.orangeNumber
            )
        }
        if targetId > 0,
           let conversation = app.conversations.first(where: { !$0.isGroup && $0.peerId == targetId }) {
            return GiftReceiverInfo(
                name: cardName.isEmpty ? conversation.title : cardName,
                avatar: conversation.avatar,
                vipLevel: conversation.effectivePeerVipLevel,
                pretty: conversation.peerIsPretty,
                prettyNumber: conversation.peerOrangeId ?? ""
            )
        }
        return GiftReceiverInfo(
            name: cardName.isEmpty ? "橘子用户" : cardName,
            avatar: card.avatar,
            vipLevel: card.vipLevel ?? 0,
            pretty: card.isPretty ?? false,
            prettyNumber: card.orangeId ?? ""
        )
    }

    private var defaultContent: some View {
        VStack(spacing: 0) {
            if !ChatCardStyle.amountText(card).isEmpty {
                detailRow("金额", ChatCardStyle.amountText(card))
                dividerRow
            }
            if let note = card.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                detailRow("备注", note)
            }
            if ChatCardStyle.isCall(card) {
                detailRow("通话", ChatCardStyle.callSubtitle(card))
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var fallbackContent: some View {
        VStack(spacing: 10) {
            if !ChatCardStyle.amountText(card).isEmpty {
                Text(ChatCardStyle.amountText(card))
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(OCTheme.text)
            }
            Text(loadError ?? (card.kind == "red_packet" ? "红包信息已失效，无法查看详情" : "转账记录不存在或已失效"))
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var progress: some View {
        HStack {
            Spacer()
            ProgressView()
                .scaleEffect(0.9)
            Spacer()
        }
        .frame(height: 110)
    }

    private var hero: some View {
        let palette = ChatCardStyle.palette(for: card)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.2))
                    .frame(width: 62, height: 62)
                Image(systemName: ChatCardStyle.icon(card))
                    .font(.system(size: 27, weight: .semibold))
                    .foregroundColor(.white)
            }

            Text(heroTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white.opacity(0.95))
                .lineLimit(1)

            if card.isTransfer {
                Text(ChatCardStyle.amountValue(card))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(ChatCardStyle.amountUnit(card))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.82))
            } else if card.isGift {
                Text(ChatCardStyle.giftPlaceholder)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
            } else {
                Text(card.isRedPacket ? card.redPacketKindName : "橘子红包")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
            }

            if let caption = heroCaption {
                Text(caption)
                    .font(.system(size: 12.5))
                    .foregroundColor(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            if let status = heroStatus {
                Text(status)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Color.white.opacity(0.2))
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .background(
            ZStack {
                Image(ChatCardStyle.assetName(for: card))
                    .resizable()
                    .scaledToFill()
                    .clipped()
                LinearGradient(
                    colors: ChatCardStyle.scrimColors(for: card),
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        )
        .clipShape(shape)
        .shadow(color: (palette.last ?? .black).opacity(0.22), radius: 14, x: 0, y: 6)
        .padding(.horizontal, 16)
    }

    private var heroTitle: String {
        switch card.kind {
        case "red_packet": return "橘子红包"
        case "transfer":
            let to = (card.toName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return to.isEmpty ? "橘子转账" : "转账给 \(to)"
        case "gift": return "橘子礼物"
        default: return ChatCardStyle.headline(card)
        }
    }

    private var heroCaption: String? {
        switch card.kind {
        case "red_packet":
            let greeting = (card.greeting ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !greeting.isEmpty { return greeting }
            let note = (card.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return note.isEmpty ? nil : note
        case "transfer":
            let note = (card.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return note.isEmpty ? nil : note
        case "gift":
            let receiver = (card.receiverName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return receiver.isEmpty ? nil : "送给 \(receiver)"
        default:
            return nil
        }
    }

    private var heroStatus: String? {
        switch card.kind {
        case "red_packet":
            if let packet { return packetStatusText(packet) }
            return nil
        case "transfer":
            if let transfer { return transferStatusText(transfer) }
            let status = (card.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return status.isEmpty ? nil : status
        case "gift":
            return "已送达"
        default:
            return nil
        }
    }

    private var dividerRow: some View {
        Rectangle()
            .fill(OCTheme.separator)
            .frame(height: 0.5)
            .padding(.leading, 14)
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 52, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.text)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
    }

    private func packetKindText(_ kind: String?) -> String {
        switch kind ?? "" {
        case "exclusive": return "专属红包"
        case "average": return "平均红包"
        case "lucky": return "拼手气红包"
        default: return "红包"
        }
    }

    private func packetStatusText(_ packet: RedPacket) -> String {
        switch packet.statusKey {
        case "active": return "进行中"
        case "finished": return "已领完"
        case "expired": return "已过期"
        default: return packet.status ?? "进行中"
        }
    }

    private func transferStatusText(_ transfer: Transfer) -> String {
        switch transfer.statusKey {
        case "pending": return "待收款"
        case "accepted": return "已收款"
        case "refunded": return "已退回"
        default: return transfer.status ?? "待收款"
        }
    }

    private func load(showLoading: Bool = true) async {
        if showLoading {
            loading = true
        }
        loadError = nil
        switch card.kind {
        case "red_packet":
            guard let id = card.redPacketId, id > 0 else {
                loadError = "红包信息已失效，无法查看详情"
                loading = false
                return
            }
            do {
                redPacketDetail = try await APIClient.shared.fetchRedPacket(id: id)
            } catch {
                loadError = MoneyErrorText.text(error)
            }
        case "transfer":
            guard let id = card.transferId, id > 0 else {
                loadError = "转账记录不存在或已失效"
                loading = false
                return
            }
            do {
                let response = try await APIClient.shared.fetchTransfer(id: id)
                transfer = response.transfer
                if response.transfer == nil {
                    loadError = "转账记录不存在或已失效"
                }
            } catch {
                loadError = MoneyErrorText.text(error)
            }
        default:
            break
        }
        loading = false
    }

    private func claimRedPacket() {
        guard let id = card.redPacketId, id > 0, !claiming else { return }
        claiming = true
        actionError = nil
        Task {
            do {
                let response = try await APIClient.shared.claimRedPacket(id: id)
                if let coins = response.coins {
                    app.updateCoins(coins)
                }
                let amount = response.amount ?? 0
                claimed = true
                claimedAmount = amount
                withAnimation(.spring(response: 0.5, dampingFraction: 0.68)) {
                    claimSuccess = true
                }
                if let packet = response.redPacket {
                    redPacketDetail = RedPacketDetailResponse(
                        redPacket: packet,
                        claimed: true,
                        claimAmount: response.amount
                    )
                }
                await load(showLoading: false)
                app.showToast("已领取 \(amount) 橘子币")
            } catch {
                claimed = false
                claimSuccess = false
                actionError = nil
                app.showToast(MoneyErrorText.text(error))
                await load(showLoading: false)
            }
            claiming = false
        }
    }

    private func refundTransferAction() {
        guard let id = transfer?.id ?? card.transferId, id > 0, !refunding else { return }
        refunding = true
        actionError = nil
        Task {
            do {
                let response = try await APIClient.shared.refundTransfer(id: id)
                if let coins = response.coins {
                    app.updateCoins(coins)
                }
                if let updated = response.transfer {
                    transfer = updated
                }
                await load(showLoading: false)
                app.showToast("已退回转账")
            } catch {
                actionError = MoneyErrorText.text(error)
                await load(showLoading: false)
            }
            refunding = false
        }
    }

    private func acceptTransfer() {
        guard let id = card.transferId, id > 0, !accepting else { return }
        accepting = true
        actionError = nil
        Task {
            do {
                let response = try await APIClient.shared.acceptTransfer(id: id)
                if let coins = response.coins {
                    app.updateCoins(coins)
                }
                if let updated = response.transfer {
                    transfer = updated
                }
                await load(showLoading: false)
                app.showToast("已收款")
            } catch {
                actionError = MoneyErrorText.text(error)
                await load(showLoading: false)
            }
            accepting = false
        }
    }
}

private struct RedPacketOpenButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        return configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.68),
                value: configuration.isPressed
            )
    }
}

// MARK: - 悬浮消息工具栏

private struct ChatActionBarPointer: Shape {
    let pointsDown: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if pointsDown {
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        } else {
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        path.closeSubpath()
        return path
    }
}

private struct ChatFloatingActionBar: View {
    let items: [ChatMessageAction]
    var disabled: Bool = false
    let onSelect: (ChatMessageAction) -> Void

    static let fill = Color(hex: 0x24242A).opacity(0.97)

    private static let columnCount = 5
    private static let itemWidth: CGFloat = 50
    private static let itemHeight: CGFloat = 46
    private static let rowSpacing: CGFloat = 2
    private static let padding: CGFloat = 6

    static func layoutSize(for count: Int) -> CGSize {
        let rows = min(2, max(1, Int(ceil(Double(count) / Double(columnCount)))))
        let width = CGFloat(columnCount) * itemWidth + padding * 2
        let height = CGFloat(rows) * itemHeight + CGFloat(rows - 1) * rowSpacing + padding * 2
        return CGSize(width: width, height: height)
    }

    private var rowCount: Int {
        min(2, max(1, Int(ceil(Double(items.count) / Double(Self.columnCount)))))
    }

    var body: some View {
        VStack(spacing: Self.rowSpacing) {
            ForEach(0..<rowCount, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<Self.columnCount, id: \.self) { column in
                        let index = row * Self.columnCount + column
                        if items.indices.contains(index) {
                            actionButton(items[index])
                        } else {
                            Color.clear
                                .frame(width: Self.itemWidth, height: Self.itemHeight)
                        }
                    }
                }
            }
        }
        .padding(Self.padding)
        .background(Self.fill)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 0.6)
        )
        .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 6)
    }

    private func actionColor(_ item: ChatMessageAction) -> Color {
        // 工具栏背景固定深色，文字/图标必须用固定白色，不能跟随深色主题变暗。
        if disabled { return Color.white.opacity(0.35) }
        return item.destructive ? Color(hex: 0xFF9A90) : Color.white
    }

    private func actionButton(_ item: ChatMessageAction) -> some View {
        Button {
            onSelect(item)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: item.icon)
                    .font(.system(size: 16, weight: .medium))
                Text(item.title)
                    .font(.system(size: 9.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundColor(actionColor(item))
            .frame(width: Self.itemWidth, height: Self.itemHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}
