import Foundation
import SwiftUI

/// 一通正在进行中的来电：服务端 `call.incoming` 的载荷。
struct IncomingCall: Identifiable, Equatable {
    let id: Int
    let conversationId: Int
    let peerName: String
    let peerAvatar: String
    let isVideo: Bool
    let sfu: SfuJoin?

    static func == (lhs: IncomingCall, rhs: IncomingCall) -> Bool {
        lhs.id == rhs.id
    }
}

/// `GET /calls/pending`：`{calls:[{...serializeCall, fromUser}]}`。
private struct PendingCallList: Decodable {
    var calls: [PendingCall] = []

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self),
              let key = JSONKey(stringValue: "calls") else { return }
        calls = (try? c.decodeIfPresent([PendingCall].self, forKey: key)) ?? []
    }
}

private struct PendingCall: Decodable {
    var id: Int = 0
    var conversationId: Int?
    var kind: String = "voice"
    var status: String = "ringing"
    var fromUser: User?

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        func int(_ name: String) -> Int? {
            guard let key = JSONKey(stringValue: name) else { return nil }
            if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return value }
            if let value = try? c.decodeIfPresent(String.self, forKey: key) { return Int(value) }
            return nil
        }
        func text(_ name: String) -> String? {
            guard let key = JSONKey(stringValue: name) else { return nil }
            return try? c.decodeIfPresent(String.self, forKey: key)
        }
        func object<T: Decodable>(_ name: String, _ type: T.Type) -> T? {
            guard let key = JSONKey(stringValue: name) else { return nil }
            return try? c.decodeIfPresent(type, forKey: key)
        }
        id = int("id") ?? 0
        conversationId = int("conversationId")
        kind = text("kind") ?? "voice"
        status = text("status") ?? "ringing"
        fromUser = object("fromUser", User.self)
    }
}

/// 通话状态机：接收来电、接听、拒绝、超时、被对方取消。
/// 为什么要单独抽出来：来电可能在任何页面到达，必须由 App 级状态驱动全屏来电页，
/// 不能依赖聊天页是否存在。事件缺失会直接表现为「别人打电话我这边没反应」。
@MainActor
final class CallCenter: ObservableObject {
    static let shared = CallCenter()

    /// 正在响铃的来电（nil 表示无来电）。
    @Published private(set) var incoming: IncomingCall?
    /// 已接听的通话，用于挂断与计时展示。
    @Published private(set) var active: IncomingCall?
    @Published private(set) var activeSince: Date?

    private var autoDismissTask: Task<Void, Never>?

    private init() {}

    // MARK: - 事件入口

    /// 处理 `call.incoming`。
    func onIncoming(_ call: IncomingCall) {
        guard incoming?.id != call.id else { return }
        // 正在通话中：主动拒接并提示忙，避免对端白响 60 秒（服务端只挡 ringing 不挡 active）。
        if active != nil {
            Task { try? await CallService.reject(callId: call.id) }
            AppState.shared.showToast("正在通话中，已拒接新来电")
            return
        }
        incoming = call
        scheduleAutoDismiss(callId: call.id)
    }

    /// 对方取消 / 拒接 / 超时。
    func onEnded(callId: Int) {
        if incoming?.id == callId { incoming = nil }
        if active?.id == callId {
            active = nil
            activeSince = nil
        }
        autoDismissTask?.cancel()
    }

    // MARK: - 用户操作

    func accept() async {
        guard let call = incoming else { return }
        // 先等接听结果再清来电页：失败时保留提醒，避免「来电凭空消失」。
        autoDismissTask?.cancel()
        do {
            let payload = try await CallService.accept(callId: call.id)
            incoming = nil
            guard let sfu = payload.sfu, sfu.enabled else {
                AppState.shared.showToast("通话服务暂不可用")
                return
            }
            active = IncomingCall(
                id: call.id,
                conversationId: call.conversationId,
                peerName: call.peerName,
                peerAvatar: call.peerAvatar,
                isVideo: call.isVideo,
                sfu: sfu
            )
            activeSince = Date()
        } catch {
            incoming = nil
            let message = (error as? APIClientError)?.message ?? "接听失败"
            AppState.shared.showToast(message)
            analytics("接听失败：\(message)")
        }
    }

    func reject() async {
        guard let call = incoming else { return }
        incoming = nil
        autoDismissTask?.cancel()
        try? await CallService.reject(callId: call.id)
    }

    func hangUp() async {
        guard let call = active ?? incoming else { return }
        incoming = nil
        active = nil
        activeSince = nil
        autoDismissTask?.cancel()
        try? await CallService.end(callId: call.id)
    }

    /// 冷启动或回到前台时补拉未接来电：来电事件可能是在 App 未运行时到达的。
    /// 服务端返回 `{calls:[{...serializeCall, fromUser}]}`。
    func refreshPending() async {
        guard active == nil else { return }
        do {
            let response: PendingCallList = try await APIClient.shared.get("/calls/pending")
            guard let first = response.calls.first(where: { $0.status == "ringing" && $0.id > 0 }) else { return }
            guard incoming?.id != first.id else { return }
            onIncoming(IncomingCall(
                id: first.id,
                conversationId: first.conversationId ?? 0,
                peerName: first.fromUser?.displayName ?? "来电",
                peerAvatar: first.fromUser?.avatar ?? "",
                isVideo: first.kind == "video",
                sfu: nil
            ))
        } catch {
            // 补拉失败不提示：用户随时会收到实时事件。
        }
    }

    /// 回到前台时拉一次「进行中的通话」：进程被挂起期间可能已接听或对方已挂断，
    /// 不补拉会出现一边显示通话中、另一边早已结束的不一致。
    func refreshActive() async {
        do {
            let response: PendingCallList = try await APIClient.shared.get("/calls/active")
            let live = response.calls.filter { $0.status == "ringing" || $0.status == "active" }
            if active != nil, live.isEmpty {
                // 服务端已无这通电话：本地收起通话页。
                active = nil
                activeSince = nil
                return
            }
            // 反向：进程被杀后重开，服务端还在通话中而本地没页面，需重建（含新签的 sfu token）。
            guard active == nil, let live1 = live.first else { return }
            guard let detail = try? await CallService.detail(callId: live1.id),
                  let sfu = detail.sfu, sfu.enabled else { return }
            active = IncomingCall(
                id: live1.id,
                conversationId: live1.conversationId ?? 0,
                peerName: live1.fromUser?.displayName ?? "通话中",
                peerAvatar: live1.fromUser?.avatar ?? "",
                isVideo: live1.kind == "video",
                sfu: sfu
            )
            activeSince = Date()
        } catch {
            // 忽略：网络异常时保留本地状态，避免误切断通话。
        }
    }

    // MARK: - 内部

    /// 退出登录 / 切换账号时清空：避免上一个账号的来电或通话页残留。
    func reset() async {
        autoDismissTask?.cancel()
        if let call = active ?? incoming {
            try? await CallService.end(callId: call.id)
        }
        incoming = nil
        active = nil
        activeSince = nil
    }

    /// 服务端响铃超时约 60 秒；这里留一点余量做兜底，避免界面永久停留在来电页。
    private func scheduleAutoDismiss(callId: Int) {
        autoDismissTask?.cancel()
        autoDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 75_000_000_000)
            guard !Task.isCancelled else { return }
            if self?.incoming?.id == callId {
                self?.incoming = nil
            }
        }
    }

    private func analytics(_ text: String) {
        CrashReporter.mark(text)
    }
}