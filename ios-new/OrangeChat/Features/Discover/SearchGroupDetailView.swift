import SwiftUI

/// 搜索结果进入的群资料页：复用通讯录的进群申请 / 直接加入流程。
struct SearchGroupDetailView: View {
    let group: GroupSearchItem

    var body: some View {
        GroupApplyView(groupId: group.id, initialPending: group.requestPending)
        .toolbar(.hidden, for: .tabBar)
    }
}

extension GroupSearchItem {
    var searchHasPretty: Bool {
        !prettyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var searchSubtitle: String {
        var parts: [String] = []
        let number = displayNo
        if !number.isEmpty { parts.append("群号 \(number)") }
        parts.append("\(Formatters.count(memberCount)) 人")
        return parts.joined(separator: " · ")
    }

    var searchStatusText: String {
        if banned { return "已封禁" }
        if isMember { return "已加入" }
        if requestPending { return "等待验证" }
        return joinApproval ? "申请" : "可直接加入"
    }
}
