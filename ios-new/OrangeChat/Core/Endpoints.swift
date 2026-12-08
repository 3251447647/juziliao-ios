import Foundation

/// 服务端地址统一入口：默认线上地址，可用 Info.plist 的
/// OrangeChatAPIBase / OrangeChatWSBase 覆盖（联调时改这里即可）。
///
/// 约定：
/// - 不使用强制解包的 URL 构造，任何非法配置都回退到默认地址；
/// - 默认地址本身也按「可解析」校验，解析失败时返回本地占位 URL，
///   调用方据此直接报「服务器地址不可用」，而不是崩在启动路径。
enum Endpoints {
    static let defaultAPIBase = "https://juziliao.cn/api"
    static let defaultWSBase = "wss://juziliao.cn/ws"

    static let apiBaseKey = "OrangeChatAPIBase"
    static let wsBaseKey = "OrangeChatWSBase"

    /// "https://host:port/path"：host 必须是域名或 IPv4，可带端口与路径。
    private static let httpBasePattern = try? NSRegularExpression(
        pattern: "^https?://[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*(:[0-9]{1,5})?(/[^\\s]*)?$"
    )
    private static let wsBasePattern = try? NSRegularExpression(
        pattern: "^wss?://[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*(:[0-9]{1,5})?(/[^\\s]*)?$"
    )

    /// 配置地址在首次访问时解析一次；返回 nil 表示配置非法或缺失。
    static var apiBase: URL? {
        resolvedBase(forKey: apiBaseKey, default: defaultAPIBase, ws: false)
    }

    static var wsBase: URL? {
        resolvedBase(forKey: wsBaseKey, default: defaultWSBase, ws: true)
    }

    static var isAPIConfigured: Bool { apiBase != nil }

    /// 媒体资源（/uploads/...）的站点根地址：去掉 /api 前缀、query 与 fragment。
    static var originBase: URL? {
        guard let base = apiBase,
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let path = components.path
        let trimmed: String
        if path.hasSuffix("/api") {
            trimmed = String(path.dropLast(4))
        } else if let range = path.range(of: "/api/") {
            trimmed = String(path[..<range.lowerBound])
        } else {
            trimmed = path
        }
        components.path = trimmed
        components.query = nil
        components.fragment = nil
        return components.url
    }

    // MARK: - 地址构造

    /// 拼 API 路径：base 保留自身 /api 前缀，path 首尾多余斜杠会被收敛。
    /// 相对路径统一用 `URL(string:relativeTo:)`，保留调用方已做的百分号编码。
    static func makeURL(base: URL, path: String) -> URL {
        guard !path.isEmpty else { return base }
        let baseString = base.absoluteString
        let prefix = baseString.hasSuffix("/") ? baseString : baseString + "/"
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard let prefixURL = URL(string: prefix),
              let url = URL(string: trimmed, relativeTo: prefixURL) else {
            return base
        }
        return url.absoluteURL
    }

    /// 带 path 标签的版本，便于调用点显式表达意图。
    static func apiURL(path: String, query: [String: String] = [:]) -> URL {
        apiURL(path, query: query)
    }

    static func apiURL(_ path: String, query: [String: String] = [:]) -> URL {
        let fallback = URL(fileURLWithPath: "/")
        guard let base = apiBase else {
            // 配置不可用时给出占位地址，网络层会因 scheme 非 http(s) 直接报错。
            return fallback
        }
        let url = makeURL(base: base, path: path)
        guard !query.isEmpty else { return url }
        // 手工拼 query：path 可能已经带 query，用 URLComponents 会覆盖掉。
        let encoded = query
            .filter { !$0.key.isEmpty }
            .map { key, value -> String in
                let k = percentEncodeQuery(key)
                let v = percentEncodeQuery(value)
                return "\(k)=\(v)"
            }
            .sorted()
            .joined(separator: "&")
        guard !encoded.isEmpty else { return url }
        let text = url.absoluteString
        return URL(string: text + (text.contains("?") ? "&" : "?") + encoded) ?? url
    }

