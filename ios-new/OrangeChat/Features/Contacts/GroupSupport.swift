import SwiftUI
import PhotosUI
import UIKit

// MARK: - 接口路径

/// 群聊 / 通讯录分组的接口路径集中在这里，字段以服务端 groups.js、contact-groups.js 为准。
enum GroupAPI {
    static let search = "/groups/search"
    static let contactGroups = "/contact-groups"
    static let groups = "/groups"

    static func group(_ id: Int) -> String { "/groups/\(id)" }
    static func preview(_ id: Int) -> String { "/groups/\(id)/preview" }
    static func members(_ id: Int) -> String { "/groups/\(id)/members" }
    static func member(_ groupId: Int, _ userId: Int) -> String {
        "/groups/\(groupId)/members/\(userId)"
    }
    static func mute(_ groupId: Int, _ userId: Int) -> String {
        member(groupId, userId) + "/mute"
    }
    static func admin(_ groupId: Int, _ userId: Int) -> String {
        member(groupId, userId) + "/admin"
    }
    static func nickname(_ groupId: Int, _ userId: Int) -> String {
        member(groupId, userId) + "/nickname"
    }
    static func join(_ id: Int) -> String { "/groups/\(id)/join" }
    static func joinRequests(_ id: Int) -> String { "/groups/\(id)/join-requests" }
    /// 入群邀请（被邀请人处理）：服务端 groups.js 的 /group-invitations 系列。
    static let groupInvitations = "/group-invitations"
    static func groupInvitation(_ id: Int, _ action: String) -> String {
        "/group-invitations/\(id)/\(action)"
    }
    static func joinRequest(_ groupId: Int, _ requestId: Int, _ action: String) -> String {
        "/groups/\(groupId)/join-requests/\(requestId)/\(action)"
    }
    static func blacklist(_ id: Int) -> String { "/groups/\(id)/blacklist" }
    static func blacklistUser(_ groupId: Int, _ userId: Int) -> String {
        "/groups/\(groupId)/blacklist/\(userId)"
    }
    static func transfer(_ id: Int) -> String { "/groups/\(id)/transfer" }
    static func leave(_ id: Int) -> String { "/groups/\(id)/leave" }
    static func contactGroup(_ id: Int) -> String { "/contact-groups/\(id)" }
    static func contactGroupMembers(_ id: Int) -> String { "/contact-groups/\(id)/members" }
}

// MARK: - 事件

extension Notification.Name {
    /// 群资料 / 成员 / 公告发生变化，携带 groupId。
    static let ocGroupDataChanged = Notification.Name("oc.group.data.changed")
    /// 已退出或被移出 / 解散，携带 groupId。
    static let ocGroupLeft = Notification.Name("oc.group.left")
}

enum GroupEvents {
    static func changed(_ groupId: Int) {
        NotificationCenter.default.post(
            name: .ocGroupDataChanged,
            object: nil,
            userInfo: ["groupId": groupId]
        )
    }

    static func left(_ groupId: Int) {
        NotificationCenter.default.post(
            name: .ocGroupLeft,
            object: nil,
            userInfo: ["groupId": groupId]
        )
    }

    static func groupId(from note: Notification) -> Int {
        (note.userInfo?["groupId"] as? Int) ?? 0
    }
}

// MARK: - 兼容解码工具

private enum GroupJSON {
    static func key(_ name: String) -> JSONKey? {
        JSONKey(stringValue: name)
    }

    static func string(_ c: KeyedDecodingContainer<JSONKey>, _ name: String) -> String? {
        guard let k = key(name) else { return nil }
        return try? c.decodeIfPresent(String.self, forKey: k)
    }

    static func int(_ c: KeyedDecodingContainer<JSONKey>, _ name: String) -> Int? {
        guard let k = key(name) else { return nil }
        if let value = try? c.decodeIfPresent(Int.self, forKey: k) { return value }
        if let value = try? c.decodeIfPresent(Double.self, forKey: k) { return Int(value) }
        if let value = try? c.decodeIfPresent(String.self, forKey: k) { return Int(value) }
        return nil
    }

