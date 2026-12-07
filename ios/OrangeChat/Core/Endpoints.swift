import Foundation

/// 服务端地址统一入口：默认线上地址，可用 Info.plist 的
/// OrangeChatAPIBase / OrangeChatWSBase 覆盖，便于联调。
enum Endpoints {
    private static let defaultAPIBase = "https://juziliao.cn/api"
    private static let defaultWSBase = "wss://juziliao.cn/ws"

    /// "https://host:port/path" 的正则：App Transport Security 要求 host 必须是可解析的字面量，
    /// 带 $(...) 构建变量（Xcode 未替换/替换失败的 Info.plist）在这里被识别为非法配置。
    private static let httpBasePattern = try? NSRegularExpression(
        pattern: "^https?://[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*(:[0-9]{1,5})?(/.*)?$"
    )
    private static let wsBasePattern = try? NSRegularExpression(
        pattern: "^wss?://[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*(:[0-9]{1,5})?(/.*)?$"
    )

    /// 兜底地址按常量字面量兜底：即使常量本身写错，也退到合法的相对 URL，绝不返回 nil。
    static var apiBase: URL {
        if let url = configuredBase(forKey: "OrangeChatAPIBase") {
            return url
        }
        if let url = URL(string: defaultAPIBase) {
            return url
        }
        return URL(fileURLWithPath: "/")
    }

    static var wsBase: URL {
        if let url = configuredBase(forKey: "OrangeChatWSBase") {
            return url
        }
        if let url = URL(string: defaultWSBase) {
            return url
        }
        return URL(fileURLWithPath: "/")
    }

    /// Info.plist 覆盖值只在联调时使用：空白/非法一律视作未配置。
    private static func configuredBase(forKey key: String) -> URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        // URL(string:) 不校验 host 合法性，含空格/括号的文本照样能构造出来，
        // 交给 URLSession 使用会直接抛 NSURLErrorUnsupportedURL；这里先按白名单过滤。
        guard isValidBase(value, scheme: key == "OrangeChatWSBase" ? "ws" : "http") else { return nil }
        return URL(string: value)
    }

    /// 合法 base 必须带 http(s)/ws(s) scheme，host 为域名或 IPv4，可选端口与路径。
    private static func isValidBase(_ value: String, scheme: String) -> Bool {
        let lowercased = value.lowercased()
        let hasScheme = scheme == "ws"
            ? (lowercased.hasPrefix("ws://") || lowercased.hasPrefix("wss://"))
            : (lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://"))
        guard hasScheme else { return false }
        let pattern = scheme == "ws" ? wsBasePattern : httpBasePattern
        guard let pattern, let url = URL(string: value), let host = url.host, !host.isEmpty else {
            // 正则不可用时退回最基础约束：不能含空白、括号等非法字符。
            return !value.contains(" ") && !value.contains("(") && !value.contains(")")
        }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return pattern.firstMatch(in: value, range: range) != nil
    }

    /// 服务端返回的相对路径直接拼到 base 后面：absolute URL 解析会丢掉 /api 前缀。
    static func makeURL(base: URL, path: String) -> URL {
        let baseString = base.absoluteString
        if path.isEmpty {
            return URL(string: baseString) ?? base
        }
        let prefix = baseString.hasSuffix("/") ? baseString : baseString + "/"
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: prefix + trimmed) ?? base.appendingPathComponent(trimmed)
    }

    static func apiURL(_ path: String, query: [String: String] = [:]) -> URL {
        let url = makeURL(base: apiBase, path: path)
        guard !query.isEmpty else { return url }
        // 用 components(url:resolvingAgainstBaseURL:false) 手工拼 query；失败时退回 path 字符串拼接。
        if var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            if let resolved = components.url {
                return resolved
            }
        }
        var text = url.absoluteString
        let encoded = query.map { key, value -> String in
            let k = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
            return "\(k)=\(v)"
        }
        .sorted()
        .joined(separator: "&")
        if !encoded.isEmpty {
            text += url.query == nil ? "?" : "&"
            text += encoded
        }
        return URL(string: text) ?? url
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
        if let url = components.url {
            return url
        }
        // 极端情况下 components 构造失败：按字符串拼接，仍失败交由调用方放弃建连。
        var base = wsBase.absoluteString
        base += base.contains("?") ? "&" : "?"
        base += "token="
        base += token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: base)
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
