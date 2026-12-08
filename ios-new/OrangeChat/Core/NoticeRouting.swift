import Foundation

/// 通讯录三类通知的语义分流，规则与 Android `AppState.isGroupNotice()` /
/// `GroupNoticesScreen.GroupNoticeActions` 以及服务端 `services/notice-routing.js` 一致。
enum NoticeRouting {
    /// 群通知页展示的动作白名单（群公告类不出现）。
    static let groupActions: Set<String> = [
        "join_request",
        "join_approved",
        "join_rejected",
        "group_invitation",
        "member_joined",
        "member_removed",
        "member_left",
        "admin_granted",
        "admin_revoked",
        "owner_transferred",
        "group_disbanded"
    ]

    private static let announcementActions: Set<String> = [
        "notice_updated",
        "group_notice_updated",
        "notice"
    ]

    static func isGroupAnnouncement(_ notice: Notice) -> Bool {
        let action = normalizedAction(notice)
        if !action.isEmpty { return announcementActions.contains(action) }
        let type = notice.type.trimmingCharacters(in: .whitespacesAndNewlines)
        return (type == "group_notice" || type == "group_invite")
            && notice.title.trimmingCharacters(in: .whitespacesAndNewlines) == "群公告"
    }

    static func isGroupNotice(_ notice: Notice) -> Bool {
        let action = normalizedAction(notice)
        if !action.isEmpty { return groupActions.contains(action) }
        if isGroupAnnouncement(notice) { return false }
        let type = notice.type.trimmingCharacters(in: .whitespacesAndNewlines)
        return type == "group_notice" || type == "group_invite"
    }

    /// 服务端可能返回带 `:self` 后缀的动作（仅老版本服务端），先剥掉再判定。
    static func normalizedAction(_ notice: Notice) -> String {
        let action = notice.actionKey
        return action.hasSuffix(":self") ? String(action.dropLast(5)) : action
    }

    /// 服务端已给 category 时直接采用；老服务端按本地语义兜底。
    static func category(of notice: Notice) -> NoticeCategory? {
        if let raw = notice.category?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           let parsed = NoticeCategory(rawValue: raw) {
            return parsed
        }
        let type = notice.type.trimmingCharacters(in: .whitespacesAndNewlines)
        if type == "friend_request" { return .friend }
        if type == "system" { return .system }
        return isGroupNotice(notice) ? .group : nil
    }

    static func notices(_ items: [Notice], in category: NoticeCategory) -> [Notice] {
        items
            .filter { self.category(of: $0) == category }
            .sorted { ($0.createdAt ?? 0) > ($1.createdAt ?? 0) }
    }

    /// 三个入口的未读角标：与 Android `unreadGroupNotices` / `unreadSystemNotices` 同口径。
    static func unreadBadges(_ items: [Notice]) -> NoticeBadges {
        var badges = NoticeBadges()
        for notice in items where !notice.isRead {
            guard let category = category(of: notice) else { continue }
            switch category {
            case .friend: badges.friend += 1
            case .group: badges.group += 1
            case .system: badges.system += 1
            }
            badges.total += 1
        }
        return badges
    }
}

enum NoticeCategory: String, CaseIterable {
    case friend
    case group
    case system
}

struct NoticeBadges: Equatable {
    var friend = 0
    var group = 0
    var system = 0
    var total = 0
}