    static func int64(_ c: KeyedDecodingContainer<JSONKey>, _ name: String) -> Int64? {
        guard let k = key(name) else { return nil }
        if let value = try? c.decodeIfPresent(Int64.self, forKey: k) { return value }
        if let value = try? c.decodeIfPresent(Int.self, forKey: k) { return Int64(value) }
        if let value = try? c.decodeIfPresent(Double.self, forKey: k) { return Int64(value) }
        if let value = try? c.decodeIfPresent(String.self, forKey: k) { return Int64(value) }
        return nil
    }

    static func bool(_ c: KeyedDecodingContainer<JSONKey>, _ name: String) -> Bool? {
        guard let k = key(name) else { return nil }
        if let value = try? c.decodeIfPresent(Bool.self, forKey: k) { return value }
        if let value = try? c.decodeIfPresent(Int.self, forKey: k) { return value != 0 }
        return nil
    }

    static func object<T: Decodable>(
        _ c: KeyedDecodingContainer<JSONKey>,
        _ name: String,
        _ type: T.Type
    ) -> T? {
        guard let k = key(name) else { return nil }
        return try? c.decodeIfPresent(type, forKey: k)
    }

    static func array<T: Decodable>(
        _ c: KeyedDecodingContainer<JSONKey>,
        _ name: String,
        _ type: T.Type
    ) -> [T] {
        guard let k = key(name) else { return [] }
        return (try? c.decodeIfPresent([T].self, forKey: k)) ?? []
    }
}

// MARK: - 群申请

struct GroupJoinRequest: Decodable, Identifiable {
    var id: Int = 0
    var groupId: Int = 0
    var userId: Int = 0
    var user: User?
    var message: String = ""
    var status: String = "pending"
    var createdAt: Int64 = 0
    var handledAt: Int64?
    var handledBy: Int?

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        id = GroupJSON.int(c, "id") ?? 0
        groupId = GroupJSON.int(c, "groupId") ?? 0
        userId = GroupJSON.int(c, "userId") ?? 0
        user = GroupJSON.object(c, "user", User.self)
        message = GroupJSON.string(c, "message") ?? ""
        status = GroupJSON.string(c, "status") ?? "pending"
        createdAt = GroupJSON.int64(c, "createdAt") ?? 0
        handledAt = GroupJSON.int64(c, "handledAt")
        handledBy = GroupJSON.int(c, "handledBy")
    }

    var isPending: Bool {
        status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "pending"
    }

    var displayName: String {
        user?.displayName ?? "群成员"
    }
}

// MARK: - 群邀请（被邀请人处理）

/// GET /group-invitations 的单项：{id, group:{id,name,avatar}, inviter:{id,nickname,avatar}, message, createdAt, status}。
struct GroupInvitation: Decodable, Identifiable {
    var id: Int = 0
    var group: GroupInvitationGroup = GroupInvitationGroup()
    var inviter: GroupInvitationUser = GroupInvitationUser()
    var message: String = ""
    var createdAt: Int64 = 0
    var status: String = "pending"

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        id = GroupJSON.int(c, "id") ?? 0
        group = GroupJSON.object(c, "group", GroupInvitationGroup.self) ?? GroupInvitationGroup()
        inviter = GroupJSON.object(c, "inviter", GroupInvitationUser.self) ?? GroupInvitationUser()
        message = GroupJSON.string(c, "message") ?? ""
        createdAt = GroupJSON.int64(c, "createdAt") ?? 0
        status = GroupJSON.string(c, "status") ?? "pending"
    }
}

struct GroupInvitationGroup: Decodable {
    var id: Int = 0
    var name: String = ""
    var avatar: String?

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        id = GroupJSON.int(c, "id") ?? 0
        name = GroupJSON.string(c, "name") ?? ""
        avatar = GroupJSON.string(c, "avatar")
    }
}

struct GroupInvitationUser: Decodable {
    var id: Int = 0
    var nickname: String = ""
    var avatar: String?

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        id = GroupJSON.int(c, "id") ?? 0
        nickname = GroupJSON.string(c, "nickname") ?? ""
        avatar = GroupJSON.string(c, "avatar")
    }
}

