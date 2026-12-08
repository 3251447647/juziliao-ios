import Foundation
import SwiftUI

/// 服务端把红包/转账/礼物/名片等业务卡片编码成：
/// `__juzi_card__:{"kind":"...",...}` 的 text 消息。
/// iOS Core 暂无 ChatCard 模型，这里按 Android ChatCard 字段做本地解析。
struct ChatCardPayload {
    static let prefix = "__juzi_card__:"

    let kind: String
    let title: String
    let amount: String
    let note: String
    let greeting: String
    let giftName: String
    let name: String
    let nickname: String
    let status: String
    let packetKind: String
    let scope: String
    let toName: String
    let topic: String
    let callType: String
    let noticeText: String
    let groupName: String
    let groupNo: String
    let orangeId: String
    let avatar: String
    let redPacketId: Int
    let transferId: Int
    let giftOrderId: Int
    let groupId: Int
    let toUserId: Int
    let fromUserId: Int
    let memberCount: Int

    static func isCardContent(_ content: String?) -> Bool {
        (content ?? "").hasPrefix(prefix)
    }

    static func parse(_ content: String?) -> ChatCardPayload? {
        guard let content, content.hasPrefix(prefix) else { return nil }
        let body = String(content.dropFirst(prefix.count))
        guard let data = body.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let kind = (text(object["kind"]) ?? text(object["cardType"]) ?? text(object["type"]) ?? "").lowercased()
        guard !kind.isEmpty else { return nil }
        return ChatCardPayload(
            kind: kind,
            title: text(object["title"]) ?? "",
            amount: numberText(object["amount"]) ?? numberText(object["coins"]) ?? "",
            note: text(object["note"]) ?? "",
            greeting: text(object["greeting"]) ?? "",
            giftName: text(object["giftName"]) ?? "",
            name: text(object["name"]) ?? text(object["nickname"]) ?? "",
            nickname: text(object["nickname"]) ?? "",
            status: text(object["status"]) ?? "",
            packetKind: text(object["packetKind"]) ?? text(object["kind"]) ?? "",
            scope: text(object["scope"]) ?? "",
            toName: text(object["toName"]) ?? text(object["receiverName"]) ?? "",
            topic: text(object["topic"]) ?? text(object["title"]) ?? "",
            callType: text(object["callType"]) ?? text(object["mediaType"]) ?? "",
            noticeText: text(object["text"]) ?? text(object["notice"]) ?? text(object["content"]) ?? "",
            groupName: text(object["groupName"]) ?? text(object["name"]) ?? "",
            groupNo: text(object["groupNo"]) ?? "",
            orangeId: text(object["orangeId"]) ?? "",
            avatar: text(object["avatar"]) ?? "",
            redPacketId: intValue(object["redPacketId"]) ?? 0,
            transferId: intValue(object["transferId"]) ?? 0,
            giftOrderId: intValue(object["giftOrderId"]) ?? 0,
            groupId: intValue(object["groupId"]) ?? 0,
            toUserId: intValue(object["toUserId"]) ?? 0,
            fromUserId: intValue(object["fromUserId"]) ?? 0,
            memberCount: intValue(object["memberCount"]) ?? 0
        )
    }

    var previewText: String {
        switch kind {
        case "red_packet":
            if scope.lowercased() == "direct" { return "[红包]" }
            switch packetKind.lowercased() {
            case "exclusive": return "[专属红包]"
            case "average": return "[平均红包]"
            case "lucky": return "[拼手气红包]"
            default: return "[红包]"
            }
        case "transfer":
            return amount.isEmpty ? "[转账]" : "[转账] \(amount) 橘子币"
        case "gift":
            return "[礼物] 送你一份小小的礼物"
        case "user_card":
            let value = name.isEmpty ? nickname : name
            return value.isEmpty ? "[个人名片]" : "[个人名片] \(value)"
        case "group_card":
            let value = groupName.isEmpty ? name : groupName
            return value.isEmpty ? "[群名片]" : "[群名片] \(value)"
        case "call":
            return "[\(callLabel)] \(statusText)"
        case "meeting":
            return topic.isEmpty ? "[群会议]" : "[群会议] \(topic)"
        case "group_notice":
            return noticeText.isEmpty ? "[群公告]" : "[群公告] \(noticeText)"
        default:
            return "[卡片消息]"
        }
    }

