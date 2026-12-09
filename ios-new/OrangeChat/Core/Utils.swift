import Foundation
import UIKit

enum AppInfo {
    static var shortVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.0.0"
    }

    static var buildVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "0"
    }

    static var versionLine: String { "\(shortVersion) (\(buildVersion))" }

    /// 按数字段比较版本号（2.1.0 > 1.5.2），忽略后缀与非数字字符。
    static func isNewerVersion(_ candidate: String, than current: String = AppInfo.shortVersion) -> Bool {
        let lhs = versionComponents(candidate)
        let rhs = versionComponents(current)
        guard !lhs.isEmpty else { return false }
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    private static func versionComponents(_ value: String) -> [Int] {
        value
            .split(whereSeparator: { !$0.isNumber })
            .compactMap { Int($0) }
    }
}

// MARK: - 时间

enum TimeText {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd"
        return formatter
    }()

    private static let fullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let weekdayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    /// 服务端时间戳统一为毫秒。
    static func date(_ milliseconds: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000.0)
    }

    /// 完整时间：yyyy-MM-dd HH:mm（对齐 Android `TimeFmt.fullTime`）。
    static func full(_ milliseconds: Int64) -> String {
        guard milliseconds > 0 else { return "" }
        return fullFormatter.string(from: date(milliseconds))
    }

    /// 只要日期：yyyy-MM-dd（对齐 Android `TimeFmt.date`）。
    static func day(_ milliseconds: Int64) -> String {
        guard milliseconds > 0 else { return "" }
        return dateFormatter.string(from: date(milliseconds))
    }

    static func nowMillis() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }

    /// 会话列表时间：今天 HH:mm；昨天「昨天」；今年 MM-dd；更早 yyyy-MM-dd。
    static func conversation(_ milliseconds: Int64?) -> String {
        guard let milliseconds, milliseconds > 0 else { return "" }
        let date = date(milliseconds)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return timeFormatter.string(from: date) }
        if calendar.isDateInYesterday(date) { return "昨天" }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
        return sameYear ? dayFormatter.string(from: date) : dateFormatter.string(from: date)
    }

    /// 消息分隔条：今天 HH:mm；昨天「昨天 HH:mm」；本周「周X HH:mm」；更早「yyyy-MM-dd HH:mm」。
    static func messageSeparator(_ milliseconds: Int64) -> String {
        let date = date(milliseconds)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return timeFormatter.string(from: date) }
        if calendar.isDateInYesterday(date) { return "昨天 " + timeFormatter.string(from: date) }
        if calendar.component(.weekOfYear, from: date) == calendar.component(.weekOfYear, from: Date()),
           calendar.component(.year, from: date) == calendar.component(.year, from: Date()) {
            let weekday = calendar.component(.weekday, from: date)
            let index = max(0, min(6, weekday - 1))
            return weekdayNames[index] + " " + timeFormatter.string(from: date)
        }
        return fullFormatter.string(from: date)
    }

    /// 相邻消息间隔超过 5 分钟才显示时间分隔。
    static func shouldShowSeparator(current: Int64, previous: Int64?) -> Bool {
        guard let previous, previous > 0 else { return true }
        return current - previous > 5 * 60 * 1000
    }

    /// 通知 / 朋友圈时间，与会话列表一致。
    static func feed(_ milliseconds: Int64?) -> String {
        conversation(milliseconds)
    }

    /// 朋友圈的「刚刚 / x 分钟前 / x 小时前 / 昨天 / MM-dd」。
    static func relative(_ milliseconds: Int64?) -> String {
        guard let milliseconds, milliseconds > 0 else { return "" }
        let date = date(milliseconds)
        let calendar = Calendar.current
        let seconds = max(0, (nowMillis() - milliseconds) / 1000)
        if seconds < 60 { return "刚刚" }
        if seconds < 3_600 { return "\(seconds / 60)分钟前" }
        if calendar.isDateInToday(date) { return "\(seconds / 3_600)小时前" }
        if calendar.isDateInYesterday(date) { return "昨天 " + timeFormatter.string(from: date) }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
        if sameYear {
            let week = calendar.component(.weekOfYear, from: date) == calendar.component(.weekOfYear, from: Date())
            if week {
                let weekday = calendar.component(.weekday, from: date)
                return weekdayNames[max(0, min(6, weekday - 1))] + " " + timeFormatter.string(from: date)
            }
        }
        return dateFormatter.string(from: date)
    }

    /// 列表时间：今天 HH:mm / 昨天 / MM-dd（对齐 Android `TimeFmt.listTime`）。
    static func list(_ milliseconds: Int64?) -> String {
        guard let milliseconds, milliseconds > 0 else { return "" }
        let date = date(milliseconds)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return timeFormatter.string(from: date) }
        if calendar.isDateInYesterday(date) { return "昨天" }
        return dayFormatter.string(from: date)
    }

    /// 聊天时长：mm:ss。
    static func duration(_ seconds: Int) -> String {
        let value = max(0, seconds)
        return String(format: "%d:%02d", value / 60, value % 60)
    }

    /// 到期时间：已经过期返回空串。
    static func expiry(_ milliseconds: Int64?) -> String {
        guard let milliseconds, milliseconds > nowMillis() else { return "" }
        return dateFormatter.string(from: date(milliseconds))
    }
}