struct GroupInvitationListResponse: Decodable {
    var invitations: [GroupInvitation] = []

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        invitations = GroupJSON.array(c, "invitations", GroupInvitation.self)
    }
}

/// POST /groups/:id/members 的返回：只发出邀请，被邀请人同意后才入群。
struct AddMembersResult: Decodable {
    struct Invited: Decodable {
        var userId: Int = 0
        var nickname: String = ""
        init() {}
        init(from decoder: Decoder) throws {
            guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
            userId = GroupJSON.int(c, "userId") ?? 0
            nickname = GroupJSON.string(c, "nickname") ?? ""
        }
    }

    struct Skipped: Decodable {
        var userId: Int = 0
        var nickname: String = ""
        var reason: String = ""
        init() {}
        init(from decoder: Decoder) throws {
            guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
            userId = GroupJSON.int(c, "userId") ?? 0
            nickname = GroupJSON.string(c, "nickname") ?? ""
            reason = GroupJSON.string(c, "reason") ?? ""
        }
    }

    var invited: [Invited] = []
    var skipped: [Skipped] = []

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        invited = GroupJSON.array(c, "invited", Invited.self)
        skipped = GroupJSON.array(c, "skipped", Skipped.self)
    }
}

// MARK: - 群黑名单

struct GroupBlacklistEntry: Decodable, Identifiable {
    var userId: Int = 0
    var nickname: String = ""
    var avatar: String?
    var vipLevel: Int = 0
    var prettyId: Bool = false
    var orangeId: String = ""
    var reason: String = ""
    var createdAt: Int64 = 0
    var operatorName: String = ""

    var id: Int { userId }

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        userId = GroupJSON.int(c, "userId") ?? 0
        nickname = GroupJSON.string(c, "nickname") ?? ""
        avatar = GroupJSON.string(c, "avatar")
        vipLevel = GroupJSON.int(c, "vipLevel") ?? 0
        prettyId = GroupJSON.bool(c, "prettyId") ?? false
        orangeId = GroupJSON.string(c, "orangeId") ?? ""
        reason = GroupJSON.string(c, "reason") ?? ""
        createdAt = GroupJSON.int64(c, "createdAt") ?? 0
        operatorName = GroupJSON.string(c, "operatorName") ?? ""
    }

    var displayName: String {
        let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "群成员" : value
    }
}

// MARK: - 通讯录分组

struct ContactGroup: Decodable, Identifiable {
    var id: Int = 0
    var name: String = ""
    var sortOrder: Int = 0
    var createdAt: Int64 = 0
    var memberIds: [Int] = []

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        id = GroupJSON.int(c, "id") ?? 0
        name = GroupJSON.string(c, "name") ?? ""
        sortOrder = GroupJSON.int(c, "sortOrder") ?? 0
        createdAt = GroupJSON.int64(c, "createdAt") ?? 0
        memberIds = GroupJSON.array(c, "memberIds", Int.self)
    }

    var displayName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未命名分组" : value
    }
}

// MARK: - 群搜索 / 预览

struct GroupSearchItem: Decodable, Identifiable {
    var id: Int = 0
    var name: String = ""
    var avatar: String?
    var prettyId: String = ""
    var groupNo: String = ""
    var notice: String = ""
    var groupType: String = "normal"
    var memberCount: Int = 0
    var isMember: Bool = false
    var requestPending: Bool = false
    var joinApproval: Bool = true
    var banned: Bool = false
    var banReason: String = ""
    var memberLimitExceeded: Bool = false
    var ownerVipExpired: Bool = false
    var effectiveMemberLimit: Int = 0

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        id = GroupJSON.int(c, "id") ?? 0
        name = GroupJSON.string(c, "name") ?? ""
        avatar = GroupJSON.string(c, "avatar")
        prettyId = GroupJSON.string(c, "prettyId") ?? ""
        groupNo = GroupJSON.string(c, "groupNo") ?? ""
        notice = GroupJSON.string(c, "notice") ?? ""
        groupType = GroupJSON.string(c, "groupType") ?? "normal"
        memberCount = GroupJSON.int(c, "memberCount") ?? 0
        isMember = GroupJSON.bool(c, "isMember") ?? false
        requestPending = GroupJSON.bool(c, "requestPending") ?? false
        joinApproval = GroupJSON.bool(c, "joinApproval") ?? true
        banned = GroupJSON.bool(c, "banned") ?? false
        banReason = GroupJSON.string(c, "banReason") ?? ""
        memberLimitExceeded = GroupJSON.bool(c, "memberLimitExceeded") ?? false
        ownerVipExpired = GroupJSON.bool(c, "ownerVipExpired") ?? false
        effectiveMemberLimit = GroupJSON.int(c, "effectiveMemberLimit") ?? 0
    }

    var displayName: String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "群聊" : value
    }

    var displayNo: String {
        let pretty = prettyId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pretty.isEmpty { return pretty }
        return groupNo.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var limitReached: Bool { memberLimitExceeded || ownerVipExpired }
}

