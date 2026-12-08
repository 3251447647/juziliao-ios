import Foundation

/// 一通呼叫：字段对齐服务端 serializeCall。
struct CallInfo: Codable, Hashable, Identifiable {
    var id: Int = 0
    var conversationId: Int?
    var callerId: Int?
    var calleeId: Int?
    var kind: String?
    var status: String?
    var createdAt: Int64?
    var answeredAt: Int64?
    var endedAt: Int64?
    var durationSeconds: Int?

    var isVideo: Bool { (kind ?? "voice") == "video" }
    var isRinging: Bool { (status ?? "") == "ringing" }
    var isActive: Bool { (status ?? "") == "active" }

    private enum CodingKeys: String, CodingKey {
        case id, conversationId, callerId, calleeId, kind, status
        case createdAt, answeredAt, endedAt, durationSeconds
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = (try? c.decodeIfPresent(Int.self, forKey: .id)) ?? 0
        conversationId = (try? c.decodeIfPresent(Int.self, forKey: .conversationId))
        callerId = (try? c.decodeIfPresent(Int.self, forKey: .callerId))
        calleeId = (try? c.decodeIfPresent(Int.self, forKey: .calleeId))
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind))
        status = (try? c.decodeIfPresent(String.self, forKey: .status))
        createdAt = (try? c.decodeIfPresent(Int64.self, forKey: .createdAt))
        answeredAt = (try? c.decodeIfPresent(Int64.self, forKey: .answeredAt))
        endedAt = (try? c.decodeIfPresent(Int64.self, forKey: .endedAt))
        durationSeconds = (try? c.decodeIfPresent(Int.self, forKey: .durationSeconds))
    }
}

/// 发起/接听通话的响应：{call, sfu}
struct CallPayload: Decodable, Identifiable {
    var id: Int { call.id }

    var call: CallInfo
    var sfu: SfuJoin?

    private enum CodingKeys: String, CodingKey { case call, sfu }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        call = (try? c.decodeIfPresent(CallInfo.self, forKey: .call)) ?? CallInfo()
        sfu = (try? c.decodeIfPresent(SfuJoin.self, forKey: .sfu))
    }
}

/// 群会议/群通话的接入响应：{meeting, sfu}
struct MeetingPayload: Decodable {
    var meeting: ActiveMeeting
    var sfu: SfuJoin?

    private enum CodingKeys: String, CodingKey { case meeting, sfu }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        meeting = (try? c.decodeIfPresent(ActiveMeeting.self, forKey: .meeting)) ?? ActiveMeeting()
        sfu = (try? c.decodeIfPresent(SfuJoin.self, forKey: .sfu))
    }
}

/// 通话相关接口。
@MainActor
enum CallService {
    /// 发起一对一通话，kind = "voice" / "video"。
    static func start(peerId: Int, kind: String) async throws -> CallPayload {
        try await APIClient.shared.post(
            "/calls",
            body: ["peerId": peerId, "kind": kind]
        )
    }

    /// 查询通话详情（含本人 sfu token）。
    static func detail(callId: Int) async throws -> CallPayload {
        try await APIClient.shared.get("/calls/\(callId)")
    }

    static func accept(callId: Int) async throws -> CallPayload {
        try await APIClient.shared.post("/calls/\(callId)/accept")
    }

    static func reject(callId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.post("/calls/\(callId)/reject")
    }

    static func end(callId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.post("/calls/\(callId)/end")
    }

    /// 发起群通话。服务端要求 body.kind 只能是 voice / video。
    static func startGroupCall(groupId: Int, video: Bool = false) async throws -> MeetingPayload {
        try await APIClient.shared.post(
            "/groups/\(groupId)/call",
            body: ["kind": video ? "video" : "voice"]
        )
    }

    /// 发起群会议。
    static func startGroupMeeting(groupId: Int, title: String) async throws -> MeetingPayload {
        var body: [String: Any] = [:]
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { body["title"] = trimmed }
        return try await APIClient.shared.post("/groups/\(groupId)/meeting", body: body)
    }

    /// 查询正在进行的群会议（服务端按本人签发 sfu token）。
    /// 群通话没有对应的 GET 加入接口，只能由发起方通过实时事件携带的 sfu 加入。
    static func joinGroupMeeting(groupId: Int) async throws -> MeetingPayload {
        try await APIClient.shared.get("/groups/\(groupId)/meeting")
    }

    /// 结束群通话。
    static func endGroupCall(groupId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.post("/groups/\(groupId)/call/end")
    }

    /// 结束群会议。
    static func endGroupMeeting(groupId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.post("/groups/\(groupId)/meeting/end")
    }
}
