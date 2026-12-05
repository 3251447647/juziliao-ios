import SwiftUI
import Combine

/// 群会议 / 群通话的全局会话：持有 LiveKit 控制器，会议页、通话页与 Tab 悬浮窗共享状态。
/// 页面重建不会导致断线；结束后的返回目标也由这里统一记录。
@MainActor
final class MeetingSession: ObservableObject {
    static let shared = MeetingSession()

    let controller = GroupMeetingController()

    @Published private(set) var isActive = false
    @Published private(set) var groupId = 0
    @Published private(set) var groupName = ""
    @Published private(set) var groupAvatar: String?
    @Published private(set) var kind = "meeting"
    /// 当前呈现页使用的会话类型：结束会话后仍保留，避免关闭动画中页面从通话页切成会议页。
    @Published private(set) var presentedKind = "meeting"
    @Published private(set) var isHost = false
    @Published private(set) var meeting: ActiveMeeting?
    @Published private(set) var startedAt = Date()
    /// 群会话对应的聊天会话 id，用于从悬浮窗结束后回到群聊。
    @Published private(set) var conversationId = 0
    @Published private(set) var presentedFromFloating = false
    @Published var minimized = false
    @Published var miniOffset = CGSize.zero

    private var commentTask: Task<Void, Never>?
    private var endingLocally = false
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        NotificationCenter.default.publisher(for: .ocGroupSessionEnded)
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                Task { @MainActor in
                    guard let self else { return }
                    self.handleSessionEnded(notification)
                }
            }
            .store(in: &cancellables)
    }

    var isCall: Bool { effectiveKind == "call" }

    /// 当前呈现页是否为群通话：悬浮窗恢复和全屏呈现都以它分流，避免误进群会议页。
    var presentedIsCall: Bool {
        let value = presentedKind
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return value == "call"
    }

    /// 服务端会话类型优先；服务端未下发或为空时退回调用方传入的 kind。
    var effectiveKind: String {
        let serverKind = (meeting?.kind ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return serverKind.isEmpty ? kind : serverKind
    }

    var kindName: String { isCall ? "群通话" : "群会议" }

    var title: String {
        if let title = meeting?.title?.trimmingCharacters(in: .whitespacesAndNewlines),
           !title.isEmpty {
            return title
        }
        return kindName
    }

    var elapsedSeconds: Int {
        max(0, Int(Date().timeIntervalSince(startedAt)))
    }

    /// 进入会话：同群同类型已在通话中时只恢复窗口，不重复加入房间。
    func begin(
        groupId: Int,
        groupName: String,
        groupAvatar: String?,
        kind: String,
        isHost: Bool,
        meeting: ActiveMeeting? = nil,
        conversationId: Int? = nil
    ) async {
        guard groupId > 0 else { return }
        if isActive, self.groupId == groupId, effectiveKind == kind {
            // 复用已连接的会话时同步呈现类型，避免悬浮窗恢复读到旧值。
            presentedKind = effectiveKind
            minimized = false
            if let conversationId, conversationId > 0 {
                self.conversationId = conversationId
            }
            return
        }
        await finish(refresh: false)

        self.groupId = groupId
        self.groupName = groupName
        self.groupAvatar = groupAvatar
        self.kind = kind
        let serverKind = (meeting?.kind ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        self.presentedKind = serverKind.isEmpty ? kind : serverKind
        self.isHost = isHost
        self.meeting = meeting
        self.conversationId = conversationId
            ?? AppState.shared.conversations.first(where: { $0.groupId == groupId })?.id
            ?? 0
        self.presentedFromFloating = false
        if let millis = meeting?.startedAt, millis > 0 {
            startedAt = Date(timeIntervalSince1970: Double(millis) / 1000)
        } else {
            startedAt = Date()
        }
        miniOffset = .zero
        minimized = false
        isActive = true

        await controller.join(
            groupId: groupId,
            isHost: isHost,
            isCall: kind == "call"
        )
        if case .connected = controller.state {
            if kind != "call" {
                startCommentPolling()
            }
            OCHaptics.impact(.medium)
        }
    }

    func minimize() {
        guard isActive else { return }
        minimized = true
    }

    func restore() {
        guard isActive else { return }
        minimized = false
    }

    /// 从悬浮窗回到会话页：按当前会话类型刷新呈现页，结束后回到群聊。
    func restoreFromFloating() {
        guard isActive else { return }
        // 群通话与群会议是不同页面：以会话类型的实时值为准，避免历史 presentedKind 残留。
        presentedKind = isCall ? "call" : "meeting"
        presentedFromFloating = true
        minimized = false
    }

    /// 参与者的「离开」：仅断开本地媒体，不结束服务端会话。
    func leave() async {
        guard isActive else { return }
        let target = captureReturnTarget()
        await finish()
        openReturnChatIfNeeded(target)
    }

    /// 发起者/管理员的「结束」：先结束服务端会话，成功后收掉本地页面。
    func end() async {
        guard isActive else { return }
        endingLocally = true
        defer { endingLocally = false }
        let groupId = self.groupId
        let target = captureReturnTarget()
        do {
            if isCall {
                let _: EmptyResponse = try await APIClient.shared.endGroupCall(groupId: groupId)
            } else {
                let _: EmptyResponse = try await APIClient.shared.endGroupMeeting(groupId: groupId)
            }
        } catch {
            AppState.shared.showErrorToast(error, fallback: "结束\(kindName)失败")
            return
        }
        await finish()
        openReturnChatIfNeeded(target)
    }

    func finish(refresh: Bool = true) async {
        commentTask?.cancel()
        commentTask = nil
        await controller.disconnect()

        let wasActive = isActive
        isActive = false
        minimized = false
        groupId = 0
        groupName = ""
        groupAvatar = nil
        kind = "meeting"
        isHost = false
        meeting = nil
        conversationId = 0
        presentedFromFloating = false
        miniOffset = .zero
        if wasActive, refresh {
            await AppState.shared.refreshConversations()
        }
    }

    private func startCommentPolling() {
        commentTask?.cancel()
        let groupId = self.groupId
        commentTask = Task { [weak self] in
            guard let self else { return }
            await self.controller.runCommentPolling(groupId: groupId)
        }
    }

    private func handleSessionEnded(_ notification: Notification) {
        guard isActive, !endingLocally else { return }
        let endedGroupId = notification.userInfo?["groupId"] as? Int ?? 0
        if endedGroupId > 0, endedGroupId != groupId { return }
        let endedMeetingId = notification.userInfo?["meetingId"] as? Int ?? 0
        if endedMeetingId > 0, let localId = meeting?.id, localId > 0, localId != endedMeetingId {
            return
        }
        let name = kindName
        let target = captureReturnTarget()
        Task {
            await finish()
            openReturnChatIfNeeded(target)
            AppState.shared.showToast("\(name)已结束")
        }
    }

    /// 悬浮窗（含最小化未展开）结束时记录返回群聊的目标。
    private func captureReturnTarget() -> (floating: Bool, conversationId: Int, groupId: Int) {
        (presentedFromFloating || minimized, conversationId, groupId)
    }

    private func openReturnChatIfNeeded(_ target: (floating: Bool, conversationId: Int, groupId: Int)) {
        guard target.floating else { return }
        let conversationId = target.conversationId > 0
            ? target.conversationId
            : AppState.shared.conversations.first(where: { $0.groupId == target.groupId })?.id ?? 0
        guard conversationId > 0 else { return }
        AppState.shared.pendingOpenConversationId = conversationId
    }
}