struct GroupPreviewResponse: Decodable {
    var group: Group = Group()
    var banned: Bool = false
    var banReason: String = ""
    var ownerVipExpired: Bool = false
    var memberLimitExceeded: Bool = false
    var effectiveMemberLimit: Int = 0
    var memberCount: Int = 0

    init() {}

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: JSONKey.self) else { return }
        group = GroupJSON.object(c, "group", Group.self) ?? Group()
        banned = GroupJSON.bool(c, "banned") ?? false
        banReason = GroupJSON.string(c, "banReason") ?? ""
        ownerVipExpired = GroupJSON.bool(c, "ownerVipExpired") ?? false
        memberLimitExceeded = GroupJSON.bool(c, "memberLimitExceeded") ?? false
        effectiveMemberLimit = GroupJSON.int(c, "effectiveMemberLimit") ?? 0
        memberCount = GroupJSON.int(c, "memberCount") ?? 0
    }

    var limitReached: Bool { memberLimitExceeded || ownerVipExpired }

    /// 申请页展示的成员上限：优先 preview 的 effectiveMemberLimit，否则回落到群字段。
    var displayLimit: Int {
        effectiveMemberLimit > 0 ? effectiveMemberLimit : group.effectiveMemberLimitValue
    }
}

// MARK: - 响应包装

struct GroupJoinRequestListResponse: Decodable {
    var requests: [GroupJoinRequest] = []
    var group: Group?

    private enum CodingKeys: String, CodingKey { case requests, group }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        requests = (try? c.decodeIfPresent([GroupJoinRequest].self, forKey: .requests)) ?? []
        group = try? c.decodeIfPresent(Group.self, forKey: .group)
    }
}

struct GroupJoinRequestResponse: Decodable {
    var request: GroupJoinRequest?

    private enum CodingKeys: String, CodingKey { case request }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        request = try? c.decodeIfPresent(GroupJoinRequest.self, forKey: .request)
    }
}

struct GroupBlacklistListResponse: Decodable {
    var users: [GroupBlacklistEntry] = []

    private enum CodingKeys: String, CodingKey { case users }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        users = (try? c.decodeIfPresent([GroupBlacklistEntry].self, forKey: .users)) ?? []
    }
}

struct GroupBlacklistResponse: Decodable {
    var user: GroupBlacklistEntry?

    private enum CodingKeys: String, CodingKey { case user }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        user = try? c.decodeIfPresent(GroupBlacklistEntry.self, forKey: .user)
    }
}

struct GroupMemberResponse: Decodable {
    var member: GroupMember?

    private enum CodingKeys: String, CodingKey { case member }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        member = try? c.decodeIfPresent(GroupMember.self, forKey: .member)
    }
}

struct GroupUpdateResponse: Decodable {
    var group: Group?

    private enum CodingKeys: String, CodingKey { case group }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        group = try? c.decodeIfPresent(Group.self, forKey: .group)
    }
}

struct GroupJoinResponse: Decodable {
    var group: Group?
    var conversation: Conversation?

    private enum CodingKeys: String, CodingKey { case group, conversation }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        group = try? c.decodeIfPresent(Group.self, forKey: .group)
        conversation = try? c.decodeIfPresent(Conversation.self, forKey: .conversation)
    }
}

