import Foundation
import UIKit
import CoreImage
import SwiftUI

extension Notification.Name {
    static let ocNewMessage = Notification.Name("oc.newMessage")
    static let ocMessageRead = Notification.Name("oc.messageRead")
    static let ocMomentsChanged = Notification.Name("oc.momentsChanged")
    static let ocConversationRemoved = Notification.Name("oc.conversationRemoved")
    static let ocFriendsChanged = Notification.Name("oc.friendsChanged")
    static let ocGroupChanged = Notification.Name("oc.groupChanged")
    static let ocMomentLike = Notification.Name("oc.momentLike")
    static let ocMomentComment = Notification.Name("oc.momentComment")
    static let ocMomentNotificationsChanged = Notification.Name("oc.momentNotificationsChanged")
    static let ocReconnected = Notification.Name("oc.reconnected")
    static let ocMessageRecalled = Notification.Name("oc.messageRecalled")
    static let ocMessageUpdated = Notification.Name("oc.messageUpdated")
    static let ocMessagePinned = Notification.Name("oc.messagePinned")
    static let ocWalletChanged = Notification.Name("oc.walletChanged")
    static let ocTokenRefreshed = Notification.Name("oc.tokenRefreshed")
    static let ocGroupMemberMuted = Notification.Name("oc.groupMemberMuted")
    static let ocGroupMemberUpdated = Notification.Name("oc.groupMemberUpdated")
    static let ocGroupJoinRequestsChanged = Notification.Name("oc.groupJoinRequestsChanged")
    static let ocCallFinished = Notification.Name("oc.callFinished")
    static let ocGroupCallStarted = Notification.Name("oc.groupCallStarted")
    static let ocGroupSessionEnded = Notification.Name("oc.groupSessionEnded")
    static let ocOpenConversation = Notification.Name("oc.openConversation")
}

enum AppInfo {
    static var shortVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.5.2"
    }

    static var buildVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "11"
    }

    static var versionLine: String {
        "\(shortVersion) (\(buildVersion))"
    }

    /// 按数字段比较版本号（2.1.0 > 1.5.2），忽略后缀与本地化字符。
    static func isNewerVersion(_ candidate: String, than current: String = AppInfo.shortVersion) -> Bool {
        let lhs = versionComponents(candidate)
        let rhs = versionComponents(current)
        guard !lhs.isEmpty else { return false }
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    private static func versionComponents(_ value: String) -> [Int] {
        value
            .split(whereSeparator: { !$0.isNumber })
            .map { Int($0) ?? 0 }
    }
}

/// 全局轻量触觉反馈（iOS 16 可用，不使用 iOS 17 的 sensoryFeedback）。
enum OCHaptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        run {
            let generator = UIImpactFeedbackGenerator(style: style)
            generator.prepare()
            generator.impactOccurred()
        }
    }

    static func selection() {
        run {
            let generator = UISelectionFeedbackGenerator()
            generator.prepare()
            generator.selectionChanged()
        }
    }

    static func success() {
        notification(.success)
    }

    static func warning() {
        notification(.warning)
    }

    static func error() {
        notification(.error)
    }

    private static func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        run {
            let generator = UINotificationFeedbackGenerator()
            generator.prepare()
            generator.notificationOccurred(type)
        }
    }

    private static func run(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}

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

    private static let weekdayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]

    static func date(_ milliseconds: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000.0)
    }

    /// 会话列表时间：今天 HH:mm；昨天「昨天」；更早 MM-dd。
    static func conversation(_ milliseconds: Int64?) -> String {
        guard let milliseconds, milliseconds > 0 else { return "" }
        let date = date(milliseconds)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return timeFormatter.string(from: date)
        }
        if calendar.isDateInYesterday(date) {
            return "昨天"
        }
        return dayFormatter.string(from: date)
    }

    /// 消息时间分隔：超过 5 分钟才显示。
    static func messageSeparator(_ milliseconds: Int64) -> String {
        let date = date(milliseconds)
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return timeFormatter.string(from: date)
        }
        if calendar.isDateInYesterday(date) {
            return "昨天 " + timeFormatter.string(from: date)
        }
        if calendar.component(.weekOfYear, from: date) == calendar.component(.weekOfYear, from: Date()) {
            let weekday = calendar.component(.weekday, from: date)
            let index = max(0, min(6, weekday - 1))
            return weekdayNames[index] + " " + timeFormatter.string(from: date)
        }
        return fullFormatter.string(from: date)
    }

    static func shouldShowSeparator(_ current: ChatMessage, previous: ChatMessage?) -> Bool {
        guard let previous else { return true }
        return current.createdAt - previous.createdAt > 5 * 60 * 1000
    }

    /// 通知/朋友圈时间：与会话列表保持一致。
    static func feed(_ milliseconds: Int64?) -> String {
        conversation(milliseconds)
    }
}

