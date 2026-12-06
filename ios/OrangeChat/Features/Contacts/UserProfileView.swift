import SwiftUI
import Foundation
import UIKit

@MainActor
struct UserProfileView: View {
    let userId: Int
    var groupId: Int? = nil

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var detail: UserDetail?
    @State private var loading = true
    @State private var errorText: String?

    @State private var groupDetail: GroupDetailResponse?

    @State private var showAddSheet = false
    @State private var requestMessage = "我是橘子聊用户"
    @State private var friendAnswer = ""
    @State private var requestError: String?
    @State private var sendingRequest = false
    @State private var openingChat = false
    @State private var chatConversation: Conversation?
    @State private var showChat = false

    @State private var showRemarkAlert = false
    @State private var editRemark = ""
    @State private var showDeleteFriendConfirm = false
    @State private var isBlocked = false
    @State private var showBlockConfirm = false
    @State private var showUnblockConfirm = false
    @State private var blocking = false

    @State private var moments: [Moment] = []
    @State private var momentsLoading = true
    @State private var momentsFailed = false
    @State private var momentViewerItem: ImageViewerItem?
    @State private var showAllMoments = false

    @State private var showShareCard = false
    @State private var showReportAlert = false
    @State private var reportReason = ""
    @State private var reporting = false

    private var isSelf: Bool {
        userId == app.me?.id
    }

    private var isFriend: Bool {
        app.friends.contains(where: { $0.user.id == userId }) || detail?.isFriend == true
    }

    private var requestPending: Bool {
        detail?.requestPending == true
    }

    private var requestsBlocked: Bool {
        detail?.friendRequestsBlocked == true
    }

    private var friendAddMode: String {
        let value = (detail?.friendAddMode ?? "anyone")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch value {
        case "verify", "question", "confirm":
            return value
        default:
            return "anyone"
        }
    }