struct GroupSearchResponse: Decodable {
    var groups: [GroupSearchItem] = []

    private enum CodingKeys: String, CodingKey { case groups }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        groups = (try? c.decodeIfPresent([GroupSearchItem].self, forKey: .groups)) ?? []
    }
}

struct ContactGroupListResponse: Decodable {
    var groups: [ContactGroup] = []

    private enum CodingKeys: String, CodingKey { case groups }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        groups = (try? c.decodeIfPresent([ContactGroup].self, forKey: .groups)) ?? []
    }
}

struct ContactGroupResponse: Decodable {
    var group: ContactGroup?

    private enum CodingKeys: String, CodingKey { case group }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        group = try? c.decodeIfPresent(ContactGroup.self, forKey: .group)
    }
}

// MARK: - 接口封装

enum GroupService {
    static func detail(_ groupId: Int) async throws -> GroupDetailResponse {
        try await APIClient.shared.get(GroupAPI.group(groupId))
    }

    static func preview(_ groupId: Int, groupNo: String = "") async throws -> GroupPreviewResponse {
        let trimmed = groupNo.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return try await APIClient.shared.get(GroupAPI.preview(groupId))
        }
        return try await APIClient.shared.get(GroupAPI.preview(groupId), query: ["no": trimmed])
    }

    static func create(
        name: String,
        avatar: String,
        memberIds: [Int],
        description: String = "",
        groupType: String = ""
    ) async throws -> GroupCreateResponse {
        var body: APIClient.JSONBody = ["name": name, "memberIds": memberIds]
        if !avatar.isEmpty { body["avatar"] = avatar }
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { body["description"] = text }
        if !groupType.isEmpty { body["groupType"] = groupType }
        return try await APIClient.shared.post(GroupAPI.groups, body: body)
    }

    static func myGroups() async throws -> [GroupSummary] {
        let response: GroupListResponse = try await APIClient.shared.get(Endpoints.Path.groupsMine)
        return response.groups
    }

    static func update(_ groupId: Int, body: APIClient.JSONBody) async throws -> Group {
        let response: GroupUpdateResponse = try await APIClient.shared.patch(
            GroupAPI.group(groupId),
            body: body
        )
        guard let group = response.group else {
            throw APIClientError.decoding("群资料解析失败")
        }
        return group
    }

    static func addMembers(_ groupId: Int, userIds: [Int]) async throws -> AddMembersResult {
        try await APIClient.shared.post(
            GroupAPI.members(groupId),
            body: ["userIds": userIds]
        )
    }

    static func groupInvitations() async throws -> [GroupInvitation] {
        let response: GroupInvitationListResponse = try await APIClient.shared.get(
            GroupAPI.groupInvitations
        )
        return response.invitations
    }

    static func acceptGroupInvitation(_ invitationId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.post(
            GroupAPI.groupInvitation(invitationId, "accept")
        )
    }

    static func rejectGroupInvitation(_ invitationId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.post(
            GroupAPI.groupInvitation(invitationId, "reject")
        )
    }

    static func removeMember(_ groupId: Int, userId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.delete(
            GroupAPI.member(groupId, userId)
        )
    }

    static func muteMember(_ groupId: Int, userId: Int, minutes: Int) async throws -> GroupMember {
        let response: GroupMemberResponse = try await APIClient.shared.post(
            GroupAPI.mute(groupId, userId),
            body: ["durationMinutes": minutes]
        )
        guard let member = response.member else {
            throw APIClientError.decoding("成员信息解析失败")
        }
        return member
    }

    static func setAdmin(_ groupId: Int, userId: Int, isAdmin: Bool) async throws -> GroupMember {
        let response: GroupMemberResponse = try await APIClient.shared.post(
            GroupAPI.admin(groupId, userId),
            body: ["isAdmin": isAdmin]
        )
        guard let member = response.member else {
            throw APIClientError.decoding("成员信息解析失败")
        }
        return member
    }

    static func setNickname(_ groupId: Int, userId: Int, nickname: String) async throws -> GroupMember {
        let response: GroupMemberResponse = try await APIClient.shared.patch(
            GroupAPI.nickname(groupId, userId),
            body: ["groupNickname": nickname]
        )
        guard let member = response.member else {
            throw APIClientError.decoding("成员信息解析失败")
        }
        return member
    }

    static func join(_ groupId: Int) async throws -> GroupJoinResponse {
        try await APIClient.shared.post(GroupAPI.join(groupId))
    }

    static func requestJoin(_ groupId: Int, message: String) async throws -> GroupJoinRequest {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        var body: APIClient.JSONBody = [:]
        if !text.isEmpty { body["message"] = text }
        let response: GroupJoinRequestResponse = try await APIClient.shared.post(
            GroupAPI.joinRequests(groupId),
            body: body
        )
        guard let request = response.request else {
            throw APIClientError.decoding("进群申请解析失败")
        }
        return request
    }

    static func joinRequests(_ groupId: Int) async throws -> [GroupJoinRequest] {
        let response: GroupJoinRequestListResponse = try await APIClient.shared.get(
            GroupAPI.joinRequests(groupId)
        )
        return response.requests
    }

    static func approveJoinRequest(_ groupId: Int, requestId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.post(
            GroupAPI.joinRequest(groupId, requestId, "approve")
        )
    }

    static func rejectJoinRequest(_ groupId: Int, requestId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.post(
            GroupAPI.joinRequest(groupId, requestId, "reject")
        )
    }

    static func blacklist(_ groupId: Int) async throws -> [GroupBlacklistEntry] {
        let response: GroupBlacklistListResponse = try await APIClient.shared.get(
            GroupAPI.blacklist(groupId)
        )
        return response.users
    }

    @discardableResult
    static func addToBlacklist(
        _ groupId: Int,
        userId: Int,
        reason: String
    ) async throws -> GroupBlacklistEntry? {
        let text = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        var body: APIClient.JSONBody = ["userId": userId]
        if !text.isEmpty { body["reason"] = text }
        let response: GroupBlacklistResponse = try await APIClient.shared.post(
            GroupAPI.blacklist(groupId),
            body: body
        )
        return response.user
    }

    static func removeFromBlacklist(_ groupId: Int, userId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.delete(
            GroupAPI.blacklistUser(groupId, userId)
        )
    }

    static func transferOwner(_ groupId: Int, userId: Int) async throws -> Group {
        let response: GroupUpdateResponse = try await APIClient.shared.post(
            GroupAPI.transfer(groupId),
            body: ["userId": userId]
        )
        guard let group = response.group else {
            throw APIClientError.decoding("群资料解析失败")
        }
        return group
    }

    static func leave(_ groupId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.post(GroupAPI.leave(groupId))
    }

    static func disband(_ groupId: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.delete(GroupAPI.group(groupId))
    }

    static func search(_ keyword: String) async throws -> [GroupSearchItem] {
        let response: GroupSearchResponse = try await APIClient.shared.get(
            GroupAPI.search,
            query: ["q": keyword]
        )
        return response.groups
    }

    static func contactGroups() async throws -> [ContactGroup] {
        let response: ContactGroupListResponse = try await APIClient.shared.get(GroupAPI.contactGroups)
        return response.groups
    }

    static func createContactGroup(name: String) async throws -> ContactGroup {
        let response: ContactGroupResponse = try await APIClient.shared.post(
            GroupAPI.contactGroups,
            body: ["name": name]
        )
        guard let group = response.group else {
            throw APIClientError.decoding("分组解析失败")
        }
        return group
    }

    static func renameContactGroup(id: Int, name: String) async throws -> ContactGroup {
        let response: ContactGroupResponse = try await APIClient.shared.patch(
            GroupAPI.contactGroup(id),
            body: ["name": name]
        )
        guard let group = response.group else {
            throw APIClientError.decoding("分组解析失败")
        }
        return group
    }

    static func deleteContactGroup(id: Int) async throws {
        let _: EmptyResponse = try await APIClient.shared.delete(GroupAPI.contactGroup(id))
    }

    static func setContactGroupMembers(id: Int, userIds: [Int]) async throws -> ContactGroup {
        let response: ContactGroupResponse = try await APIClient.shared.put(
            GroupAPI.contactGroupMembers(id),
            body: ["userIds": userIds]
        )
        guard let group = response.group else {
            throw APIClientError.decoding("分组解析失败")
        }
        return group
    }
}

