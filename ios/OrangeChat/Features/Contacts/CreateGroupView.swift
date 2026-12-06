import SwiftUI
import Foundation
import PhotosUI
import UIKit

private struct GroupKindOption: Identifiable {
    let id: String
    let title: String
    let icon: String
    let color: Color
    let memberLimit: Int
    let countLimit: Int?
    let usedCount: Int
    let available: Bool

    var countText: String {
        guard let countLimit else { return "不限数量" }
        return "\(usedCount)/\(countLimit) 个"
    }

    var unavailableText: String {
        if let countLimit, countLimit <= 0 { return "当前等级不可创建" }
        if let countLimit, usedCount >= countLimit { return "数量已达上限" }
        return "不可用"
    }
}

@MainActor
struct CreateGroupView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIds: Set<Int> = []
    @State private var groupName = ""
    @State private var groupDescription = ""
    @State private var groupType = "normal"
    @State private var avatarURL = ""
    @State private var localAvatar: UIImage?
    @State private var uploadingAvatar = false
    @State private var creating = false
    @State private var loadingFriends = true
    @State private var createdConversation: Conversation?
    @State private var showChat = false
    @State private var showAddFriend = false

    @State private var showAvatarOptions = false
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var avatarItem: PhotosPickerItem?

    @State private var myGroups: [Group] = []
    @State private var loadingMyGroups = false

    private var selectedFriends: [Friend] {
        app.friends.filter { selectedIds.contains($0.user.id) }
    }

    private var myVipLevel: Int {
        app.me?.effectiveVipLevel ?? 0
    }

    private var limitRow: MembershipLimit? {
        app.publicConfig?.membershipLimit(for: myVipLevel)
    }

    private var kinds: [GroupKindOption] {
        [
            makeKind(id: "normal", title: "普通群", icon: "person.3.fill", color: Color(hex: 0x8C8C92)),
            makeKind(id: "super", title: "超级群", icon: "person.3.fill", color: Color(hex: 0x6E5BFF)),
            makeKind(id: "supreme", title: "至尊群", icon: "crown.fill", color: OCTheme.goldDeep)
        ]
    }

    private var selectedKind: GroupKindOption {
        kinds.first(where: { $0.id == groupType }) ?? kinds[0]
    }

    /// 群成员上限包含群主本人。
    private var maxFriendCount: Int {
        max(0, selectedKind.memberLimit - 1)
    }

    private var selectedTotal: Int { selectedIds.count + 1 }

    private var canCreate: Bool {
        selectedKind.available
            && !selectedIds.isEmpty
            && !groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && selectedTotal <= selectedKind.memberLimit
            && !creating
            && !uploadingAvatar
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    profileCard
                    typeCard

                    if !selectedIds.isEmpty {
                        selectedCard
                    }

                    if loadingFriends && app.friends.isEmpty {
                        OCLoadingView()
                            .padding(.top, 30)
                    } else if app.friends.isEmpty {
                        if let error = app.friendsError {
                            OCErrorView(message: error) {
                                Task { await app.refreshFriends() }
                            }
                        } else {
                            OCEmptyState(
                                icon: "person.2",
                                title: "还没有好友",
                                subtitle: "先添加好友，再发起群聊",
                                actionTitle: "去添加"
                            ) {
                                showAddFriend = true
                            }
                        }
                    } else {
                        friendsCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 100)
            }

            bottomBar
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("发起群聊")
        .ocHidesTabBar()
        .navigationDestination(isPresented: $showChat) {
            if let createdConversation {
                ChatScreen(conversation: createdConversation)
            }
        }
        .navigationDestination(isPresented: $showAddFriend) {
            AddFriendView()
        }
        .confirmationDialog("更换群头像", isPresented: $showAvatarOptions, titleVisibility: .visible) {
            Button("拍照") {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    showCamera = true
                } else {
                    app.showToast("当前设备不支持拍照")
                }
            }
            Button("从相册选择") {
                showPhotoPicker = true
            }
            Button("取消", role: .cancel) {}
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $avatarItem, matching: .images)
        .onChange(of: avatarItem) { item in
            guard let item else { return }
            Task { @MainActor in
                defer { avatarItem = nil }
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    uploadAvatar(image)
                } else {
                    app.showToast("图片读取失败")
                }
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker(allowsEditing: true) { image in
                uploadAvatar(image)
            }
            .ignoresSafeArea()
        }
        .task {
            await app.loadPublicConfig()
            await app.refreshFriends()
            loadingFriends = false
            await loadMyGroups()
        }
    }

    // MARK: - 群资料

    private var profileCard: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Button {
                    showAvatarOptions = true
                } label: {
                    ZStack {
                        if let localAvatar {
                            Image(uiImage: localAvatar)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 68, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        } else {
                            OCAvatar(
                                url: avatarURL,
                                size: 68,
                                corner: 18,
                                name: groupName,
                                isGroup: true
                            )
                        }
                        if uploadingAvatar {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(Color.black.opacity(0.32))
                                .frame(width: 68, height: 68)
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 22, height: 22)
                            .background(OCTheme.primary)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .offset(x: 3, y: 3)
                    }
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 8) {
                    TextField("给群聊起个名字", text: $groupName)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(OCTheme.text)
                        .submitLabel(.done)
                        .onChange(of: groupName) { value in
                            if value.count > 30 {
                                groupName = String(value.prefix(30))
                            }
                        }
                    HStack {
                        Text("群名称")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                        Spacer()
                        Text("\(groupName.count)/30")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(OCTheme.fieldBackground)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            OCRowDivider(leading: 0)

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("群简介")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.text)
                    Text("选填")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                    Spacer()
                    Text("\(groupDescription.count)/200")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
                TextField("介绍一下这个群", text: $groupDescription, axis: .vertical)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(2...4)
                    .onChange(of: groupDescription) { value in
                        if value.count > 200 {
                            groupDescription = String(value.prefix(200))
                        }
                    }
            }
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    // MARK: - 群类型

    private var typeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("群类型")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(OCTheme.text)
                Spacer()
                Text(myVipLevel > 0 ? "\(app.vipName(for: myVipLevel))等级上限" : "基础等级上限")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            HStack(spacing: 8) {
                ForEach(kinds) { kind in
                    groupKindButton(kind)
                }
            }

            HStack(spacing: 5) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(selectedKind.color)
                Text("\(selectedKind.title)成员上限 \(selectedKind.memberLimit) 人（含群主）")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer()
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private func groupKindButton(_ kind: GroupKindOption) -> some View {
        let selected = kind.id == groupType
        return Button {
            selectKind(kind)
        } label: {
            VStack(spacing: 5) {
                Image(systemName: kind.icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(kind.available ? kind.color : OCTheme.secondaryText)
                Text(kind.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text(kind.available ? "\(kind.memberLimit) 人" : kind.unavailableText)
                    .font(.system(size: 10))
                    .foregroundColor(kind.available ? OCTheme.secondaryText : OCTheme.danger)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(kind.countText)
                    .font(.system(size: 9))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.85))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(selected ? kind.color.opacity(0.13) : OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(selected ? kind.color.opacity(0.7) : Color.clear, lineWidth: 1.2)
            )
            .opacity(kind.available ? 1 : 0.62)
        }
        .buttonStyle(.plain)
        .disabled(!kind.available)
    }

    // MARK: - 已选成员

    private var selectedCard: some View {
        OCSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("已选 \(selectedIds.count) 人")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(OCTheme.text)
                    Spacer()
                    Text("人数 \(selectedTotal)/\(selectedKind.memberLimit)")
                        .font(.system(size: 11))
                        .foregroundColor(selectedTotal > selectedKind.memberLimit ? OCTheme.danger : OCTheme.secondaryText)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(selectedFriends) { friend in
                            Button {
                                selectedIds.remove(friend.user.id)
                            } label: {
                                VStack(spacing: 5) {
                                    OCAvatar(
                                        url: friend.user.avatar,
                                        size: 48,
                                        name: friend.displayName,
                                        vipLevel: friend.user.effectiveVipLevel,
                                        pretty: friend.user.isPretty
                                    )
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 15))
                                            .foregroundColor(OCTheme.danger)
                                            .background(Circle().fill(OCTheme.card))
                                            .offset(x: 5, y: -5)
                                    }
                                    Text(friend.displayName)
                                        .font(.system(size: 11))
                                        .foregroundColor(OCTheme.secondaryText)
                                        .lineLimit(1)
                                        .frame(width: 54)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 12)
            }
        }
    }

    // MARK: - 好友

    private var friendsCard: some View {
        VStack(spacing: 0) {
            HStack {
                Text("选择群成员")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.text)
                Spacer()
                Text("可选 \(maxFriendCount) 人")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 6)

            ForEach(app.friends) { friend in
                Button {
                    toggle(friend.user.id)
                } label: {
                    HStack(spacing: 12) {
                        OCAvatar(
                            url: friend.user.avatar,
                            size: 42,
                            name: friend.displayName,
                            vipLevel: friend.user.effectiveVipLevel,
                            pretty: friend.user.isPretty
                        )
                        HStack(spacing: 5) {
                            Text(friend.displayName)
                                .font(.system(size: 15))
                                .ocNameStyle(
                                    vipLevel: friend.user.effectiveVipLevel,
                                    pretty: friend.user.isPretty,
                                    fallback: OCTheme.text
                                )
                                .lineLimit(1)
                            if friend.user.effectiveVipLevel > 0 {
                                OCVipBadge(level: friend.user.effectiveVipLevel, height: 13, animated: false, shimmer: false)
                                    .fixedSize()
                            }
                            if friend.user.isPretty {
                                OCPrettyBadge(text: friend.user.orangeNumber, height: 13)
                                    .fixedSize()
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: selectedIds.contains(friend.user.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 21))
                            .foregroundColor(selectedIds.contains(friend.user.id) ? OCTheme.primary : OCTheme.separator)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if friend.id != app.friends.last?.id {
                    OCRowDivider(leading: 70)
                }
            }
            .padding(.bottom, 4)
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OCTheme.cardRadius, style: .continuous))
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
            OCPrimaryButton(
                title: selectedKind.available ? "创建" : "当前等级不可创建",
                loading: creating,
                enabled: canCreate
            ) {
                create()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(OCTheme.card)
    }

    // MARK: - 群类型上限

    private func makeKind(id: String, title: String, icon: String, color: Color) -> GroupKindOption {
        let memberLimit = memberLimit(for: id)
        let countLimit = groupCountLimit(for: id)
        let used = usedGroupCount(for: id)
        let available: Bool
        if limitRow == nil {
            // 权益配置未加载时只放开普通群，人数交给服务端默认上限。
            available = id == "normal"
        } else if let countLimit {
            available = countLimit > 0 && used < countLimit && memberLimit > 1
        } else {
            available = memberLimit > 1
        }
        return GroupKindOption(
            id: id,
            title: title,
            icon: icon,
            color: color,
            memberLimit: memberLimit,
            countLimit: countLimit,
            usedCount: used,
            available: available
        )
    }

    private func memberLimit(for id: String) -> Int {
        if let row = limitRow {
            switch id {
            case "super": return max(0, row.superGroupMemberLimit ?? 0)
            case "supreme": return max(0, row.supremeGroupMemberLimit ?? 0)
            default: return max(0, row.normalGroupMemberLimit ?? 0)
            }
        }
        switch id {
        case "super": return 0
        case "supreme": return 0
        default: return 200
        }
    }

    private func groupCountLimit(for id: String) -> Int? {
        guard let row = limitRow else { return nil }
        switch id {
        case "super": return row.superGroupCount
        case "supreme": return row.supremeGroupCount
        default: return row.normalGroupCount
        }
    }

    private func usedGroupCount(for id: String) -> Int {
        myGroups.filter { $0.groupTypeKey == id }.count
    }

    private func loadMyGroups() async {
        guard !loadingMyGroups else { return }
        loadingMyGroups = true
        defer { loadingMyGroups = false }
        do {
            let response = try await APIClient.shared.fetchMyGroups()
            myGroups = response.groups.filter { group in
                guard let ownerId = group.ownerId, ownerId > 0 else { return true }
                return ownerId == app.me?.id
            }
            normalizeSelectedKind()
        } catch {
            // 旧服务端可能没有 /groups/mine，退回按默认上限创建。
            myGroups = []
        }
    }

    private func normalizeSelectedKind() {
        if kinds.first(where: { $0.id == groupType })?.available == false,
           let first = kinds.first(where: { $0.available }) {
            groupType = first.id
        }
    }

    private func selectKind(_ kind: GroupKindOption) {
        guard kind.available else {
            app.showToast(kind.unavailableText)
            return
        }
        groupType = kind.id
        let limit = max(0, kind.memberLimit - 1)
        if selectedIds.count > limit {
            selectedIds = Set(Array(selectedIds).prefix(limit))
            app.showToast("已按群成员上限调整已选成员")
        }
    }

    private func toggle(_ id: Int) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
            return
        }
        guard selectedIds.count < maxFriendCount else {
            app.showToast("\(selectedKind.title)最多 \(selectedKind.memberLimit) 人（含群主）")
            return
        }
        selectedIds.insert(id)
    }

    private func uploadAvatar(_ image: UIImage) {
        guard let data = ImageUtil.jpegData(image, maxDimension: 600) else {
            app.showToast("图片处理失败")
            return
        }
        localAvatar = image
        uploadingAvatar = true
        Task {
            do {
                let url = try await APIClient.shared.upload(
                    data: data,
                    filename: "group-avatar-\(UUID().uuidString).jpg",
                    mimeType: "image/jpeg"
                )
                avatarURL = url
                app.showToast("群头像已上传")
            } catch {
                localAvatar = nil
                app.showToast((error as? ApiError)?.message ?? "群头像上传失败")
            }
            uploadingAvatar = false
        }
    }

    private func create() {
        let name = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            app.showToast("请输入群名称")
            return
        }
        guard !selectedIds.isEmpty else {
            app.showToast("请选择群成员")
            return
        }
        guard selectedKind.available else {
            app.showToast(selectedKind.unavailableText)
            return
        }
        guard canCreate else {
            if selectedTotal > selectedKind.memberLimit {
                app.showToast("\(selectedKind.title)最多 \(selectedKind.memberLimit) 人（含群主）")
            }
            return
        }
        creating = true
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        var body: [String: Any] = [
            "name": name,
            "memberIds": Array(selectedIds),
            "groupType": groupType
        ]
        let description = groupDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if !description.isEmpty {
            body["description"] = description
        }
        if !avatarURL.isEmpty {
            body["avatar"] = avatarURL
        }
        Task {
            do {
                let response: GroupCreateResponse = try await APIClient.shared.createGroup(body)
                app.upsertConversation(response.conversation)
                myGroups.removeAll(where: { $0.id == response.group.id })
                myGroups.insert(response.group, at: 0)
                createdConversation = response.conversation
                app.showToast("群聊已创建")
                showChat = true
                await app.refreshConversations()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "创建失败")
            }
            creating = false
        }
    }
}