    private var friendQuestion: String {
        (detail?.friendQuestion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var user: User? {
        detail?.user
    }

    private var groupMember: GroupMember? {
        groupDetail?.members.first(where: { $0.user.id == userId })
    }

    private var groupNicknameText: String {
        (groupMember?.groupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading {
                    OCLoadingView()
                        .padding(.top, 80)
                } else if let errorText {
                    OCErrorView(message: errorText) {
                        Task { await load() }
                    }
                    .padding(.top, 60)
                } else if let user {
                    header(user)
                    infoCard(user)
                    momentsCard
                    actionArea
                    if !isSelf {
                        friendActionsCard
                    }
                }
            }
            .padding(.bottom, 30)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("个人资料")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if !isSelf || (groupId ?? 0) > 0 {
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 16) {
                        if !isSelf {
                            Menu {
                                Button {
                                    showShareCard = true
                                } label: {
                                    Label("分享名片", systemImage: "square.and.arrow.up")
                                }
                                Button(role: .destructive) {
                                    reportReason = ""
                                    showReportAlert = true
                                } label: {
                                    Label("举报", systemImage: "exclamationmark.bubble")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                                    .frame(width: 30, height: 30)
                            }
                            .accessibilityLabel("更多操作")
                        }
                        if let groupId, groupId > 0 {
                            NavigationLink {
                                GroupMemberSettingsView(groupId: groupId, userId: userId)
                            } label: {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundColor(OCTheme.text)
                            }
                            .accessibilityLabel("群成员设置")
                        }
                    }
                }
            }
        }
        .refreshable {
            await load()
            await loadMoments()
        }
        .task {
            await load()
            await loadMoments()
        }
        .fullScreenCover(item: $momentViewerItem) { item in
            ImageViewer(item: item)
        }
        .fullScreenCover(isPresented: $showAllMoments) {
            if let user {
                UserMomentsView(user: user, previewMoments: moments)
            }
        }
        .navigationDestination(isPresented: $showChat) {
            if let chatConversation {
                ChatScreen(conversation: chatConversation)
            }
        }
        .sheet(isPresented: $showShareCard) {
            if let user { 
                FriendCardShareView(
                    userId: user.id,
                    userName: user.displayName
                ) { sent in
                    app.showToast("已分享给 \(sent) 位好友")
                }
            }
        }
        .alert("举报用户", isPresented: $showReportAlert) {
            TextField("请填写举报原因", text: $reportReason, axis: .vertical)
                .lineLimit(2...4)
            Button("取消", role: .cancel) {}
            Button("提交") { submitReport() }
                .disabled(reporting || reportReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("举报信息仅用于平台审核，不会展示给对方。")
        }
        .sheet(isPresented: $showAddSheet) {
            addFriendSheet
        }
        .alert("设置备注", isPresented: $showRemarkAlert) {
            TextField("备注名", text: $editRemark)
            Button("取消", role: .cancel) {}
            Button("保存") {
                saveRemark()
            }
        }
        .alert("解除好友关系", isPresented: $showDeleteFriendConfirm) {
            Button("解除", role: .destructive) {
                deleteFriend()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("解除好友关系并清空本机聊天记录。重新添加好友后可重新拉取历史消息。")
        }
        .alert("加入黑名单", isPresented: $showBlockConfirm) {
            Button("加入黑名单", role: .destructive) {
                setBlocked(true)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("加入黑名单后将同时解除好友关系，对方无法再给你发消息。")
        }
        .alert("解除黑名单", isPresented: $showUnblockConfirm) {
            Button("解除", role: .destructive) {
                setBlocked(false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("解除后将不再拦截对方消息，好友关系不会自动恢复。")
        }
    }

    // MARK: - 头部

    private func header(_ user: User) -> some View {
        let vipLevel = user.effectiveVipLevel
        let pretty = user.isPretty
        let cardShape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        return ZStack(alignment: .top) {
            cover(user)
                .frame(height: 200)

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                summaryCard(
                    user,
                    vipLevel: vipLevel,
                    pretty: pretty,
                    shape: cardShape
                )
                .padding(.horizontal, 16)
            }
            .frame(height: 236)
        }
        .frame(height: 236)
        .padding(.top, 8)
    }

    /// 与 Android 资料页一致：封面 200，白色信息卡 22 圆角压在封面底部，头像在左、昵称与摘要居右。
    private func summaryCard(
        _ user: User,
        vipLevel: Int,
        pretty: Bool,
        shape: RoundedRectangle
    ) -> some View {
        HStack(alignment: .center, spacing: 14) {
            OCAvatar(
                url: user.avatar,
                size: 78,
                name: user.displayName
            )

            VStack(alignment: .leading, spacing: 6) {
                OCUserNameLine(
                    name: user.displayName,
                    vipLevel: vipLevel,
                    pretty: pretty,
                    prettyNumber: user.orangeNumber,
                    font: .system(size: 20, weight: .semibold),
                    badgeHeight: 15,
                    animatedBadges: false
                )

                HStack(spacing: 6) {
                    if user.online == true {
                        onlineTag
                    }
                    Text(profileSummary(user))
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(OCTheme.card)
        .clipShape(shape)
        .overlay(shape.stroke(OCTheme.dynamic(light: 0xFFE9D2, dark: 0x2C2C33), lineWidth: 0.8))
        .shadow(color: Color(hex: 0x8A5A12).opacity(0.08), radius: 14, x: 0, y: 6)
    }

    private var onlineTag: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(OCTheme.online)
                .frame(width: 5, height: 5)
            Text("在线")
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(OCTheme.dynamic(light: 0x2E8B46, dark: 0x5BD87A))
        }
        .padding(.horizontal, 7)
        .frame(height: 18)
        .background(OCTheme.online.opacity(0.1))
        .clipShape(Capsule())
    }

    private func profileSummary(_ user: User) -> String {
        var bits: [String] = []
        let gender = genderLabel(user)
        if !gender.isEmpty { bits.append(gender) }
        let region = (user.region ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !region.isEmpty { bits.append(region) }
        let signature = (user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !signature.isEmpty { bits.append(signature) }
        let text = bits.joined(separator: " · ")
        return text.isEmpty ? "这个人很懒，什么都没写" : text
    }

    private func submitReport() {
        let reason = reportReason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let user, !reason.isEmpty, !reporting else { return }
        reporting = true
        Task {
            defer { reporting = false }
            do {
                try await APIClient.shared.reportUser(userId: user.id, reason: reason)
                app.showToast("举报已提交")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "举报失败，请稍后重试")
            }
        }
    }

    /// 未设置性别时不上标签，与 Android 的 blank 语义一致。
    private func genderLabel(_ user: User) -> String {
        switch user.gender ?? 0 {
        case 1: return "男"
        case 2: return "女"
        default: return ""
        }
    }

    private func cover(_ user: User) -> some View {
        let vipLevel = user.effectiveVipLevel
        let pretty = user.isPretty
        let accent = pretty ? OCTheme.pretty : OCTheme.vipName(vipLevel)
        return ZStack {
            LinearGradient(
                colors: vipLevel > 0 || pretty
                    ? [accent.opacity(0.82), Color(hex: 0xFFB13D), Color(hex: 0xFFD99A)]
                    : [Color(hex: 0xFF9A24), Color(hex: 0xFFC15A)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 150, height: 150)
                .offset(x: 128, y: -46)
            Circle()
                .fill(Color.white.opacity(0.1))
                .frame(width: 96, height: 96)
                .offset(x: -126, y: 34)
            Circle()
                .stroke(Color.white.opacity(0.18), lineWidth: 1.2)
                .frame(width: 180, height: 180)
                .offset(x: -150, y: -60)
        }
        .frame(height: 200)
    }

    private func copyOrangeNumber(_ value: String) {
        let number = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty else { return }
        UIPasteboard.general.string = number
        app.showToast("橘子号已复制")
    }

    // MARK: - 资料卡

    private func infoCard(_ user: User) -> some View {
        let signature = (user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let region = (user.region ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return OCSectionCard(corner: 22) {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text("更多信息")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 15)
                .padding(.bottom, 10)

                OCRowDivider(leading: 16)

                infoRow("橘子号") {
                    HStack(spacing: 6) {
                        Text(user.orangeNumber.isEmpty ? "未设置" : user.orangeNumber)
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                            .foregroundColor(user.orangeNumber.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                            .lineLimit(1)
                        if !user.orangeNumber.isEmpty {
                            Button {
                                copyOrangeNumber(user.orangeNumber)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(OCTheme.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("复制橘子号")
                        }
                    }
                }

                OCRowDivider(leading: 84)

                if groupId != nil {
                    infoRow("群昵称") {
                        infoText(groupNicknameText, fallback: "未设置")
                    }
                    OCRowDivider(leading: 84)
                }

                infoRow("性别") {
                    infoText(user.genderText, fallback: "保密")
                }
                OCRowDivider(leading: 84)
                infoRow("地区") {
                    infoText(region, fallback: "未填写")
                }
                OCRowDivider(leading: 84)
                infoRow("个性签名") {
                    Text(signature.isEmpty ? "这个人很懒，什么都没写" : signature)
                        .font(.system(size: 14))
                        .foregroundColor(signature.isEmpty ? OCTheme.secondaryText : OCTheme.text)
                        .lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func infoRow<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 60, alignment: .leading)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func infoText(_ value: String, fallback: String) -> some View {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return Text(text.isEmpty ? fallback : text)
            .font(.system(size: 14))
            .foregroundColor(text.isEmpty ? OCTheme.secondaryText : OCTheme.text)
            .lineLimit(1)
    }

    // MARK: - 动态

    private var momentsCard: some View {
        OCSectionCard(corner: 22) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text("动态")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(OCTheme.text)
                    if !moments.isEmpty {
                        Text("\(moments.count) 条")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    Spacer()
                    if !moments.isEmpty || !momentsLoading {
                        Button {
                            showAllMoments = true
                        } label: {
                            HStack(spacing: 3) {
                                Text("查看全部")
                                    .font(.system(size: 11.5, weight: .medium))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundColor(OCTheme.primary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("查看全部动态")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 15)
                .padding(.bottom, 10)
                .contentShape(Rectangle())
                .onTapGesture {
                    if !momentsLoading { showAllMoments = true }
                }

                if momentsLoading {
                    momentStatusRow(text: "正在加载动态…", showsRetry: false)
                } else if momentsFailed {
                    momentStatusRow(text: "动态加载失败，点击重试", showsRetry: true)
                } else if moments.isEmpty {
                    momentEmptyRow
                } else {
                    ForEach(moments) { moment in
                        if moment.id != moments.first?.id {
                            OCRowDivider(leading: 16)
                        }
                        momentRow(moment)
                    }
                }
            }
            .padding(.bottom, moments.isEmpty || momentsLoading || momentsFailed ? 4 : 0)
        }
        .padding(.horizontal, 16)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture {
            guard !momentsLoading else { return }
            showAllMoments = true
        }
    }

    private func momentStatusRow(text: String, showsRetry: Bool) -> some View {
        HStack(spacing: 7) {
            if momentsLoading {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 16, height: 16)
            } else if showsRetry {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
            }
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
        .contentShape(Rectangle())
        .onTapGesture {
            guard showsRetry else { return }
            Task { await loadMoments() }
        }
    }

    private var momentEmptyRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 16))
                .foregroundColor(OCTheme.secondaryText.opacity(0.75))
            Text(isFriend || isSelf ? "还没有发布动态" : "暂时无法查看对方的动态")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    private func momentRow(_ moment: Moment) -> some View {
        let images = momentImageURLs(moment, limit: 3)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 7) {
                Text(momentPreviewText(moment))
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        showAllMoments = true
                    }
                if !images.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(images.indices, id: \.self) { index in
                            Button {
                                openMomentViewer(moment, index: index)
                            } label: {
                                OCSquareRemoteImage(
                                    url: Endpoints.mediaURL(images[index]),
                                    displaySize: 56
                                )
                                .frame(width: 56, height: 56)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 8) {
                Text(TimeText.feed(moment.createdAt))
                    .font(.system(size: 10.5))
                    .foregroundColor(OCTheme.secondaryText)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.55))
            }
            .contentShape(Rectangle())
            .onTapGesture {
                showAllMoments = true
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func momentPreviewText(_ moment: Moment) -> String {
        let text = (moment.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { return text }
        let count = moment.images?.count ?? 0
        if count > 1 { return "分享了 \(count) 张图片" }
        return count == 1 ? "分享了一张图片" : "分享了一条动态"
    }

    private func momentImageURLs(_ moment: Moment, limit: Int) -> [String] {
        let images = (moment.images ?? []).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard limit > 0 else { return images }
        return Array(images.prefix(limit))
    }

    private func openMomentViewer(_ moment: Moment, index: Int) {
        let urls = momentImageURLs(moment, limit: 0).map { Endpoints.mediaURL($0) }
        guard !urls.isEmpty else { return }
        momentViewerItem = ImageViewerItem(urls: urls, initialIndex: index)
    }

    // MARK: - 操作

    @ViewBuilder
    private var actionArea: some View {
        if !isSelf {
            VStack(spacing: 9) {
                if isFriend {
                    OCPrimaryButton(title: openingChat ? "正在打开…" : "发消息", loading: openingChat) {
                        openChat()
                    }
                } else if isBlocked {
                    OCPrimaryButton(title: "已加入黑名单", enabled: false) {}
                    Text("解除黑名单后可重新添加好友。")
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                } else if requestPending {
                    waitingCard
                } else if requestsBlocked {
                    OCPrimaryButton(title: "对方已禁止加好友", enabled: false) {}
                    Text("对方关闭了好友申请入口，暂时无法添加。")
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                } else {
                    OCPrimaryButton(title: addButtonTitle) {
                        openAddSheet()
                    }
                    Text(addHintText)
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
    }

    private var addButtonTitle: String {
        switch friendAddMode {
        case "question": return "回答问题并添加"
        case "verify": return "填写验证消息"
        case "confirm": return "申请添加好友"
        default: return "添加到通讯录"
        }
    }

    private var addHintText: String {
        switch friendAddMode {
        case "question":
            return friendQuestion.isEmpty ? "对方开启了问题验证" : "需要回答对方的验证问题"
        case "verify":
            return "需要填写验证消息才能提交申请"
        case "confirm":
            return "申请提交后需要对方确认"
        default:
            return "发送好友申请后即可开始聊天"
        }
    }

    private var waitingCard: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.badge.checkmark")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(OCTheme.primary)
            Text("等待对方验证")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(OCTheme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(OCTheme.card)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(OCTheme.separator, lineWidth: 1))
    }

    private var addFriendSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if friendAddMode == "question" {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("对方的验证问题", systemImage: "questionmark.bubble.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(OCTheme.primaryDark)
                            Text(friendQuestion.isEmpty ? "对方未设置具体问题，可直接填写答案。" : friendQuestion)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(OCTheme.toastText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(OCTheme.toastFill)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(OCTheme.toastBorder, lineWidth: 1)
                        )

                        VStack(alignment: .leading, spacing: 6) {
                            Text("我的答案")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(OCTheme.secondaryText)
                            TextField("请输入问题答案", text: $friendAnswer)
                                .font(.system(size: 15))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .padding(12)
                                .background(OCTheme.fieldBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .onChange(of: friendAnswer) { value in
                                    if value.count > 100 {
                                        friendAnswer = String(value.prefix(100))
                                    }
                                }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(friendAddMode == "question" ? "验证消息（可选）" : "验证消息")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(OCTheme.secondaryText)
                        TextField("我是橘子聊用户", text: $requestMessage, axis: .vertical)
                            .font(.system(size: 15))
                            .lineLimit(2...4)
                            .padding(12)
                            .background(OCTheme.fieldBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .onChange(of: requestMessage) { value in
                                if value.count > 100 {
                                    requestMessage = String(value.prefix(100))
                                }
                            }
                    }

                    if let requestError {
                        OCFieldError(text: requestError)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text("好友申请将通过服务端发送，对方同意后自动创建单聊。")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(OCTheme.secondaryText)
                }
                .padding(20)
            }
            .background(OCTheme.background.ignoresSafeArea())
            .ocNavigationTitle("添加到通讯录")
            .ocHidesTabBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        showAddSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sendingRequest ? "发送中…" : "发送") {
                        sendRequest()
                    }
                    .fontWeight(.semibold)
                    .disabled(sendingRequest)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var remarkValue: String {
        let remark = (app.friendRemark(for: userId) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return remark.isEmpty ? "未设置" : remark
    }

    private var friendActionsCard: some View {
        OCSectionCard(corner: 22) {
            if isFriend {
                Button {
                    editRemark = app.friendRemark(for: userId) ?? ""
                    showRemarkAlert = true
                } label: {
                    actionRow(
                        icon: "pencil",
                        title: "设置备注",
                        value: remarkValue,
                        color: OCTheme.primary
                    )
                }
                .buttonStyle(.plain)

                OCRowDivider(leading: 52)
            }

            Button {
                if isBlocked {
                    showUnblockConfirm = true
                } else {
                    showBlockConfirm = true
                }
            } label: {
                actionRow(
                    icon: isBlocked ? "hand.raised.slash" : "hand.raised",
                    title: isBlocked ? "解除黑名单" : "加入黑名单",
                    value: "",
                    color: isBlocked ? OCTheme.secondaryText : OCTheme.danger,
                    destructive: !isBlocked
                )
            }
            .buttonStyle(.plain)
            .disabled(blocking)

            if isFriend {
                OCRowDivider(leading: 52)

                Button {
                    showDeleteFriendConfirm = true
                } label: {
                    actionRow(
                        icon: "trash",
                        title: "解除好友",
                        value: "",
                        color: OCTheme.danger,
                        destructive: true
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    private func actionRow(
        icon: String,
        title: String,
        value: String,
        color: Color,
        destructive: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(color)
                .frame(width: 24)
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(destructive ? OCTheme.danger : OCTheme.text)
            Spacer()
            if !value.isEmpty {
                Text(value)
                    .font(.system(size: 13))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText.opacity(0.55))
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
        .contentShape(Rectangle())
    }

    private func saveRemark() {
        let remark = editRemark.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                try await app.updateRemark(userId: userId, remark: remark)
                showRemarkAlert = false
                app.showToast("备注已保存")
            } catch {
                app.showToast((error as? ApiError)?.message ?? "保存失败")
            }
        }
    }

    private func deleteFriend() {
        Task {
            do {
                let conversationId = try await app.deleteFriend(userId: userId)
                detail?.isFriend = false
                if let conversationId, conversationId > 0 {
                    NotificationCenter.default.post(
                        name: .ocConversationRemoved,
                        object: nil,
                        userInfo: ["conversationId": conversationId]
                    )
                }
                app.showToast("已解除好友并清空本机聊天记录")
                dismiss()
            } catch {
                app.showToast((error as? ApiError)?.message ?? "解除好友失败")
            }
        }
    }

    private func load() async {
        if detail == nil {
            loading = true
        }
        errorText = nil
        do {
            var query: [String: String] = [:]
            if let groupId, groupId > 0 {
                query["groupId"] = "\(groupId)"
            }
            let response: UserDetail = try await APIClient.shared.get("/users/\(userId)", query: query)
            detail = response
            await loadBlockedState()
            await loadGroupDetail()
        } catch let error as ApiError {
            if error.code == "GROUP_MEMBERS_HIDDEN" {
                app.showToast(error.message)
                if detail == nil { errorText = "群成员信息已隐藏" }
            } else if detail == nil {
                errorText = error.message
            }
        } catch {
            if detail == nil { errorText = "网络异常，请稍后重试" }
        }
        loading = false
    }

    private func loadMoments() async {
        defer { momentsLoading = false }
        if moments.isEmpty {
            momentsLoading = true
        }
        momentsFailed = false
        do {
            let page = try await APIClient.shared.fetchUserMoments(userId: userId, limit: 6)
            moments = Array(page.moments.prefix(6))
        } catch {
            if moments.isEmpty {
                momentsFailed = true
            }
        }
    }

    private func loadBlockedState() async {
        guard !isSelf else { return }
        do {
            let response = try await APIClient.shared.fetchBlockedUsers()
            isBlocked = response.users.contains(where: { $0.id == userId })
        } catch {
            // 黑名单状态加载失败不阻塞资料展示。
        }
    }

    private func setBlocked(_ blocked: Bool) {
        guard !blocking else { return }
        blocking = true
        Task {
            do {
                if blocked {
                    let _: EmptyResponse = try await APIClient.shared.blockUser(userId: userId)
                    isBlocked = true
                    detail?.isFriend = false
                    await app.refreshFriends()
                    app.showToast("已加入黑名单")
                } else {
                    let _: EmptyResponse = try await APIClient.shared.unblockUser(userId: userId)
                    isBlocked = false
                    app.showToast("已解除黑名单")
                }
            } catch {
                app.showToast((error as? ApiError)?.message ?? (blocked ? "加入黑名单失败" : "解除黑名单失败"))
            }
            blocking = false
        }
    }

    // MARK: - 群成员管理

    private func loadGroupDetail() async {
        guard let groupId else { return }
        do {
            groupDetail = try await APIClient.shared.fetchGroupDetail(groupId: groupId)
        } catch {
            // 群资料拉取失败不影响个人资料展示。
        }
    }

    private func openAddSheet() {
        requestMessage = "我是橘子聊用户"
        friendAnswer = ""
        requestError = nil
        showAddSheet = true
    }

    private func sendRequest() {
        guard !sendingRequest else { return }
        let message = requestMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = friendAddMode
        let answer = friendAnswer.trimmingCharacters(in: .whitespacesAndNewlines)

        if mode == "question" && answer.isEmpty {
            requestError = "请填写验证问题的答案"
            return
        }
        if (mode == "verify" || mode == "confirm") && message.isEmpty {
            requestError = "请填写验证消息"
            return
        }

        sendingRequest = true
        requestError = nil
        Task {
            do {
                _ = try await app.sendFriendRequest(
                    to: userId,
                    message: message.isEmpty ? "我是橘子聊用户" : message,
                    answer: mode == "question" ? answer : nil
                )
                detail?.requestPending = true
                showAddSheet = false
                app.showToast("好友申请已发送")
            } catch let error as ApiError {
                switch error.code {
                case "FRIEND_REQUESTS_BLOCKED":
                    detail?.friendRequestsBlocked = true
                    showAddSheet = false
                    app.showToast("对方已禁止加好友")
                case "FRIEND_ANSWER_REQUIRED":
                    requestError = friendQuestion.isEmpty ? "请填写验证答案" : "答案不正确，请重新填写"
                case "REQUEST_EXISTS":
                    detail?.requestPending = true
                    showAddSheet = false
                    app.showToast("已有待处理的好友申请")
                case "ALREADY_FRIENDS":
                    detail?.isFriend = true
                    showAddSheet = false
                    app.showToast("你们已经是好友了")
                default:
                    requestError = error.message
                }
            } catch {
                requestError = "网络异常，请稍后重试"
            }
            sendingRequest = false
        }
    }

    private func openChat() {
        guard !openingChat else { return }
        openingChat = true
        Task {
            do {
                let response: ConversationResponse = try await APIClient.shared.post(
                    "/conversations/direct",
                    body: ["userId": userId]
                )
                app.upsertConversation(response.conversation)
                chatConversation = response.conversation
                showChat = true
            } catch {
                app.showToast((error as? ApiError)?.message ?? "打开失败")
            }
            openingChat = false
        }
    }
}