// MARK: - 角色 / 权限

enum GroupAccess {
    static func isOwner(_ detail: GroupDetailResponse?, meId: Int) -> Bool {
        guard let detail else { return false }
        if detail.roleKey == "owner" { return true }
        return (detail.group.ownerId ?? 0) == meId && meId > 0
    }

    static func isManager(_ detail: GroupDetailResponse?, meId: Int) -> Bool {
        if isOwner(detail, meId: meId) { return true }
        return detail?.roleKey == "admin"
    }

    static func isManager(_ group: Group?, meId: Int) -> Bool {
        guard let group else { return false }
        return (group.ownerId ?? 0) == meId && meId > 0
    }
}

// MARK: - 时间格式

enum GroupDateText {
    private static let fullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func full(_ milliseconds: Int64?) -> String {
        guard let milliseconds, milliseconds > 0 else { return "" }
        return fullFormatter.string(from: TimeText.date(milliseconds))
    }

    static func day(_ milliseconds: Int64?) -> String {
        guard let milliseconds, milliseconds > 0 else { return "" }
        return dayFormatter.string(from: TimeText.date(milliseconds))
    }
}

// MARK: - 小组件

/// 群主 / 管理员角色标签（对齐 Android `RoleBadge`：圆角 6、9sp 粗体）。
struct GroupRoleTag: View {
    let title: String
    var color: Color = OCTheme.primary

