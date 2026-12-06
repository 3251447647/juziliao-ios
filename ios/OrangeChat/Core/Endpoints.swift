import Foundation

/// 服务端地址统一入口：默认线上地址，可用 Info.plist 的
/// OrangeChatAPIBase / OrangeChatWSBase 覆盖，便于联调。
enum Endpoints {
    private static let defaultAPIBase = "https://juziliao.cn/api"
    private static let defaultWSBase = "wss://juziliao.cn/ws"

    static var apiBase: URL {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "OrangeChatAPIBase") as? String,
           let url = URL(string: raw), !raw.isEmpty {
            return url
        }
        return URL(string: defaultAPIBase)!
    }

    static var wsBase: URL {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "OrangeChatWSBase") as? String,
           let url = URL(string: raw), !raw.isEmpty {
            return url
        }
        return URL(string: defaultWSBase)!
    }

    static func apiURL(_ path: String, query: [String: String] = [:]) -> URL {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let url = apiBase.appendingPathComponent(trimmed)
        guard !query.isEmpty,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.url ?? url
    }

    static func groupMentionCandidates(groupId: Int) -> String {
        "/groups/\(groupId)/mention-candidates"
    }

    /// 群黑名单：GET 列表、POST 拉黑并移出、DELETE 移出黑名单。
    static func groupBlacklist(groupId: Int) -> String {
        "/groups/\(groupId)/blacklist"
    }

    static func groupMeeting(groupId: Int) -> String {
        "/groups/\(groupId)/meeting"
    }

    /// 群通话会话：创建（POST）与结束（POST .../end）。
    /// 加入沿用 GET /groups/:id/meeting，服务端返回群内当前任意 live 会话。
    static func groupCall(groupId: Int) -> String {
        "/groups/\(groupId)/call"
    }

    static func groupCallEnd(groupId: Int) -> String {
        "/groups/\(groupId)/call/end"
    }

    static func groupMeetingEnd(groupId: Int) -> String {
        "/groups/\(groupId)/meeting/end"
    }

    static func groupMeetingComments(groupId: Int) -> String {
        "/groups/\(groupId)/meeting/comments"
    }

    /// 会议成员管理：主持人或群主/管理员禁言、踢出。
    static func groupMeetingMute(groupId: Int) -> String {
        "/groups/\(groupId)/meeting/mute"
    }

    static func groupMeetingKick(groupId: Int) -> String {
        "/groups/\(groupId)/meeting/kick"
    }

    static let rechargeOptions = "/wallet/recharge/options"
    static let recharge = "/wallet/recharge"
    static let rechargeOrders = "/wallet/recharge/orders"

    static func rechargeOrder(_ id: Int) -> String {
        "/wallet/recharge/\(id)"
    }

    /// 转账详情、收款、退回（发送人与收款人均可退回 pending 转账）。
    static func transfer(_ id: Int) -> String {
        "/transfers/\(id)"
    }

    static func transferAccept(_ id: Int) -> String {
        "/transfers/\(id)/accept"
    }

    static func transferRefund(_ id: Int) -> String {
        "/transfers/\(id)/refund"
    }

    static func wsURL(token: String) -> URL? {
        guard var components = URLComponents(url: wsBase, resolvingAgainstBaseURL: false) else {
            return nil
        }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "token", value: token))
        components.queryItems = items
        return components.url
    }

    /// 媒体地址可能是绝对地址，也可能以 /uploads/ 开头。
    /// 相对路径用 relativeTo 解析：保留原有的百分号编码与 query，避免二次编码成 %25 导致 404。
    static func mediaURL(_ raw: String?) -> URL? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        if value.hasPrefix("http://") || value.hasPrefix("https://") {
            return URL(string: value)
        }
        if value.hasPrefix("//") {
            return URL(string: "https:" + value)
        }
        guard var origin = URLComponents(url: apiBase, resolvingAgainstBaseURL: false) else {
            return nil
        }
        origin.path = ""
        origin.query = nil
        origin.fragment = nil
        guard let base = origin.url else { return nil }
        let normalized = value.hasPrefix("/") ? value : "/" + value
        return URL(string: normalized, relativeTo: base)?.absoluteURL
    }

    static func configureURLCache() {
        URLCache.shared = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 256 * 1024 * 1024,
            diskPath: "OrangeChatURLCache"
        )
    }

    static func clearImageCache() {
        URLCache.shared.removeAllCachedResponses()
        ImageCache.shared.clear()
    }
}