enum NameInitial {
    /// 取昵称首字母（中文转拼音），非字母归入 #。
    static func of(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "#" }
        let character = String(first)
        let latin = character.applyingTransform(.toLatin, reverse: false) ?? character
        let plain = latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
        guard let firstLetter = plain.uppercased().first else { return "#" }
        let value = String(firstLetter)
        if value >= "A" && value <= "Z" {
            return value
        }
        return "#"
    }

    static let indexLetters: [String] = {
        var letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { String($0) }
        letters.append("#")
        return letters
    }()
}

enum InputCheck {
    static func account(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "请输入账号" }
        let pattern = "^[A-Za-z0-9_]{4,20}$"
        if text.range(of: pattern, options: .regularExpression) == nil {
            return "账号需为 4-20 位字母、数字或下划线"
        }
        return nil
    }

    static func password(_ value: String) -> String? {
        if value.isEmpty { return "请输入密码" }
        if value.count < 6 || value.count > 32 {
            return "密码需为 6-32 位"
        }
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
        let pattern = "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"
        if text.range(of: pattern, options: .regularExpression) == nil {
            return "请输入正确的邮箱地址"
        }
        if text.count > 120 { return "邮箱地址过长" }
        return nil
    }

    static func emailCode(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "请输入验证码" }
        if text.range(of: "^[0-9]{6}$", options: .regularExpression) == nil {
            return "验证码为 6 位数字"
        }
        return nil
    }

    static func paymentPassword(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return "请输入支付密码" }
        if text.range(of: "^[0-9]{6}$", options: .regularExpression) == nil {
            return "支付密码需为 6 位数字"
        }
        return nil
    }
}

