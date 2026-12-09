import SwiftUI
import Foundation

// MARK: - 数据

/// `GET /groups/:id/mention-candidates` 的成员项（对齐 Android `GroupMentionMember`）。
struct ChatMentionMember: Decodable, Identifiable, Hashable {
    var id: Int = 0
    var nickname: String = ""
    var avatar: String = ""
    var orangeId: String = ""
    var prettyId: Bool = false
    var vipLevel: Int = 0
    var role: String = "member"
    var groupNickname: String = ""

    var displayName: String {
        let group = groupNickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !group.isEmpty { return group }
        let name = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        let number = orangeId.trimmingCharacters(in: .whitespacesAndNewlines)
        return number.isEmpty ? "群成员" : number
    }

    var roleLabel: String {
        switch role {
        case "owner": return "群主"
        case "admin": return "管理员"
        default: return ""
        }
    }
}

struct ChatMentionCandidatesResponse: Decodable {
    var restricted: Bool = false
    var members: [ChatMentionMember] = []

    private enum CodingKeys: String, CodingKey { case restricted, members }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        restricted = (try? c.decodeIfPresent(Bool.self, forKey: .restricted)) ?? false
        members = (try? c.decodeIfPresent([ChatMentionMember].self, forKey: .members)) ?? []
    }
}

// MARK: - 输入框 @ 面板

/// 对齐 Android `MentionPanel`：搜索行 12/8（放大镜 16 + 6 间距 + 34 高搜索框），
/// 0.5 分割线，成员信息保护提示 11sp，列表最高 210（@全体成员行 + 成员行 14/8）。
struct ChatMentionPanel: View {
    let members: [ChatMentionMember]
    let loading: Bool
    let restricted: Bool
    let showAll: Bool
    @Binding var search: String
    let onMentionAll: () -> Void
    let onSelect: (ChatMentionMember) -> Void

    private var filteredMembers: [ChatMentionMember] {
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return members }
        return members.filter {
            $0.nickname.localizedCaseInsensitiveContains(keyword)
                || $0.groupNickname.localizedCaseInsensitiveContains(keyword)
        }
    }

    private var showMentionAllRow: Bool {
        guard showAll else { return false }
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if keyword.isEmpty { return true }
        return "全体成员".localizedCaseInsensitiveContains(keyword)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Image(systemName: "magnifyingglass")
                    .font(OCFont.regular(16))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 16, height: 16)
                Spacer().frame(width: 6)
                ZStack(alignment: .leading) {
                    if search.isEmpty {
                        Text("搜索昵称或群昵称")
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    TextField("", text: $search)
                        .font(OCFont.regular(13))
                        .foregroundColor(OCTheme.text)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)

            if restricted {
                Text("群成员信息保护中，仅显示群主与管理员")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            }

            ScrollView {
                LazyVStack(spacing: 0) {
                    if showMentionAllRow {
                        mentionAllRow
                    }
                    ForEach(filteredMembers) { member in
                        memberRow(member)
                    }
                    if loading {
                        Text("加载中…")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    } else if filteredMembers.isEmpty && !showMentionAllRow {
                        Text("没有匹配的成员")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                    }
                }
            }
            .frame(maxHeight: 210)
        }
        .background(OCTheme.card)
    }

    private var mentionAllRow: some View {
        Button(action: onMentionAll) {
            HStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: "person.3.fill")
                        .font(OCFont.regular(18))
                        .foregroundColor(OCTheme.orange)
                }
                .frame(width: 32, height: 32)
                Spacer().frame(width: 8)
                Text("@全体成员")
                    .font(OCFont.medium(14))
                    .foregroundColor(OCTheme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("所有人")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func memberRow(_ member: ChatMentionMember) -> some View {
        Button {
            onSelect(member)
        } label: {
            HStack(spacing: 0) {
                OCAvatar(
                    url: member.avatar,
                    size: 32,
                    corner: 16,
                    name: member.displayName
                )
                Spacer().frame(width: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(member.displayName)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !member.groupNickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       member.groupNickname != member.nickname,
                       !member.nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(member.nickname)
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !member.roleLabel.isEmpty {
                    Text(member.roleLabel)
                        .font(OCFont.medium(10))
                        .foregroundColor(member.role == "owner" ? OCTheme.orange : OCTheme.groupPretty)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            member.role == "owner"
                                ? OCTheme.orangeSoft
                                : OCTheme.groupPretty.opacity(0.08)
                        )
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 消息内 @ 高亮

/// 对齐 Android `buildRichText` 的 mentionRegex：@ 后 1–24 个非空白/标点字符。
enum ChatMentionDecorator {
    private static let pattern = "(?<![\\w@])@[^\\s@，。,.!！?？:：;；\"'“”‘’()（）\\[\\]【】<>《》]{1,24}"

    /// 正则编译开销不小，而它会在每条消息的每次重绘里被调用，必须只编译一次。
    private static let regex = try? NSRegularExpression(pattern: pattern)

    /// 把文本中的 @昵称 标成蓝色（自己气泡用 `OCTheme.mentionOnMine`，对方浅色 0x2F6FED / 深色 0x7FB0FF）。
    static func attributed(_ text: String, isMine: Bool) -> AttributedString {
        var output = AttributedString(text)
        guard text.contains("@") else { return output }
        guard let regex else { return output }
        let ns = text as NSString
        let mentionColor = isMine
            ? OCTheme.mentionOnMine
            : OCTheme.dynamic(light: 0x2F6FED, dark: 0x7FB0FF)
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            guard let range = Range(match.range, in: text),
                  let attributedRange = Range(range, in: output) else { continue }
            output[attributedRange].foregroundColor = mentionColor
        }
        return output
    }

    /// 消息是否 @ 了我（含 @全体成员 / @所有人）。
    static func mentionsMe(_ text: String, myName: String) -> Bool {
        let name = myName.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("@全体成员") || text.contains("@所有人") { return true }
        guard !name.isEmpty else { return false }
        return text.contains("@" + name)
    }
}

/// 输入框里的 @ 查询片段：`(^|\s)@([^@\s]*)$`，返回 @ 起点（nil 表示未激活）。
enum ChatMentionQuery {
    /// 每次按键都会调用，正则只编译一次。
    private static let regex = try? NSRegularExpression(pattern: "(^|\\s)@([^@\\s]*)$")

    static func trailingMentionRange(in text: String) -> Range<String.Index>? {
        guard text.contains("@") else { return nil }
        guard let regex else { return nil }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, range: full) else { return nil }
        let atRange = match.range
        let at = atRange.location + atRange.length - 1
        guard at >= 0, at < ns.length else { return nil }
        // NSRange -> String.Index（text 与 ns 的 UTF-16 偏移一致）
        guard let start = Range(NSRange(location: at, length: ns.length - at), in: text)?.lowerBound else {
            return nil
        }
        return start..<text.endIndex
    }

    static func keyword(in text: String) -> String {
        guard let range = trailingMentionRange(in: text) else { return "" }
        return String(text[range]).replacingOccurrences(of: "@", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 把光标前的 @查询 片段替换成 `@昵称 `（无 @ 时在末尾追加）。
    static func inserting(name rawName: String, into text: String) -> String {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "@", with: "")
        guard !name.isEmpty else { return text }
        if let range = trailingMentionRange(in: text) {
            return String(text[text.startIndex..<range.lowerBound]) + "@\(name) " + String(text[range.upperBound...])
        }
        let separator = (text.isEmpty || text.last?.isWhitespace == true) ? "" : " "
        return text + separator + "@\(name) "
    }
}
