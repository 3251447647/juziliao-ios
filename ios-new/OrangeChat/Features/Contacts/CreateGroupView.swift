import SwiftUI
import PhotosUI
import UIKit

/// 建群：群头像 / 群名称 / 群简介 / 群类型 / 好友多选，底部固定「创建群聊」。
/// 版式对齐 `CreateGroupScreen.kt`：表单卡圆角 20 渐变、群类型 3 列、选中成员 42 头像。
struct CreateGroupView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var nameError: String?
    @State private var descriptionText = ""
    @State private var avatarURL: String?
    @State private var uploadingAvatar = false
    @State private var groupType = "normal"
    @State private var selected: Set<Int> = []
    @State private var creating = false
    @State private var myGroups: [GroupSummary] = []

    @State private var pickedItem: PhotosPickerItem?

    private struct TypeOption: Identifiable {
        let type: String
        let label: String
        let summary: String
        let enabled: Bool
        let hint: String
        var id: String { type }
    }

    private var friends: [Friend] {
        app.friends.sorted { $0.displayName < $1.displayName }
    }

    private struct LimitValues {
        var normalCount = 0
        var normalMember = 0
        var superCount = 0
        var superMember = 0
        var supremeCount = 0
        var supremeMember = 0
    }

    private var limitValues: LimitValues {
        var values = LimitValues()
        let level = min(max(app.me?.effectiveVipLevel ?? 0, 0), 4)
        guard let limit = app.publicConfig?.membershipLimit(for: level) else { return values }
        values.normalCount = limit.normalGroupCount
        values.normalMember = limit.normalGroupMemberLimit
        values.superCount = limit.superGroupCount
        values.superMember = limit.superGroupMemberLimit
        values.supremeCount = limit.supremeGroupCount
        values.supremeMember = limit.supremeGroupMemberLimit
        return values
    }

    private var options: [TypeOption] {
        let hasLimits = !(app.publicConfig?.membershipLimits.isEmpty ?? true)
        let values = limitValues
        let defs: [(type: String, label: String, summary: String)] = [
            ("normal", "普通群", "基础群聊，日常沟通"),
            ("super", "超级群", "更多人数与群管理能力"),
            ("supreme", "至尊群", "最高人数上限与完整权益")
        ]
        return defs.map { def in
            let maxCount = maxGroupCount(values, def.type)
            let memberLimit = groupMemberLimit(values, def.type)
            let used = myGroups.filter { ($0.groupType ?? "normal") == def.type }.count
            let enabled: Bool
            if !hasLimits {
                enabled = def.type == "normal"
            } else if maxCount <= 0 {
                enabled = false
            } else if used >= maxCount {
                enabled = false
            } else {
                enabled = memberLimit > 1
            }
            let hint: String
            if !hasLimits && def.type == "normal" {
                hint = "按服务端默认人数创建"
            } else if !hasLimits {
                hint = "会员权益配置未加载"
            } else if maxCount <= 0 {
                hint = "当前等级不可创建"
            } else if used >= maxCount {
                hint = "已达上限 \(used)/\(maxCount)"
            } else if memberLimit <= 1 {
                hint = "当前等级人数上限不足"
            } else {
                hint = "可建 \(maxCount - used) 个 · 最多 \(memberLimit) 人"
            }
            return TypeOption(
                type: def.type,
                label: def.label,
                summary: def.summary,
                enabled: enabled,
                hint: hint
            )
        }
    }

    private var effectiveOption: TypeOption? {
        options.first(where: { $0.type == groupType && $0.enabled })
            ?? options.first(where: { $0.enabled })
    }

    private var navSubtitle: String {
        guard let option = effectiveOption else { return "" }
        return memberLimit > 0 ? "\(option.label) · 最多 \(memberLimit) 人" : "\(option.label) · 按服务端默认"
    }

    private var memberLimit: Int {
        guard let option = effectiveOption else { return 0 }
        return groupMemberLimit(limitValues, option.type)
    }

    private var selectedTotal: Int { selected.count + 1 }
    private var overLimit: Bool { memberLimit > 0 && selectedTotal > memberLimit }

    private var selectedFriends: [Friend] {
        friends.filter { selected.contains($0.user.id) }
    }

    private var canSubmit: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !creating
            && !uploadingAvatar
            && !overLimit
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    formCard
                    typeCard
                    selectedRow
                    membersHeader
                    if friends.isEmpty {
                        OCEmptyStateLink(
                            icon: "person.3",
                            title: "还没有好友",
                            hint: "先添加好友，再一起建群",
                            actionTitle: "去添加"
                        ) {
                            AddFriendView()
                        }
                        .frame(height: 280)
                    } else {
                        ForEach(friends) { friend in
                            friendRow(friend)
                            OCRowDivider(inset: 68)
                        }
                    }
                    Color.clear.frame(height: 16)
                }
            }
            .background(OCTheme.background)
            bottomBar
        }
        .background(OCTheme.background)
        .navigationTitle("发起群聊")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Android `PageScaffold(subtitle = "${类型} · 最多 N 人")`
            ToolbarItem(placement: .principal) {
                OCNavTitle(title: "发起群聊", subtitle: navSubtitle)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
        .onChange(of: pickedItem) { _ in
            uploadAvatar()
        }
    }

    // MARK: 表单

    /// Android `GroupFormCard`：Row(头像 64/圆角 20 + 12 + 文本列 + 18 对勾) → 12 → 名称 → 10 → 简介。
    private var formCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                PhotosPicker(selection: $pickedItem, matching: .images) {
                    ZStack(alignment: .bottomTrailing) {
                        OCAvatar(
                            url: avatarURL,
                            size: 64,
                            corner: 20,
                            name: name,
                            isGroup: true
                        )
                        ZStack {
                            Circle()
                                .fill(OCTheme.gradient)
                                .frame(width: 23, height: 23)
                            if uploadingAvatar {
                                ProgressView()
                                    .scaleEffect(0.5)
                                    .tint(.white)
                            } else {
                                Image(systemName: "camera.fill")
                                    .font(OCFont.regular(12))
                                    .foregroundColor(.white)
                            }
                        }
                        .overlay(Circle().stroke(OCTheme.card, lineWidth: 2))
                    }
                }
                .buttonStyle(.plain)
                .disabled(uploadingAvatar)

                VStack(alignment: .leading, spacing: 0) {
                    Text("群资料")
                        .font(OCFont.semibold(15))
                        .foregroundColor(OCTheme.text)
                    Text("上传群头像，填写群名称与简介")
                        .font(OCFont.regular(10))
                        .foregroundColor(OCTheme.secondaryText)
                }
                Spacer(minLength: 8)
                Image(systemName: "checkmark.circle.fill")
                    .font(OCFont.regular(18))
                    .foregroundColor(OCTheme.orange)
            }

            TextField("群名称（必填）", text: $name)
                .font(OCFont.regular(15))
                .foregroundColor(OCTheme.text)
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(OCTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(nameError == nil ? OCTheme.separator : OCTheme.danger, lineWidth: 1)
                )
                .padding(.top, 12)
                .onChange(of: name) { value in
                    if value.count > 30 { name = String(value.prefix(30)) }
                    nameError = nil
                }

            if let nameError {
                Text(nameError)
                    .font(OCFont.regular(12))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 4)
                    .padding(.leading, 4)
            }

            ZStack(alignment: .topLeading) {
                if descriptionText.isEmpty {
                    Text("群简介（选填）")
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 14)
                        .padding(.leading, 14)
                }
                TextEditor(text: $descriptionText)
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 48, maxHeight: 72)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .onChange(of: descriptionText) { value in
                        if value.count > 200 { descriptionText = String(value.prefix(200)) }
                    }
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(OCTheme.separator, lineWidth: 1)
            )
            .padding(.top, 10)
        }
        .padding(14)
        .background(OCTheme.heroGradient)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(OCTheme.heroBorder, lineWidth: 1)
        )
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: 群类型

    private var typeCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("群类型")
                    .font(OCFont.semibold(14))
                    .foregroundColor(OCTheme.text)
                Spacer(minLength: 8)
                Text("按会员等级上限")
                    .font(OCFont.regular(10))
                    .foregroundColor(OCTheme.secondaryText)
            }
            HStack(spacing: 8) {
                ForEach(options) { option in
                    optionCell(option)
                }
            }
            .padding(.top, 10)
            if !options.contains(where: { $0.type == groupType && $0.enabled }) {
                Text("当前群类型不可用，已切换为可用类型")
                    .font(OCFont.regular(10))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 8)
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    private func optionCell(_ option: TypeOption) -> some View {
        let isSelected = option.type == (effectiveOption?.type ?? groupType) && option.enabled
        return Button {
            if option.enabled {
                groupType = option.type
            } else {
                app.showToast(option.hint)
            }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(option.label)
                    .font(isSelected ? OCFont.bold(13) : OCFont.medium(13))
                    .foregroundColor(
                        isSelected
                            ? OCTheme.orange
                            : (option.enabled ? OCTheme.text : OCTheme.secondaryText.opacity(0.6))
                    )
                Text(option.summary)
                    .font(OCFont.regular(9))
                    .lineSpacing(3)
                    .foregroundColor(OCTheme.secondaryText.opacity(option.enabled ? 0.9 : 0.55))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                Text(option.hint)
                    .font(OCFont.regular(9))
                    .lineSpacing(3)
                    .foregroundColor(
                        isSelected
                            ? OCTheme.orange
                            : (option.enabled ? OCTheme.secondaryText : OCTheme.danger.opacity(0.75))
                    )
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 5)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 9)
            .background(cellBackground(isSelected: isSelected, enabled: option.enabled))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isSelected ? OCTheme.orange.opacity(0.6) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func cellBackground(isSelected: Bool, enabled: Bool) -> Color {
        if isSelected { return OCTheme.creamDeep }
        return enabled ? OCTheme.background : OCTheme.chipBg
    }

    // MARK: 已选成员

    @ViewBuilder
    private var selectedRow: some View {
        if selectedFriends.isEmpty {
            Text("选择好友后一起创建群聊")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    Text("已选择")
                        .font(OCFont.medium(12))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 8)
                    Text(
                        memberLimit > 0
                            ? "含你共 \(selectedFriends.count + 1)/\(memberLimit) 人"
                            : "含你共 \(selectedFriends.count + 1) 人"
                    )
                    .font(OCFont.regular(10))
                    .foregroundColor(OCTheme.secondaryText)
                }
                .padding(.horizontal, 14)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(selectedFriends) { friend in
                            Button {
                                selected.remove(friend.user.id)
                            } label: {
                                VStack(spacing: 3) {
                                    OCAvatar(
                                        url: friend.user.avatar,
                                        size: 42,
                                        corner: 12,
                                        name: friend.displayName,
                                        vipLevel: friend.user.effectiveVipLevel,
                                        pretty: friend.user.isPretty
                                    )
                                    Text(friend.displayName)
                                        .font(OCFont.regular(9))
                                        .foregroundColor(OCTheme.secondaryText)
                                        .lineLimit(1)
                                        .frame(width: 48)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }
            .padding(.vertical, 10)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
        }
    }

    private var membersHeader: some View {
        HStack(spacing: 0) {
            Text("选择成员")
                .font(OCFont.semibold(13))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 8)
            Text(
                memberLimit > 0
                    ? "\(selectedTotal) / \(memberLimit) 人"
                    : "已选 \(selectedTotal) 人"
            )
            .font(OCFont.regular(11))
            .foregroundColor(overLimit ? OCTheme.danger : OCTheme.secondaryText)
        }
        .padding(.leading, 20)
        .padding(.trailing, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private func friendRow(_ friend: Friend) -> some View {
        let checked = selected.contains(friend.user.id)
        return Button {
            toggle(friend)
        } label: {
            // Android `FriendSelectRow`：Row(12/8) → 48 触控区 Checkbox → 42 头像(圆角 12) → 10 → 文本列。
            HStack(spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(checked ? OCTheme.orange : Color.clear)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(checked ? OCTheme.orange : OCTheme.secondaryText, lineWidth: 1.5)
                    if checked {
                        Image(systemName: "checkmark")
                            .font(OCFont.bold(12))
                            .foregroundColor(.white)
                    }
                }
                .frame(width: 20, height: 20)
                .frame(width: 44, height: 44)

                OCAvatar(
                    url: friend.user.avatar,
                    size: 42,
                    corner: 12,
                    name: friend.displayName,
                    vipLevel: friend.user.effectiveVipLevel,
                    pretty: friend.user.isPretty
                )

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(friend.displayName)
                            .font(OCFont.medium(14))
                            .ocNameStyle(vipLevel: friend.user.effectiveVipLevel, pretty: friend.user.isPretty)
                            .lineLimit(1)
                        if friend.user.isPretty {
                            OCPrettyTag()
                        } else if friend.user.effectiveVipLevel > 0 {
                            OCTag(text: "VIP\(friend.user.effectiveVipLevel)")
                        }
                        Spacer(minLength: 0)
                    }
                    Text(
                        (friend.user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "点击选择一起建群"
                            : (friend.user.signature ?? "")
                    )
                    .font(OCFont.regular(10))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                    .padding(.top, 2)
                }
                .padding(.leading, 10)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(OCTheme.card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 底部

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            if overLimit {
                Text("已选 \(selectedTotal) 人，超过上限 \(memberLimit) 人")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.danger)
                    .padding(.bottom, 6)
            }
            OCPrimaryButton(
                title: "创建群聊",
                loading: creating,
                enabled: canSubmit,
                action: submit
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(OCTheme.card)
    }

    // MARK: 业务

    private func maxGroupCount(_ values: LimitValues, _ type: String) -> Int {
        switch type {
        case "super": return values.superCount
        case "supreme": return values.supremeCount
        default: return values.normalCount
        }
    }

    private func groupMemberLimit(_ values: LimitValues, _ type: String) -> Int {
        switch type {
        case "super": return values.superMember
        case "supreme": return values.supremeMember
        default: return values.normalMember
        }
    }

    private func toggle(_ friend: Friend) {
        let id = friend.user.id
        if selected.contains(id) {
            selected.remove(id)
            return
        }
        if memberLimit > 0 && selected.count + 2 > memberLimit {
            app.showToast("该群最多 \(memberLimit) 人，已达到可选上限")
            return
        }
        selected.insert(id)
    }

    private func load() async {
        await app.refreshFriends()
        myGroups = (try? await GroupService.myGroups()) ?? []
        if effectiveOption == nil {
            groupType = options.first(where: { $0.enabled })?.type ?? "normal"
        }
    }

    private func uploadAvatar() {
        guard let item = pickedItem else { return }
        uploadingAvatar = true
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data),
               let normalized = ImageTool.normalized(image, maxDimension: 800) {
                do {
                    avatarURL = try await APIClient.shared.uploadImage(normalized)
                } catch {
                    app.showToast(OCPageError.text(of: error))
                }
            } else {
                app.showToast("读取图片失败")
            }
            pickedItem = nil
            uploadingAvatar = false
        }
    }

    private func submit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            nameError = "请输入群名称"
            return
        }
        guard trimmed.count <= 30 else {
            nameError = "群名称最多 30 个字符"
            return
        }
        guard !selected.isEmpty else {
            app.showToast("请选择至少一位好友")
            return
        }
        guard !overLimit else {
            app.showToast("已选成员超过该群类型上限，请调整")
            return
        }
        guard let option = effectiveOption, option.enabled else {
            app.showToast("当前会员等级暂不可创建该类型群聊")
            return
        }
        guard !creating, !uploadingAvatar else { return }
        creating = true
        nameError = nil
        let avatar = avatarURL ?? ""
        let ids = selected.sorted()
        let description = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                let response = try await GroupService.create(
                    name: trimmed,
                    avatar: avatar,
                    memberIds: ids,
                    description: description,
                    groupType: option.type
                )
                if let conversation = response.conversation {
                    app.upsertConversation(conversation)
                }
                await app.refreshConversations()
                app.showToast("群聊已创建")
                GroupEvents.changed(response.group.id)
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            creating = false
        }
    }
}