enum Format {
    static func fileSize(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB]
        return formatter.string(fromByteCount: max(0, bytes))
    }

    /// 首页群聊标题不再拼接成员数。
    static func groupTitle(_ conversation: Conversation) -> String {
        conversation.title
    }

    static func messageBody(_ lastMessage: LastMessage?) -> String {
        guard let lastMessage else { return "" }
        if lastMessage.isRecalled { return "撤回了一条消息" }
        if let content = lastMessage.content, let card = ChatCard.parse(content) {
            let preview = card.previewText
            if !preview.isEmpty { return preview }
        }
        switch lastMessage.type {
        case "image":
            let raw = (lastMessage.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if lastMessage.isSticker || raw == "[表情]" { return "[表情]" }
            return "[图片]"
        case "video":
            return "[视频]"
        case "voice":
            return "[语音]"
        case "group_notice":
            return "[群公告]"
        case "call":
            return "[通话]"
        case "system":
            let content = lastMessage.content ?? ""
            return content.isEmpty ? "系统消息" : content
        default:
            return lastMessage.content ?? ""
        }
    }

    static func messagePreview(_ lastMessage: LastMessage?, isMine: Bool) -> String {
        guard lastMessage != nil else { return "" }
        return (isMine ? "我：" : "") + messageBody(lastMessage)
    }

    /// 首页最后一条消息：群聊显示「发送者昵称：内容」，自己显示「我：内容」。
    /// 返回（前缀、前缀是否 VIP 金色、正文）。
    static func conversationPreviewParts(
        _ conversation: Conversation,
        currentUserId: Int
    ) -> (prefix: String, prefixVip: Bool, body: String) {
        guard let last = conversation.lastMessage else {
            return ("", false, "暂无消息")
        }
        let senderId = last.senderId ?? 0
        let senderName = (last.senderName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if last.isRecalled {
            if senderId == currentUserId {
                return ("", false, "你撤回了一条消息")
            }
            let name = senderName.isEmpty ? "对方" : senderName
            return ("", false, "\(name)撤回了一条消息")
        }

        if last.type == "system" {
            let body = (last.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return ("", false, body.isEmpty ? "系统消息" : body)
        }

        let rawBody = messageBody(last)
        let trimmedContent = (last.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let directRedPacket = !conversation.isGroup
            && !trimmedContent.isEmpty
            && ChatCard.parse(trimmedContent)?.isRedPacket == true
        let body = directRedPacket ? "[红包]" : (rawBody.isEmpty ? "暂无消息" : rawBody)
        if conversation.isGroup {
            if senderId == currentUserId {
                return ("我：", false, body)
            }
            let name = senderName.isEmpty ? "群成员" : senderName
            return ("\(name)：", (last.senderVipLevel ?? 0) > 0, body)
        }
        if senderId == currentUserId {
            return ("我：", false, body)
        }
        return ("", false, body)
    }

    static func messagePreview(_ message: ChatMessage) -> String {
        if message.isRecalled { return "撤回了一条消息" }
        if let card = message.card {
            let preview = card.previewText
            if !preview.isEmpty { return preview }
        }
        switch message.type {
        case "image":
            if message.isSticker { return "[表情]" }
            let raw = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return raw == "[表情]" ? "[表情]" : "[图片]"
        case "video": return "[视频]"
        case "voice": return "[语音]"
        case "system": return message.content
        default: return message.content
        }
    }

    static func coins(_ value: Int) -> String {
        let number = NumberFormatter()
        number.numberStyle = .decimal
        return number.string(from: NSNumber(value: max(0, value))) ?? "\(value)"
    }
}

// MARK: - 文本中的 URL / 号码识别

enum TextLinkifier {
    /// 支持 http(s)、www. 以及不带协议头的常见域名（如 juziliao.cn、chat.example.com/path）。
    private static let urlPattern = #"(?i)(?<![@A-Za-z0-9_./-])(?:(?:https?://)[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]+|(?:(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+(?:com|cn|net|org|io|me|app|xyz|top|vip|cc|co|info|biz|tv|site|online|shop|club|live|link|pro|fun|space|website|tech|store|art|dev|ai|im|chat|cloud|mobi|name|so|ws)(?::[0-9]{1,5})?(?:/[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]*)?))(?![@A-Za-z0-9-])"#
    private static let idPattern = #"(?<![0-9A-Za-z@])(\d{6,8})(?![0-9A-Za-z@])"#
    private static let phonePattern = #"(?<![0-9A-Za-z@])(\+?[0-9]{7,15})(?![0-9A-Za-z@])"#
    static let phoneScheme = "oc-phone"
    static let lookupScheme = "oc-lookup"

    /// 将文本转为带链接的富文本：URL 打开浏览器；6–8 位数字先走 /lookup；
    /// 7–15 位号码作为兜底拨号入口。
    static func attributed(_ text: String, isMine: Bool) -> AttributedString {
        let baseColor: Color = isMine ? .white : OCTheme.text
        let linkColor: Color = isMine ? .white : OCTheme.primary
        var output = AttributedString()
        guard !text.isEmpty else { return output }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        var targets: [(range: NSRange, url: URL, isPhone: Bool, isLookup: Bool)] = []

        if let regex = try? NSRegularExpression(pattern: urlPattern) {
            for match in regex.matches(in: text, options: [], range: fullRange) {
                var range = match.range
                var raw = nsText.substring(with: range)
                while let last = raw.last, ".,;:!?)]}".contains(last) {
                    raw.removeLast()
                    range.length -= 1
                }
                guard !raw.isEmpty else { continue }
                let value = raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://")
                    ? raw
                    : "https://\(raw)"
                if let url = URL(string: value) {
                    targets.append((range, url, false, false))
                }
            }
        }

        if let regex = try? NSRegularExpression(pattern: idPattern) {
            for match in regex.matches(in: text, options: [], range: fullRange) {
                let range = match.range
                let overlaps = targets.contains { NSIntersectionRange($0.range, range).length > 0 }
                if overlaps { continue }
                let digits = nsText.substring(with: range)
                if let url = URL(string: "\(lookupScheme):\(digits)") {
                    targets.append((range, url, false, true))
                }
            }
        }

        if let regex = try? NSRegularExpression(pattern: phonePattern) {
            for match in regex.matches(in: text, options: [], range: fullRange) {
                let range = match.range
                let overlaps = targets.contains { NSIntersectionRange($0.range, range).length > 0 }
                if overlaps { continue }
                let digits = nsText.substring(with: range)
                if let url = URL(string: "\(phoneScheme):\(digits)") {
                    targets.append((range, url, true, false))
                }
            }
        }

        targets.sort { $0.range.location < $1.range.location }

        var cursor = 0
        for target in targets {
            if target.range.location > cursor {
                let plain = NSRange(location: cursor, length: target.range.location - cursor)
                var piece = AttributedString(nsText.substring(with: plain))
                piece.foregroundColor = baseColor
                output.append(piece)
            }
            var piece = AttributedString(nsText.substring(with: target.range))
            piece.foregroundColor = linkColor
            piece.link = target.url
            output.append(piece)
            cursor = target.range.location + target.range.length
        }

        if cursor < nsText.length {
            let rest = NSRange(location: cursor, length: nsText.length - cursor)
            var piece = AttributedString(nsText.substring(with: rest))
            piece.foregroundColor = baseColor
            output.append(piece)
        }

        return output
    }

    static func phoneNumber(from url: URL) -> String? {
        schemeValue(from: url, scheme: phoneScheme)
    }

    static func lookupNumber(from url: URL) -> String? {
        schemeValue(from: url, scheme: lookupScheme)
    }

    private static func schemeValue(from url: URL, scheme: String) -> String? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let raw = url.absoluteString
        let prefix = "\(scheme):"
        guard raw.lowercased().hasPrefix(prefix) else { return nil }
        let value = String(raw.dropFirst(prefix.count))
        guard !value.isEmpty else { return nil }
        return value.removingPercentEncoding ?? value
    }
}

enum ImageUtil {
    static func normalized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let width = image.size.width
        let height = image.size.height
        guard width > 0, height > 0 else { return image }
        let scale = min(1, maxDimension / max(width, height))
        let target = CGSize(width: floor(width * scale), height: floor(height * scale))
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    static func jpegData(_ image: UIImage, maxDimension: CGFloat, quality: CGFloat = 0.82) -> Data? {
        let resized = normalized(image, maxDimension: maxDimension)
        return resized.jpegData(compressionQuality: quality)
    }

    static func saveTemp(data: Data, ext: String) -> URL? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("oc-\(UUID().uuidString).\(ext)")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func removeTemp(path: String?) {
        guard let path, !path.isEmpty else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    static func loadLocal(path: String?) -> UIImage? {
        guard let path, !path.isEmpty else { return nil }
        return UIImage(contentsOfFile: path)
    }
}

enum QRCodeGenerator {
    static func image(text: String, size: CGFloat) -> UIImage? {
        guard let data = text.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(transformed, from: transformed.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