    var displayTitle: String {
        switch kind {
        case "red_packet":
            if scope.lowercased() == "direct" { return "红包" }
            switch packetKind.lowercased() {
            case "exclusive": return "专属红包"
            case "average": return "平均红包"
            case "lucky": return "拼手气红包"
            default: return "红包"
            }
        case "transfer": return "转账"
        case "gift": return "礼物"
        case "user_card": return "个人名片"
        case "group_card": return "群名片"
        case "call": return "通话"
        case "meeting": return "群会议"
        case "group_notice": return "群公告"
        default: return "卡片消息"
        }
    }

    var statusText: String {
        switch status.lowercased() {
        case "pending": return "待收款"
        case "active": return "可领取"
        case "finished": return "已领完"
        case "expired": return "已过期"
        case "accepted": return "已收款"
        case "refunded": return "已退回"
        case "rejected": return "已拒绝"
        case "missed": return "未接听"
        case "ended": return "已结束"
        default: return status.isEmpty ? "查看详情" : status
        }
    }

    var callLabel: String {
        let value = callType.lowercased()
        if value == "video" { return "视频通话" }
        if value == "voice" || value == "audio" { return "语音通话" }
        return "通话"
    }

    var displayName: String {
        if !name.isEmpty { return name }
        return nickname
    }

    var assetName: String? {
        switch kind {
        case "red_packet": return "CardRedPacket"
        case "transfer": return "CardTransfer"
        case "gift": return "CardGift"
        default: return nil
        }
    }

    var bubbleHeight: CGFloat {
        kind == "transfer" ? 142 : 116
    }

    private static func text(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func numberText(_ value: Any?) -> String? {
        guard let value, !(value is NSNull) else { return nil }
        if let number = value as? NSNumber { return ChatCardFormat.coin(number.doubleValue) }
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }
}

struct ChatCardTarget: Identifiable {
    let id: Int
    let card: ChatCardPayload
}

enum ChatCardFormat {
    static func coin(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let lower = -9_000_000_000_000_000_000.0
        let upper = 9_000_000_000_000_000_000.0
        guard value >= lower, value <= upper else { return "0" }
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.2f", value)
    }

    static func time(_ milliseconds: Int64) -> String {
        guard milliseconds > 0 else { return "—" }
        return TimeText.messageSeparator(milliseconds)
    }
}

// MARK: - 卡片气泡

struct ChatCardBubble: View {
    let card: ChatCardPayload
    let isMine: Bool
    let onTap: () -> Void

    /// 个人名片 / 群名片是白底资料卡（Android UserCardBubble/GroupCardBubble：宽 236、内边距自带）。
    private var isProfileCard: Bool { card.kind == "user_card" || card.kind == "group_card" }