// MARK: - 名称

enum NameInitial {
    /// 取昵称首字母（中文转拼音），非字母归入 #。
    static func of(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "#" }
        let character = String(first)
        let latin = character.applyingTransform(.toLatin, reverse: false) ?? character
        let plain = latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
        guard let letter = plain.uppercased().first, letter.isLetter else { return "#" }
        return String(letter)
    }

    /// 头像兜底文字：中文取首字，英文取首字母大写。
    static func avatarText(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "橘" }
        return String(first).uppercased()
    }
}

// MARK: - 校验

enum Validators {
    static let accountPattern = "^[A-Za-z0-9_]{4,20}$"
    static let emailPattern = "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"

    static func account(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "请输入账号" }
        guard text.range(of: accountPattern, options: .regularExpression) != nil else {
            return "账号需为 4-20 位字母、数字或下划线"
        }
        return nil
    }

    static func password(_ value: String) -> String? {
        if value.isEmpty { return "请输入密码" }
        let count = value.count
        if count < 6 || count > 32 { return "密码需为 6-32 位" }
        return nil
    }

    static func nickname(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "请输入昵称" }
        if text.count > 20 { return "昵称最多 20 个字" }
        return nil
    }

    static func email(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "请输入邮箱" }
        guard text.range(of: emailPattern, options: .regularExpression) != nil else {
            return "邮箱格式不正确"
        }
        return nil
    }

    static func emailCode(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "请输入验证码" }
        guard text.count == 6, text.allSatisfy({ $0.isNumber }) else { return "验证码为 6 位数字" }
        return nil
    }

    static func paymentPassword(_ value: String) -> String? {
        guard value.count == 6, value.allSatisfy({ $0.isNumber }) else { return "支付密码为 6 位数字" }
        return nil
    }
}

// MARK: - 格式化

enum Formatters {
    static func coins(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func fileSize(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return String(format: "%.0f KB", kb) }
        let mb = kb / 1024
        if mb < 1024 { return String(format: "%.1f MB", mb) }
        return String(format: "%.2f GB", mb / 1024)
    }

    static func count(_ value: Int) -> String {
        if value >= 10_000 { return String(format: "%.1f 万", Double(value) / 10_000) }
        return "\(value)"
    }

    /// 消息 / 会话预览统一口径。
    static func preview(_ lastMessage: LastMessage?, isMine: Bool) -> String {
        _ = isMine
        return lastMessage?.previewText ?? "暂无消息"
    }