    /// 媒体地址：绝对地址直接解析；`/uploads/...` 等相对路径按站点根解析，
    /// 用 `URL(string:relativeTo:)` 保留原有 query 与百分号编码（不会二次编码成 %25）。
    static func mediaURL(_ raw: String?) -> URL? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        let lower = value.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return URL(string: value)
        }
        if value.hasPrefix("//") {
            return URL(string: "https:" + value)
        }
        guard let origin = originBase else { return nil }
        let normalized = value.hasPrefix("/") ? value : "/" + value
        return URL(string: normalized, relativeTo: origin)?.absoluteURL
    }

    static func mediaURLString(_ raw: String?) -> String {
        mediaURL(raw)?.absoluteString ?? ""
    }

    /// WebSocket 地址：token 作为 query 参数；token 为空或地址非法时返回 nil（调用方停机）。
    static func wsURL(token: String) -> URL? {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let base = wsBase,
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return nil
        }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "token" }
        items.append(URLQueryItem(name: "token", value: value))
        components.queryItems = items
        return components.url
    }

    // MARK: - 路径常量

    enum Path {
        static let health = "/health"
        static let login = "/auth/login"
        static let register = "/auth/register"
        static let emailCode = "/auth/email-code"
        static let resetPassword = "/auth/reset-password"
        static let logout = "/auth/logout"
        static let refresh = "/auth/refresh"
        static let me = "/me"

        static let conversations = "/conversations"
        static let directConversation = "/conversations/direct"
        static let readAll = "/conversations/read-all"
        static let supportConversation = "/support/conversation"

        static let friends = "/friends"
        static let friendRequests = "/friends/requests"

        static let groups = "/groups"
        static let groupsMine = "/groups/mine"
        static let groupsSearch = "/groups/search"

        static let notices = "/notices"
        static let noticeCategories = "/notices/categories"
        static let noticesReadAll = "/notices/read-all"

        static let moments = "/moments"
        static let momentNotifications = "/moments/notifications"

        static let favorites = "/favorites"
        static let stickers = "/stickers"
        static let appVersion = "/app/version"
        static let wallet = "/wallet"
        static let config = "/config/public"
        static let usersSearch = "/users/search"
        static let messageSearch = "/messages/search"
        static let upload = "/upload"

        static func conversation(_ id: Int) -> String { "/conversations/\(id)" }
        static func messages(_ conversationId: Int) -> String { "/conversations/\(conversationId)/messages" }
        static func read(_ conversationId: Int) -> String { "/conversations/\(conversationId)/read" }
        static func pins(_ conversationId: Int) -> String { "/conversations/\(conversationId)/pins" }
        static func message(_ id: Int) -> String { "/messages/\(id)" }
        static func recall(_ id: Int) -> String { "/messages/\(id)/recall" }
        static func favorite(_ id: Int) -> String { "/messages/\(id)/favorite" }
        static func unfavorite(_ messageId: Int) -> String { "/favorites/\(messageId)" }
        static func friendRequestAccept(_ id: Int) -> String { "/friends/requests/\(id)/accept" }
        static func friendRequestReject(_ id: Int) -> String { "/friends/requests/\(id)/reject" }
        static func friend(_ userId: Int) -> String { "/friends/\(userId)" }
        static func group(_ id: Int) -> String { "/groups/\(id)" }
        static func groupMembers(_ id: Int) -> String { "/groups/\(id)/members" }
        static func groupMentionCandidates(_ id: Int) -> String { "/groups/\(id)/mention-candidates" }
        static func noticeRead(_ id: Int) -> String { "/notices/\(id)/read" }
        static func momentLike(_ id: Int) -> String { "/moments/\(id)/like" }
        static func momentComments(_ id: Int) -> String { "/moments/\(id)/comments" }
        static func user(_ id: Int) -> String { "/users/\(id)" }
        static func userMoments(_ id: Int) -> String { "/users/\(id)/moments" }
        static func userShare(_ id: Int) -> String { "/users/\(id)/share" }
        static func userReport(_ id: Int) -> String { "/users/\(id)/report" }
        static func groupShare(_ id: Int) -> String { "/groups/\(id)/share" }
        static func groupReport(_ id: Int) -> String { "/groups/\(id)/report" }
    }

    // MARK: - 内部

    private static func percentEncodeQuery(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// 读 Info.plist 覆盖值；空白/非法一律视作未配置，最终回退默认地址。
    private static func resolvedBase(forKey key: String, default defaultValue: String, ws: Bool) -> URL? {
        if let configured = configuredBase(forKey: key, ws: ws) {
            return configured
        }
        return validURL(defaultValue, ws: ws)
    }

    private static func configuredBase(forKey key: String, ws: Bool) -> URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        // 未替换的构建设量（$(...)）与非法字符在这里被拦下。
        guard !value.contains("$("), !value.contains(")") else { return nil }
        return validURL(value, ws: ws)
    }

    private static func validURL(_ value: String, ws: Bool) -> URL? {
        let lower = value.lowercased()
        let hasScheme = ws
            ? (lower.hasPrefix("ws://") || lower.hasPrefix("wss://"))
            : (lower.hasPrefix("http://") || lower.hasPrefix("https://"))
        guard hasScheme else { return nil }
        let pattern = ws ? wsBasePattern : httpBasePattern
        if let pattern {
            let range = NSRange(value.startIndex..<value.endIndex, in: value)
            guard pattern.firstMatch(in: value, range: range) != nil else { return nil }
        }
        guard let url = URL(string: value), let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}