    var body: some View {
        Button(action: onTap) {
            ZStack {
                if isProfileCard {
                    cardContent
                } else {
                    cardBackground
                    cardContent
                }
            }
            .frame(width: isProfileCard ? 236 : 206, height: isProfileCard ? nil : card.bubbleHeight)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(
                        isProfileCard ? OCTheme.cardBorder : Color.white.opacity(0.16),
                        lineWidth: isProfileCard ? 0.6 : 0.5
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.previewText)
    }

    @ViewBuilder
    private var cardBackground: some View {
        if let asset = card.assetName {
            Image(asset)
                .resizable()
                .scaledToFill()
                .frame(width: 206, height: card.bubbleHeight)
                .clipped()
                .overlay(
                    LinearGradient(
                        colors: [Color.black.opacity(0.02), Color.black.opacity(0.20)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        } else {
            LinearGradient(
                colors: [OCTheme.primary, OCTheme.accent],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch card.kind {
        case "red_packet": redPacketContent
        case "transfer": transferContent
        case "gift": giftContent
        case "user_card":
            profileCard(
                name: card.displayName,
                subtitle: card.orangeId,
                pretty: card.kind == "user_card",
                size: 48,
                corner: 24,
                label: "个人名片"
            )
        case "group_card":
            profileCard(
                name: card.groupName.isEmpty ? card.name : card.groupName,
                subtitle: card.groupNo,
                pretty: false,
                size: 56,
                corner: 16,
                label: "群名片"
            )
        case "call": callContent
        case "meeting": meetingContent
        case "group_notice": noticeContent
        default: genericContent
        }
    }

    private var redPacketContent: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                cardIcon("gift.fill", size: 38)
                Text(card.displayTitle)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(card.greeting.isEmpty ? "恭喜发财，大吉大利" : card.greeting)
                .font(.system(size: 10))
                .foregroundColor(Color.white.opacity(0.86))
                .lineLimit(2)
            Spacer(minLength: 0)
            Text(card.statusText)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.20))
                .clipShape(Capsule())
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var transferContent: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                cardIcon("arrow.left.arrow.right", size: 28)
                Text(transferTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 2)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(card.amount.isEmpty ? "0" : card.amount)
                    .font(.system(size: 28, weight: .heavy))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text("橘子币")
                    .font(.system(size: 9.5))
                    .foregroundColor(Color.white.opacity(0.85))
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Text(card.note.isEmpty ? "橘子币转账" : card.note)
                    .font(.system(size: 9.5))
                    .foregroundColor(Color.white.opacity(0.82))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(card.statusText)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.20))
                    .clipShape(Capsule())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var transferTitle: String {
        let value = card.toName.isEmpty ? "对方" : card.toName
        return isMine ? "转账给 \(value)" : "来自对方的转账"
    }

    private var giftContent: some View {
        VStack(spacing: 7) {
            cardIcon("gift.fill", size: 34)
            Text("礼物")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
            Text("送你一份小小的礼物")
                .font(.system(size: 10))
                .foregroundColor(Color.white.opacity(0.88))
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 对齐 Android `UserCardBubble` / `GroupCardBubble`：
    /// 白底卡 236 宽、圆角 16、0.6 描边、内边距 10/11，左侧头像 + 昵称/号码 + 右侧紫标与箭头。
    private func profileCard(
        name: String,
        subtitle: String,
        pretty: Bool,
        size: CGFloat,
        corner: CGFloat,
        label: String
    ) -> some View {
        HStack(spacing: 0) {
            OCAvatar(
                url: card.avatar,
                size: size,
                corner: corner,
                name: name,
                isGroup: label == "群名片"
            )
            Spacer().frame(width: 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(name.isEmpty ? "橘子聊用户" : name)
                    .font(OCFont.semibold(15))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                Spacer().frame(height: 6)
                if pretty && !subtitle.isEmpty {
                    OCCompactPrettyBadge(number: subtitle, showNumber: true)
                } else if !subtitle.isEmpty {
                    Text(label == "个人名片" ? "橘子号 \(subtitle)" : "群号 \(subtitle)")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer().frame(width: 6)
            VStack(alignment: .trailing, spacing: 6) {
                Text(label)
                    .font(OCFont.medium(10))
                    .foregroundColor(OCTheme.groupPretty)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(OCTheme.groupPretty.opacity(0.08))
                    .clipShape(Capsule())
                Image(systemName: "chevron.right")
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 24, height: 24)
                    .background(OCTheme.background)
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OCTheme.card)
    }

    private func profileContent(icon: String, label: String, name: String) -> some View {
        HStack(spacing: 10) {
            cardIcon(icon, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 10))
                    .foregroundColor(Color.white.opacity(0.78))
                Text(name.isEmpty ? "橘子聊用户" : name)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    private var callContent: some View {
        HStack(spacing: 10) {
            cardIcon("phone.fill", size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(card.callLabel)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                Text(card.statusText)
                    .font(.system(size: 10))
                    .foregroundColor(Color.white.opacity(0.82))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    private var meetingContent: some View {
        HStack(spacing: 10) {
            cardIcon("video.fill", size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text("群会议")
                    .font(.system(size: 10))
                    .foregroundColor(Color.white.opacity(0.78))
                Text(card.topic.isEmpty ? "群会议" : card.topic)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    private var noticeContent: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                cardIcon("megaphone.fill", size: 28)
                Text("群公告")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Spacer(minLength: 0)
            }
            Text(card.noticeText.isEmpty ? "查看群公告" : card.noticeText)
                .font(.system(size: 10.5))
                .foregroundColor(Color.white.opacity(0.86))
                .lineLimit(3)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var genericContent: some View {
        HStack(spacing: 9) {
            cardIcon("rectangle.on.rectangle", size: 34)
            Text(card.previewText)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(12)
    }

    private func cardIcon(_ name: String, size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: size, height: size)
            .background(Color.white.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.30, style: .continuous))
    }
}

// MARK: - 卡片详情

@MainActor
struct ChatCardDetailSheet: View {
    let card: ChatCardPayload

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var app: AppState
    @State private var loading = false
    @State private var errorText: String?
    @State private var redPacket: RedPacketDetail?
    @State private var transfer: TransferDetail?
    @State private var acted = false
    @State private var claimedBefore = false
    @State private var claimAmount = 0
    @State private var actionBusy = false
    @State private var actionError: String?

    /// 我的用户 id：决定转账卡片是「收款」还是「退回」，以及是否可领红包。
    var myUserId: Int = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                if loading {
                    OCLoadingView(text: "加载详情…")
                } else if let errorText {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                } else {
                    detailContent
                    actionArea
                }
                Button {
                    dismiss()
                } label: {
                    Text("关闭")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(OCTheme.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(OCTheme.primarySoft)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(20)
        }
        .background(OCTheme.background)
        .presentationDetents([.medium, .large])
        .task { await load() }
        .toolbar(.hidden, for: .tabBar)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: headerIcon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 46, height: 46)
                .background(OCTheme.primary)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(card.displayTitle)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text(card.previewText)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 30, height: 30)
                    .background(OCTheme.fieldBackground)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private var headerIcon: String {
        switch card.kind {
        case "red_packet", "gift": return "gift.fill"
        case "transfer": return "arrow.left.arrow.right"
        case "user_card": return "person.crop.circle"
        case "group_card": return "person.3.fill"
        case "call": return "phone.fill"
        case "meeting": return "video.fill"
        case "group_notice": return "megaphone.fill"
        default: return "rectangle.on.rectangle"
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if card.kind == "red_packet", let redPacket {
            redPacketContent(redPacket)
        } else if card.kind == "transfer", let transfer {
            transferContent(transfer)
        } else {
            payloadContent
        }
    }

    private func redPacketContent(_ detail: RedPacketDetail) -> some View {
        VStack(spacing: 0) {
            ChatCardInfoRow(title: "发送者", value: detail.senderName.isEmpty ? "橘子用户" : detail.senderName)
            ChatCardInfoRow(title: "类型", value: card.displayTitle)
            ChatCardInfoRow(title: "状态", value: statusText(detail.status))
            ChatCardInfoRow(
                title: "金额",
                value: detail.amountHidden ? "领取后可见" : "\(ChatCardFormat.coin(detail.amount)) 橘子币"
            )
            ChatCardInfoRow(title: "剩余", value: "\(detail.remainingCount) / \(detail.count) 个")
            if !detail.greeting.isEmpty {
                ChatCardInfoRow(title: "祝福语", value: detail.greeting)
            }
            if !detail.claims.isEmpty {
                claimsSection(detail.claims, hidden: detail.amountHidden)
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func claimsSection(_ claims: [RedPacketClaim], hidden: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("领取记录")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(OCTheme.text)
            ForEach(Array(claims.prefix(20))) { claim in
                HStack(spacing: 8) {
                    OCAvatar(url: claim.avatar, size: 26, corner: 8, name: claim.nickname)
                    Text(claim.nickname.isEmpty ? "橘子用户" : claim.nickname)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(hidden ? "已领取" : "\(ChatCardFormat.coin(claim.amount)) 橘子币")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(OCTheme.goldText)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private func transferContent(_ detail: TransferDetail) -> some View {
        VStack(spacing: 0) {
            ChatCardInfoRow(title: "金额", value: "\(ChatCardFormat.coin(detail.amount)) 橘子币")
            ChatCardInfoRow(title: "状态", value: statusText(detail.status))
            ChatCardInfoRow(title: "付款方", value: detail.senderName.isEmpty ? "橘子用户" : detail.senderName)
            ChatCardInfoRow(title: "收款方", value: detail.receiverName.isEmpty ? "橘子用户" : detail.receiverName)
            ChatCardInfoRow(title: "备注", value: detail.note.isEmpty ? "无" : detail.note)
            ChatCardInfoRow(title: "创建时间", value: ChatCardFormat.time(detail.createdAt))
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var payloadContent: some View {
        VStack(spacing: 0) {
            switch card.kind {
            case "gift":
                ChatCardInfoRow(title: "类型", value: "礼物")
                ChatCardInfoRow(title: "说明", value: "礼物名称与价值不在消息中展示")
            case "user_card":
                ChatCardInfoRow(title: "昵称", value: card.displayName.isEmpty ? "橘子用户" : card.displayName)
                if !card.orangeId.isEmpty {
                    ChatCardInfoRow(title: "橘子号", value: card.orangeId)
                }
            case "group_card":
                ChatCardInfoRow(title: "群名称", value: card.groupName.isEmpty ? "群聊" : card.groupName)
                if !card.groupNo.isEmpty {
                    ChatCardInfoRow(title: "群号", value: card.groupNo)
                }
                if card.memberCount > 0 {
                    ChatCardInfoRow(title: "成员", value: "\(card.memberCount) 人")
                }
            case "call":
                ChatCardInfoRow(title: "类型", value: card.callLabel)
                ChatCardInfoRow(title: "状态", value: card.statusText)
            case "meeting":
                ChatCardInfoRow(title: "主题", value: card.topic.isEmpty ? "群会议" : card.topic)
                ChatCardInfoRow(title: "状态", value: card.statusText)
            case "group_notice":
                ChatCardInfoRow(title: "公告", value: card.noticeText.isEmpty ? "查看群公告" : card.noticeText)
            default:
                ChatCardInfoRow(title: "内容", value: card.previewText)
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: 领取 / 收款 / 退回

    @ViewBuilder
    private var actionArea: some View {
        VStack(spacing: 8) {
            if let actionError {
                Text(actionError)
                    .font(OCFont.bodySmall)
                    .foregroundColor(OCTheme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            switch card.kind {
            case "red_packet":
                if acted, claimAmount > 0 {
                    Text("已领取 \(ChatCardFormat.coin(Double(claimAmount))) 橘子币，可在钱包查看")
                        .font(OCFont.medium(13))
                        .foregroundColor(OCTheme.goldText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if claimedBefore {
                    Text(claimAmount > 0
                         ? "已领取 \(ChatCardFormat.coin(Double(claimAmount))) 橘子币"
                         : "你已领取过该红包")
                        .font(OCFont.bodyCompact)
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if canClaimRedPacket {
                    actionButton(title: "领取红包", primary: true) {
                        await claimRedPacket()
                    }
                }
            case "transfer":
                if canAcceptTransfer {
                    actionButton(title: "确认收款", primary: true) {
                        await acceptTransfer()
                    }
                } else if canRefundTransfer {
                    actionButton(title: "退回转账", primary: false) {
                        await refundTransfer()
                    }
                }
            default:
                EmptyView()
            }
        }
    }

    private func actionButton(title: String, primary: Bool, action: @escaping () async -> Void) -> some View {
        Button {
            guard !actionBusy else { return }
            Task { await action() }
        } label: {
            ZStack {
                if actionBusy {
                    ProgressView().tint(primary ? .white : OCTheme.orange)
                } else {
                    Text(title)
                        .font(OCFont.bodyLargeBold)
                        .foregroundColor(primary ? .white : OCTheme.orange)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(primary ? OCTheme.orange : OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(primary ? Color.clear : OCTheme.orange.opacity(0.5), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(actionBusy)
    }

    private var canClaimRedPacket: Bool {
        guard card.kind == "red_packet", let redPacket else { return false }
        if acted || claimedBefore { return false }
        if redPacket.status == "expired" || redPacket.status == "finished" { return false }
        if redPacket.remainingCount <= 0 { return false }
        if myUserId > 0 && redPacket.senderId == myUserId { return false }
        // 专属红包只有指定领取人可领。
        if redPacket.kind == "exclusive", redPacket.targetUserId > 0, redPacket.targetUserId != myUserId {
            return false
        }
        return true
    }

    private var canAcceptTransfer: Bool {
        guard card.kind == "transfer", let transfer else { return false }
        return transfer.status == "pending" && myUserId > 0 && transfer.receiverId == myUserId
    }

    private var canRefundTransfer: Bool {
        guard card.kind == "transfer", let transfer else { return false }
        guard transfer.status == "pending", myUserId > 0 else { return false }
        return transfer.senderId == myUserId
    }

    private func claimRedPacket() async {
        guard card.redPacketId > 0 else { return }
        actionBusy = true
        actionError = nil
        do {
            let response: ChatClaimResponse = try await APIClient.shared.post(
                "/red-packets/\(card.redPacketId)/claim"
            )
            claimAmount = response.amount
            acted = true
            if let detail = response.redPacket {
                redPacket = detail
            }
            await app.refreshMe()
        } catch {
            actionError = OCPageError.text(of: error)
        }
        actionBusy = false
        await load()
    }

    private func acceptTransfer() async {
        guard card.transferId > 0 else { return }
        actionBusy = true
        actionError = nil
        do {
            let response: ChatTransferAcceptResponse = try await APIClient.shared.post(
                "/transfers/\(card.transferId)/accept"
            )
            if let detail = response.transfer {
                transfer = detail
            }
            await app.refreshMe()
        } catch {
            actionError = OCPageError.text(of: error)
        }
        actionBusy = false
        await load()
    }

    private func refundTransfer() async {
        guard card.transferId > 0 else { return }
        actionBusy = true
        actionError = nil
        do {
            let response: ChatTransferAcceptResponse = try await APIClient.shared.post(
                "/transfers/\(card.transferId)/refund"
            )
            if let detail = response.transfer {
                transfer = detail
            }
            await app.refreshMe()
        } catch {
            actionError = OCPageError.text(of: error)
        }
        actionBusy = false
        await load()
    }

    private func statusText(_ raw: String) -> String {
        switch raw.lowercased() {
        case "pending": return "待收款"
        case "active": return "可领取"
        case "finished": return "已领完"
        case "expired": return "已过期"
        case "accepted": return "已收款"
        case "refunded": return "已退回"
        default: return card.statusText
        }
    }

    private func load() async {
        guard !loading else { return }
        let needsRemote = (card.kind == "red_packet" && card.redPacketId > 0)
            || (card.kind == "transfer" && card.transferId > 0)
        guard needsRemote else { return }
        loading = true
        errorText = nil
        do {
            if card.kind == "red_packet" {
                let response: RedPacketEnvelope = try await APIClient.shared.get("/red-packets/\(card.redPacketId)")
                redPacket = response.redPacket
                claimedBefore = response.claimed
                if response.claimAmount > 0, claimAmount == 0 {
                    claimAmount = Int(response.claimAmount)
                }
            } else {
                let response: TransferEnvelope = try await APIClient.shared.get("/transfers/\(card.transferId)")
                transfer = response.transfer
            }
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }
}

private struct ChatCardInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 66, alignment: .leading)
            Text(value)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.text)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
        .toolbar(.hidden, for: .tabBar)
    }
}

// MARK: - 详情接口模型

private enum ChatCardDecode {
    static func int<C: CodingKey>(_ container: KeyedDecodingContainer<C>, _ key: C) -> Int {
        if let value = try? container.decode(Int.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Double.self, forKey: key) {
            return Int(value)
        }
        if let value = try? container.decode(String.self, forKey: key), let number = Int(value) {
            return number
        }
        return 0
    }

    static func double<C: CodingKey>(_ container: KeyedDecodingContainer<C>, _ key: C) -> Double {
        if let value = try? container.decode(Double.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return Double(value)
        }
        if let value = try? container.decode(String.self, forKey: key), let number = Double(value) {
            return number
        }
        return 0
    }

    static func bool<C: CodingKey>(_ container: KeyedDecodingContainer<C>, _ key: C) -> Bool {
        if let value = try? container.decode(Bool.self, forKey: key) {
            return value
        }
        if let value = try? container.decode(Int.self, forKey: key) {
            return value != 0
        }
        return false
    }

    static func string<C: CodingKey>(_ container: KeyedDecodingContainer<C>, _ key: C) -> String {
        if let value = try? container.decode(String.self, forKey: key) {
            return value
        }
        return ""
    }
}

private struct RedPacketEnvelope: Decodable {
    var redPacket: RedPacketDetail = RedPacketDetail()
    var claimed: Bool = false
    var claimAmount: Double = 0

    private enum CodingKeys: String, CodingKey {
        case redPacket, claimed, claimAmount
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        redPacket = ((try? container.decodeIfPresent(RedPacketDetail.self, forKey: .redPacket))) ?? RedPacketDetail()
        claimed = ChatCardDecode.bool(container, .claimed)
        claimAmount = ChatCardDecode.double(container, .claimAmount)
    }
}

private struct RedPacketDetail: Decodable {
    var id: Int = 0
    var kind: String = ""
    var amount: Double = 0
    var count: Int = 0
    var remainingCoins: Double = 0
    var remainingCount: Int = 0
    var greeting: String = ""
    var status: String = ""
    var amountHidden: Bool = false
    var senderName: String = ""
    var senderId: Int = 0
    var targetUserId: Int = 0
    var expiresAt: Int64 = 0
    var claims: [RedPacketClaim] = []

    private enum CodingKeys: String, CodingKey {
        case id, kind, amount, count, remainingCoins, remainingCount, greeting
        case status, amountHidden, senderName, senderId, targetUserId, expiresAt, claims
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = ChatCardDecode.int(container, .id)
        kind = ChatCardDecode.string(container, .kind)
        amount = ChatCardDecode.double(container, .amount)
        count = ChatCardDecode.int(container, .count)
        remainingCoins = ChatCardDecode.double(container, .remainingCoins)
        remainingCount = ChatCardDecode.int(container, .remainingCount)
        greeting = ChatCardDecode.string(container, .greeting)
        status = ChatCardDecode.string(container, .status)
        amountHidden = ChatCardDecode.bool(container, .amountHidden)
        senderName = ChatCardDecode.string(container, .senderName)
        senderId = ChatCardDecode.int(container, .senderId)
        targetUserId = ChatCardDecode.int(container, .targetUserId)
        expiresAt = Int64(ChatCardDecode.int(container, .expiresAt))
        claims = ((try? container.decodeIfPresent([RedPacketClaim].self, forKey: .claims))) ?? []
    }
}

private struct RedPacketClaim: Decodable, Identifiable {
    var userId: Int = 0
    var nickname: String = ""
    var avatar: String = ""
    var amount: Double = 0

    var id: Int { userId }

    private enum CodingKeys: String, CodingKey { case userId, nickname, avatar, amount }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        userId = ChatCardDecode.int(container, .userId)
        nickname = ChatCardDecode.string(container, .nickname)
        avatar = ChatCardDecode.string(container, .avatar)
        amount = ChatCardDecode.double(container, .amount)
    }
}

private struct TransferEnvelope: Decodable {
    var transfer: TransferDetail = TransferDetail()

    private enum CodingKeys: String, CodingKey { case transfer }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        transfer = ((try? container.decodeIfPresent(TransferDetail.self, forKey: .transfer))) ?? TransferDetail()
    }
}

private struct TransferDetail: Decodable {
    var id: Int = 0
    var amount: Double = 0
    var note: String = ""
    var status: String = ""
    var senderName: String = ""
    var receiverName: String = ""
    var senderId: Int = 0
    var receiverId: Int = 0
    var createdAt: Int64 = 0

    private enum CodingKeys: String, CodingKey {
        case id, amount, note, status, senderName, receiverName, senderId, receiverId, createdAt
    }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        id = ChatCardDecode.int(container, .id)
        amount = ChatCardDecode.double(container, .amount)
        note = ChatCardDecode.string(container, .note)
        status = ChatCardDecode.string(container, .status)
        senderName = ChatCardDecode.string(container, .senderName)
        receiverName = ChatCardDecode.string(container, .receiverName)
        senderId = ChatCardDecode.int(container, .senderId)
        receiverId = ChatCardDecode.int(container, .receiverId)
        createdAt = Int64(ChatCardDecode.int(container, .createdAt))
    }
}

/// POST /red-packets/:id/claim 响应：{ amount, redPacket, coins }
private struct ChatClaimResponse: Decodable {
    var amount: Int = 0
    var coins: Int = 0
    var redPacket: RedPacketDetail?

    private enum CodingKeys: String, CodingKey { case amount, coins, redPacket }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        amount = ChatCardDecode.int(container, .amount)
        coins = ChatCardDecode.int(container, .coins)
        redPacket = try? container.decodeIfPresent(RedPacketDetail.self, forKey: .redPacket)
    }
}

/// POST /transfers/:id/accept、/refund 响应：{ transfer, coins }
private struct ChatTransferAcceptResponse: Decodable {
    var transfer: TransferDetail?
    var coins: Int = 0

    private enum CodingKeys: String, CodingKey { case transfer, coins }

    init() {}

    init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        transfer = try? container.decodeIfPresent(TransferDetail.self, forKey: .transfer)
        coins = ChatCardDecode.int(container, .coins)
    }
}