    static func preview(_ message: Message) -> String {
        if message.isRecalled { return "[消息已撤回]" }
        if message.isSystem { return message.content ?? "" }
        if message.isSticker { return "[表情]" }
        switch message.type {
        case "image": return "[图片]"
        case "video": return "[视频]"
        case "voice": return "[语音]"
        case "call": return "[通话]"
        case "group_notice": return "[群公告]"
        default: return message.content ?? ""
        }
    }
}

// MARK: - 媒体

enum ImageTool {
    /// 等比缩小到最长边，超过则压缩；返回 nil 表示无法解码。
    static func normalized(_ image: UIImage, maxDimension: CGFloat) -> UIImage? {
        let width = image.size.width
        let height = image.size.height
        guard width > 0, height > 0 else { return nil }
        let longest = max(width, height)
        guard longest > maxDimension else { return image }
        let scale = maxDimension / longest
        let size = CGSize(width: (width * scale).rounded(), height: (height * scale).rounded())
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func jpegData(_ image: UIImage, maxDimension: CGFloat = 1600, quality: CGFloat = 0.82) -> Data? {
        guard let normalized = normalized(image, maxDimension: maxDimension) else { return nil }
        return normalized.jpegData(compressionQuality: quality)
    }

    static func pixelSize(_ image: UIImage) -> CGSize {
        let scale = image.scale > 0 ? image.scale : 1
        return CGSize(width: image.size.width * scale, height: image.size.height * scale)
    }

    /// 临时文件：上传前落盘、或语音录制后使用。失败返回 nil，由调用方降级。
    static func saveTemp(data: Data, ext: String) -> URL? {
        let name = UUID().uuidString + "." + ext
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    static func removeTemp(path: String?) {
        guard let path, !path.isEmpty else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    static func loadLocal(path: String?) -> UIImage? {
        guard let path, !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return nil }
        return UIImage(contentsOfFile: path)
    }
}

// MARK: - 通知

extension Notification.Name {
    static let ocNewMessage = Notification.Name("oc.newMessage")
    static let ocMessageRead = Notification.Name("oc.messageRead")
    static let ocMessageRecalled = Notification.Name("oc.messageRecalled")
    static let ocMessageUpdated = Notification.Name("oc.messageUpdated")
    static let ocConversationRemoved = Notification.Name("oc.conversationRemoved")
    static let ocFriendsChanged = Notification.Name("oc.friendsChanged")
    static let ocReconnected = Notification.Name("oc.reconnected")
    static let ocWalletChanged = Notification.Name("oc.walletChanged")
    /// 通知列表变化（notice.new 推送或主动刷新），供通知页实时刷新。
    static let ocNoticesChanged = Notification.Name("oc.noticesChanged")
    static let ocTokenRefreshed = Notification.Name("oc.tokenRefreshed")
    static let ocSessionExpired = Notification.Name("oc.sessionExpired")
    /// 通话状态变化（接听/拒接/结束），聊天页据此刷新通话卡片。
    static let ocCallStateChanged = Notification.Name("oc.callStateChanged")
    /// 消息置顶/取消置顶。
    static let ocMessagePinned = Notification.Name("oc.messagePinned")
    /// 群通话/群会议被结束，需收起正在显示的通话页。
    static let ocGroupSessionEnded = Notification.Name("oc.groupSessionEnded")
    /// 朋友圈有新动态/新互动，列表页据此刷新。
    static let ocMomentsChanged = Notification.Name("oc.momentsChanged")
}

// MARK: - 日志

enum OCLog {
    /// 打印时截断超长正文，避免聊天内容刷屏。
    static func info(_ tag: String, _ message: @autoclosure () -> String) {
        #if DEBUG
        print("[OrangeChat][\(tag)] \(String(message().prefix(300)))")
        #endif
    }

    static func error(_ tag: String, _ message: @autoclosure () -> String) {
        print("[OrangeChat][\(tag)] \(String(message().prefix(300)))")
    }
}