    var body: some View {
        Text(title)
            .font(OCFont.bold(9))
            .foregroundColor(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// 群公告摘要（列表 / 资料页共用）。
enum GroupText {
    static func noticeSummary(_ text: String?, imageCount: Int) -> String {
        let value = (text ?? "").replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { return value }
        return imageCount > 0 ? "共 \(imageCount) 张图片" : "未设置"
    }

    static func memberCount(_ value: Int) -> String {
        "\(max(0, value)) 人"
    }
}

/// 群头像选择 + 上传（建群、编辑群资料共用）。
struct GroupAvatarField: View {
    @EnvironmentObject private var app: AppState
    @Binding var avatarURL: String?
    @Binding var uploading: Bool
    var name: String
    var size: CGFloat = 84
    var enabled: Bool = true

    @State private var pickedItem: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 10) {
            PhotosPicker(selection: $pickedItem, matching: .images) {
                ZStack(alignment: .bottomTrailing) {
                    OCAvatar(
                        url: avatarURL,
                        size: size,
                        corner: size * 0.28,
                        name: name,
                        isGroup: true
                    )
                    ZStack {
                        Circle().fill(enabled ? OCTheme.primary : OCTheme.tertiaryText)
                            .frame(width: 26, height: 26)
                        if uploading {
                            ProgressView().scaleEffect(0.6).tint(.white)
                        } else {
                            Image(systemName: "camera.fill")
                                .font(OCFont.semibold(12))
                                .foregroundColor(.white)
                        }
                    }
                    .overlay(Circle().stroke(OCTheme.card, lineWidth: 2))
                }
            }
            .buttonStyle(.plain)
            .disabled(!enabled || uploading)

            Text(uploading ? "头像上传中…" : (enabled ? "点击更换群头像" : "仅群主可修改群头像"))
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .onChange(of: pickedItem) { _ in
            upload()
        }
    }

    private func upload() {
        guard enabled, let item = pickedItem else {
            pickedItem = nil
            return
        }
        uploading = true
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let normalized = ImageTool.normalized(image, maxDimension: 800) {
                do {
                    avatarURL = try await APIClient.shared.uploadImage(normalized)
                } catch {
                    app.showToast(OCPageError.text(of: error))
                }
            } else {
                app.showToast("读取图片失败")
            }
            pickedItem = nil
            uploading = false
        }
    }
}
