import SwiftUI
import UIKit

// MARK: - 号码识别

/// `GET /lookup?q=` 的返回：{user, group}，对应 Android `LookupResult`。
struct ChatLookupResponse: Decodable {
    var user: User?
    var group: GroupSummary?

    private enum CodingKeys: String, CodingKey { case user, group }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        user = try? c.decodeIfPresent(User.self, forKey: .user)
        group = try? c.decodeIfPresent(GroupSummary.self, forKey: .group)
    }
}

/// 输入框号码识别：与 Android `lookupRegex` 同口径（6–8 位纯数字）。
enum ChatNumberDetector {
    static func number(in text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (6...8).contains(value.count) else { return nil }
        guard value.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return value
    }
}

/// 输入框上方的号码选择条：加好友 / 开始聊天 / 查看（对齐 Android 号码点击后的三选一入口）。
struct ChatNumberSuggestionBar: View {
    let number: String
    let onAddFriend: () -> Void
    let onStartChat: () -> Void
    let onView: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "number.circle.fill")
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.orangeDeep)
                .frame(width: 15, height: 15)
            Spacer().frame(width: 6)
            Text("识别到号码 \(number)")
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.orangeDeep)
                .lineLimit(1)
            Spacer(minLength: 6)
            numberAction("加好友", action: onAddFriend)
            numberAction("开始聊天", action: onStartChat)
            numberAction("查看", action: onView)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(OCFont.regular(13))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭号码识别")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .background(OCTheme.orangeSoft)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private func numberAction(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(OCFont.medium(12))
                .foregroundColor(OCTheme.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 通话卡重拨

/// 通话记录卡详情 + 重拨：对齐 Android `CallCardDetailDialog`
/// （标题 18 Bold、正文「语音/视频通话 · 状态」15 Medium、说明 11、按钮「重新发起」/「关闭」）。
struct ChatCallCardSheet: View {
    let card: ChatCardPayload
    let callerName: String
    let calleeName: String
    let onRedial: () -> Void
    let onClose: () -> Void

    private var titleText: String {
        if card.kind == "meeting", !card.topic.isEmpty { return card.topic }
        if !callerName.isEmpty && !calleeName.isEmpty { return "\(callerName) → \(calleeName)" }
        return card.callLabel
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(titleText)
                .font(OCFont.bold(18))
                .foregroundColor(OCTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text("\(card.callLabel) · \(card.statusText)")
                .font(OCFont.medium(15))
                .foregroundColor(OCTheme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 16)

            Text("通话记录")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)

            HStack(spacing: 12) {
                Button(action: onClose) {
                    Text("关闭")
                        .font(OCFont.medium(15))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(OCTheme.fieldBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                Button(action: onRedial) {
                    Text("重新发起")
                        .font(OCFont.medium(15))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(OCTheme.gradient)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 22)
        }
        .padding(20)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(OCTheme.dialogScrim.ignoresSafeArea())
        .presentationDetents([.height(280)])
        .presentationDragIndicator(.hidden)
    }
}

// MARK: - 卡片原始字段

/// 从 `__juzi_card__:{...}` 里读客户端模型没暴露的字段（如 user_card.userId、call.callerName）。
enum ChatCardRaw {
    static func object(_ content: String?) -> [String: Any]? {
        guard let content, content.hasPrefix(ChatCardPayload.prefix) else { return nil }
        let body = String(content.dropFirst(ChatCardPayload.prefix.count))
        guard let data = body.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        return json
    }

    static func int(_ content: String?, _ key: String) -> Int {
        guard let object = object(content) else { return 0 }
        if let value = object[key] as? Int { return value }
        if let value = object[key] as? NSNumber { return value.intValue }
        if let value = object[key] as? String { return Int(value) ?? 0 }
        return 0
    }

    static func text(_ content: String?, _ key: String) -> String {
        guard let object = object(content) else { return "" }
        if let value = object[key] as? String {
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let value = object[key] as? NSNumber { return value.stringValue }
        return ""
    }
}
