import SwiftUI
import UIKit

/// 用户资料页：封面（左上返回 / 右上「更多」+ 群成员设置）→ 头像昵称卡 → 更多信息 → 动态 → 操作卡。
/// 结构与 `UserProfileScreen.kt` 逐段对应：封面 200 叠 236 高头像卡（左右 16、圆角 22、0.8 描边），
/// 三段顶部无额外留白（Android 用 Spacer(12) 分隔，这里用 LazyVStack(spacing: 12)）。
/// 「群成员设置」入口只在从群里点进头像时出现（groupId != nil），与 Android `ProfileCover.onSettings` 一致。
struct UserProfileView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let userId: Int
    /// 从群聊 / 成员管理 / 群成员设置进来时带上 groupId，右上角多一个齿轮入口。
    var groupId: Int? = nil

    @State private var user: User?
    @State private var isFriend = false
    @State private var requestPending = false
    @State private var friendRequestsBlocked = false
    @State private var friendAddMode = ""
    @State private var friendQuestion = ""
    @State private var blocked = false
    @State private var remark = ""
    @State private var loading = true
    @State private var errorText: String?
    @State private var submitting = false
    @State private var remarkDraft = ""
    @State private var showRemarkSheet = false
    @State private var showApplySheet = false
    @State private var applyMessage = ""
    @State private var showDeleteConfirm = false
    @State private var showBlockConfirm = false
    @State private var showUnblockConfirm = false
    @State private var showShareCard = false
    @State private var showReport = false
    @State private var showQuestionDialog = false
    @State private var menuOpen = false
    @State private var moments: [Moment] = []
    @State private var momentsLoading = false
    @State private var momentsError: String?
    @State private var showAllMoments = false
    @State private var chatRoute = false
    @State private var openingChat = false
    @State private var chatConversationId: Int?
    @State private var memberSettingsRoute = false

    private var meId: Int { app.me?.id ?? 0 }
    private var isSelf: Bool { userId > 0 && userId == meId }

    /// Android `ProfileCover.onSettings` 只在 groupId 非空时下发；
    /// 自己也要能进（改自己的群昵称），仅要求群 ID 有效。
    private var memberSettingsGroupId: Int? {
        guard let groupId, groupId > 0 else { return nil }
        return groupId
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if loading && user == nil {
                    OCLoadingView(text: "正在加载资料…")
                        .padding(.top, 70)
                } else if let errorText, user == nil {
                    OCErrorView(message: errorText, retry: { Task { await load() } })
                        .padding(.top, 50)
                } else if let user {
                    // Android 顺序：ProfileHero → 12 → ProfileInfoCard → 12 → ProfileMomentsCard → 12 → ProfileActionCard → 22
                    profileHero(user)
                    contactCard(user)
                    momentsCard
                    actionCard(user)
                    Color.clear.frame(height: 22)
                }
            }
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .overlay {
            if menuOpen {
                OCTopMenuOverlay(
                    isOpen: $menuOpen,
                    items: profileMenuItems,
                    topPadding: 52,
                    trailingPadding: 10
                )
            }
        }
        .task { await load() }
        .navigationDestination(isPresented: $showAllMoments) {
            UserMomentsView(userId: userId, name: user?.displayName ?? "", avatar: user?.avatar)
        }
        .navigationDestination(isPresented: $chatRoute) {
            chatDestination
        }
        .navigationDestination(isPresented: $memberSettingsRoute) {
            if let memberSettingsGroupId {
                GroupMemberSettingsView(groupId: memberSettingsGroupId, userId: userId)
            }
        }
        .sheet(isPresented: $showShareCard) {
            ShareFriendCardSheet(userId: userId, name: user?.displayName ?? "")
        }
        .sheet(isPresented: $showReport) {
            ReportUserSheet(userId: userId)
        }
        .overlay {
            // Android `InputDialog`：添加到通讯录 / 设置备注 均为 24 圆角弹窗，不是独立页。
            if showApplySheet {
                OCInputOverlay(
                    title: "添加到通讯录",
                    placeholder: "填写验证语",
                    initialValue: "我是橘子聊用户",
                    confirmText: "发送",
                    maxLength: 100,
                    onConfirm: { message in
                        showApplySheet = false
                        sendApply(answer: nil, message: message)
                    },
                    onDismiss: { showApplySheet = false }
                )
            }
            if showRemarkSheet {
                OCInputOverlay(
                    title: "设置备注",
                    placeholder: "输入备注名",
                    initialValue: remark,
                    confirmText: "保存",
                    maxLength: 20,
                    onConfirm: { value in
                        showRemarkSheet = false
                        remarkDraft = value
                        saveRemark()
                    },
                    onDismiss: { showRemarkSheet = false }
                )
            }
            if showQuestionDialog {
                FriendQuestionOverlay(
                    question: friendQuestion.isEmpty ? "对方设置了好友验证问题" : friendQuestion,
                    onDismiss: { showQuestionDialog = false },
                    onConfirm: { answer in
                        showQuestionDialog = false
                        sendApply(answer: answer)
                    }
                )
            }
            if showDeleteConfirm {
                OCConfirmOverlay(
                    title: "删除好友",
                    message: "删除后将解除好友关系并清空本机聊天记录。",
                    confirmText: "删除",
                    danger: true,
                    onConfirm: {
                        showDeleteConfirm = false
                        deleteFriend()
                    },
                    onDismiss: { showDeleteConfirm = false }
                )
            }
            if showBlockConfirm {
                OCConfirmOverlay(
                    title: "加入黑名单",
                    message: "拉黑后将解除好友关系，对方无法再给你发消息。",
                    confirmText: "拉黑",
                    danger: true,
                    onConfirm: {
                        showBlockConfirm = false
                        setBlocked(true)
                    },
                    onDismiss: { showBlockConfirm = false }
                )
            }
            if showUnblockConfirm {
                OCConfirmOverlay(
                    title: "解除黑名单",
                    message: "解除后你们仍不是好友，需要重新添加好友才能聊天。",
                    confirmText: "解除",
                    onConfirm: {
                        showUnblockConfirm = false
                        setBlocked(false)
                    },
                    onDismiss: { showUnblockConfirm = false }
                )
            }
        }
    }

    @ViewBuilder
    private var chatDestination: some View {
        if let conversationId = chatConversationId {
            ChatView(conversationId: conversationId, fallbackTitle: user?.displayName ?? "")
                .toolbar(.hidden, for: .tabBar)
        } else {
            OCLoadingView(text: "正在打开会话…")
        }
    }

    // MARK: - 封面 + 头像卡

    /// Android `ProfileHero`：整体 236 高，封面 200 居上，头像卡叠在下沿（左右 16）。
    private func profileHero(_ user: User) -> some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                profileCover(user)
                Spacer(minLength: 0)
            }
            HStack(spacing: 14) {
                OCAvatar(
                    url: user.avatar,
                    size: 78,
                    corner: 39,
                    name: user.displayName,
                    vipLevel: user.effectiveVipLevel,
                    pretty: user.isPretty
                )
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 5) {
                        Text(user.displayName)
                            .font(OCFont.bold(21))
                            .ocNameStyle(vipLevel: user.effectiveVipLevel, pretty: user.isPretty)
                            .lineLimit(1)
                        if user.effectiveVipLevel > 0 {
                            OCVipBadge(level: user.effectiveVipLevel)
                        }
                        if user.isPretty && !user.orangeNumber.isEmpty {
                            OCCompactPrettyBadge(number: user.orangeNumber)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 6) {
                        if user.online == true {
                            onlineTag
                        }
                        Text(summary(user))
                            .font(OCFont.regular(11.5))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(OCTheme.profileHeroBorder, lineWidth: 0.8)
            )
            .padding(.horizontal, 16)
        }
        .frame(height: 236, alignment: .bottom)
    }

    /// Android `ProfileCover`：200 高三段暖橙渐变 + 三处圆形光斑；
    /// 左上返回、右上「更多」（分享名片 / 举报）、其右侧「群成员设置」齿轮（仅带 groupId 时）、居中「详细资料」。
    private func profileCover(_ user: User) -> some View {
        ZStack(alignment: .top) {
            Rectangle().fill(OCTheme.profileCoverGradient)
            GeometryReader { proxy in
                let width = proxy.size.width
                let height = proxy.size.height
                Circle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: width * 1.04, height: width * 1.04)
                    .position(x: width * 0.92, y: -height * 0.10)
                Circle()
                    .fill(Color(hex: 0xFFF1D8).opacity(0.14))
                    .frame(width: width * 0.60, height: width * 0.60)
                    .position(x: width * 0.06, y: height * 0.92)
                Circle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: width * 0.44, height: width * 0.44)
                    .position(x: width * 0.72, y: height * 0.86)
            }

            Text("详细资料")
                .font(OCFont.medium(16))
                .foregroundColor(OCTheme.card)
                .frame(maxWidth: .infinity)
                .padding(.top, 16)

            HStack(spacing: 4) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(OCFont.semibold(19))
                        .foregroundColor(OCTheme.card)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
                Spacer(minLength: 0)

                // Android `ProfileCover`：MoreVert 在左，Settings 齿轮在其右侧。
                Button {
                    menuOpen = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(OCFont.regular(20))
                        .foregroundColor(OCTheme.card)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("更多")

                if memberSettingsGroupId != nil {
                    Button {
                        memberSettingsRoute = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(OCFont.regular(20))
                            .foregroundColor(OCTheme.card)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("群成员设置")
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)
        }
        .frame(height: 200)
        .clipped()
    }

    /// Android `DropdownMenu` 的两项：分享名片（橙）、举报（红，自己时不出现）。
    /// 服务端只允许分享自己或好友的名片，非好友不展示该入口。
    private var profileMenuItems: [OCTopMenuItem] {
        var items: [OCTopMenuItem] = []
        if isSelf || isFriend {
            items.append(
                OCTopMenuItem(title: "分享名片", symbol: "square.and.arrow.up", tint: OCTheme.orange) {
                    showShareCard = true
                }
            )
        }
        if !isSelf {
            items.append(
                OCTopMenuItem(title: "举报", symbol: "exclamationmark.triangle", tint: OCTheme.danger) {
                    showReport = true
                }
            )
        }
        return items
    }

    private var onlineTag: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(OCTheme.online)
                .frame(width: 5, height: 5)
            Text("在线")
                .font(OCFont.regular(10))
                .foregroundColor(OCTheme.onlineText)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(OCTheme.online.opacity(0.10))
        .clipShape(Capsule())
    }

    private func summary(_ user: User) -> String {
        var bits: [String] = []
        let gender = user.genderText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !gender.isEmpty { bits.append(gender) }
        let region = (user.region ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !region.isEmpty { bits.append(region) }
        let signature = (user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !signature.isEmpty { bits.append(signature) }
        return bits.isEmpty ? "这个人很懒，什么都没写" : bits.joined(separator: " · ")
    }

    // MARK: - 更多信息

    /// Android `ProfileInfoCard`：圆角 18、内边距 16/15，标题 14 SemiBold，
    /// 三行「橘子号 / 性别 / 地区」行距 9，随后 0.5 分割线 + 个性签名。
    private func contactCard(_ user: User) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("更多信息")
                .font(OCFont.semibold(14))
                .foregroundColor(OCTheme.text)

            infoLine(label: "橘子号", top: 11) {
                HStack(spacing: 7) {
                    Button {
                        UIPasteboard.general.string = user.orangeNumber
                        app.showToast("橘子号已复制")
                    } label: {
                        HStack(spacing: 4) {
                            Text(user.orangeNumber.isEmpty ? "—" : user.orangeNumber)
                                .font(OCFont.regular(13))
                                .foregroundColor(OCTheme.text)
                            Image(systemName: "doc.on.doc")
                                .font(OCFont.regular(12))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(user.orangeNumber.isEmpty)

                    if user.isPretty {
                        Text("靓号")
                            .font(OCFont.medium(10))
                            .foregroundColor(OCTheme.orangeDeep)
                    }
                }
            }

            infoLine(label: "性别", top: 9) {
                Text(user.genderText.isEmpty ? "保密" : user.genderText)
                    .font(OCFont.regular(13))
                    .foregroundColor(user.genderText.isEmpty ? OCTheme.secondaryText : OCTheme.text)
            }

            infoLine(label: "地区", top: 9) {
                Text(regionText(user))
                    .font(OCFont.regular(13))
                    .foregroundColor((user.region ?? "").isEmpty ? OCTheme.secondaryText : OCTheme.text)
            }

            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
                .padding(.top, 12)

            Text("个性签名")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.top, 10)

            Text(signatureText(user))
                .font(OCFont.regular(14))
                .foregroundColor(signatureText(user).isEmpty ? OCTheme.secondaryText : OCTheme.text)
                .lineSpacing(21 - 14 - 2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 5)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func infoLine<Content: View>(
        label: String,
        top: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .font(OCFont.regular(12))
                .foregroundColor(OCTheme.secondaryText)
                .frame(width: 58, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
        .padding(.top, top)
    }

    private func regionText(_ user: User) -> String {
        let value = (user.region ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "未设置" : value
    }

    private func signatureText(_ user: User) -> String {
        let value = (user.signature ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "这个人很懒，什么都没写" : value
    }

    // MARK: - 动态

    /// Android `ProfileMomentsCard`：标题「动态」+ 「查看全部」+ 15 箭头，下 10 展示最近 6 条。
    private var momentsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                showAllMoments = true
            } label: {
                HStack(spacing: 0) {
                    Text("动态")
                        .font(OCFont.semibold(14))
                        .foregroundColor(OCTheme.text)
                    Spacer(minLength: 0)
                    Text("查看全部")
                        .font(OCFont.regular(11.5))
                        .foregroundColor(OCTheme.secondaryText)
                    Image(systemName: "chevron.right")
                        .font(OCFont.semibold(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(width: 15)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 0) {
                if momentsLoading && moments.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.65)
                        Text("加载中…")
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .padding(.top, 10)
                } else if let momentsError, moments.isEmpty {
                    HStack(spacing: 8) {
                        Text(momentsError)
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.secondaryText)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Button("重试") {
                            Task { await loadMoments() }
                        }
                        .font(OCFont.medium(12))
                        .foregroundColor(OCTheme.orange)
                    }
                    .padding(.top, 10)
                } else if moments.isEmpty {
                    Text("还没有发布动态")
                        .font(OCFont.regular(12.5))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.top, 10)
                } else {
                    VStack(spacing: 12) {
                        ForEach(moments) { moment in
                            momentPreview(moment)
                        }
                    }
                    .padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// Android `MomentPreviewRow`：正文 13/行高 19（最多 2 行）+ 最多 3 张 56 方图（间距 5、圆角 8）+ 15 箭头。
    private func momentPreview(_ moment: Moment) -> some View {
        Button {
            showAllMoments = true
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    let text = moment.displayText
                    if !text.isEmpty {
                        Text(text)
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.text)
                            .lineSpacing(19 - 13 - 2)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !moment.images.isEmpty {
                        HStack(spacing: 5) {
                            ForEach(Array(moment.images.prefix(3).enumerated()), id: \.offset) { pair in
                                AsyncImage(url: Endpoints.mediaURL(pair.element)) { phase in
                                    if let image = phase.image {
                                        image.resizable().scaledToFill()
                                    } else {
                                        OCTheme.background
                                    }
                                }
                                .frame(width: 56, height: 56)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                        .padding(.top, text.isEmpty ? 0 : 6)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(OCFont.semibold(12))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 15)
            }
            .padding(.vertical, 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 操作卡

    /// Android `ProfileActionCard`：圆角 18、内边距 14；自己 → 编辑资料；好友 → 发消息 + 设置备注，分割线 + 删除好友；
    /// 等待验证 / 禁止加好友 / 添加好友（含问题提示与说明）；最后是黑名单入口（仅非群内场景）。
    private func actionCard(_ user: User) -> some View {
        VStack(spacing: 0) {
            if isSelf {
                primaryButton("编辑资料") { app.showToast("请在「我的」页编辑资料") }
            } else if isFriend {
                HStack(spacing: 10) {
                    primaryButton("发消息", loading: openingChat) { openChat() }
                    outlineButton("设置备注") {
                        remarkDraft = remark
                        showRemarkSheet = true
                    }
                }
                Rectangle()
                    .fill(OCTheme.separator)
                    .frame(height: 0.5)
                    .padding(.top, 6)
                Button {
                    showDeleteConfirm = true
                } label: {
                    Text("删除好友")
                        .font(OCFont.medium(14))
                        .foregroundColor(OCTheme.danger)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if requestPending {
                Text("等待验证")
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(OCTheme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
            } else if friendRequestsBlocked {
                Text("对方已禁止加好友")
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(OCTheme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
                Text("对方关闭了好友申请，暂时无法添加")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 9)
            } else {
                let questionMode = friendAddMode == "question"
                primaryButton(questionMode ? "回答问题并添加" : "添加到通讯录") {
                    if questionMode {
                        showQuestionDialog = true
                    } else {
                        applyMessage = "我是橘子聊用户"
                        showApplySheet = true
                    }
                }
                if questionMode {
                    HStack(alignment: .center, spacing: 6) {
                        Image(systemName: "questionmark.circle")
                            .font(OCFont.regular(14))
                            .foregroundColor(OCTheme.pretty)
                        Text(friendQuestion.isEmpty ? "对方设置了好友验证问题" : friendQuestion)
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.text)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(OCTheme.prettySoft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.top, 9)
                }
                Text(addHint)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 9)
            }

            // Android：`showBlock && !isSelf`，群内进入（groupId != nil）时不展示黑名单入口。
            if groupId == nil && !isSelf {
                Rectangle()
                    .fill(OCTheme.separator)
                    .frame(height: 0.5)
                Button {
                    if blocked {
                        showUnblockConfirm = true
                    } else {
                        showBlockConfirm = true
                    }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "hand.raised")
                            .font(OCFont.regular(17))
                            .foregroundColor(blocked ? OCTheme.secondaryText : OCTheme.danger)
                        Text(blocked ? "解除黑名单" : "加入黑名单")
                            .font(OCFont.medium(14))
                            .foregroundColor(blocked ? OCTheme.text : OCTheme.danger)
                        Spacer(minLength: 0)
                        Text(blocked ? "解除后仍需重新添加好友" : "拉黑后解除好友关系")
                            .font(OCFont.regular(11))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var addHint: String {
        switch friendAddMode {
        case "verify": return "对方会收到你的验证信息，通过后即可聊天"
        case "confirm": return "发送申请后需要对方确认才能成为好友"
        case "question": return "回答正确后即可发送好友申请"
        default: return "对方允许任何人添加，发送申请即可"
        }
    }

    private func primaryButton(_ title: String, loading: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                OCTheme.gradient
                if submitting || loading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else {
                    Text(title)
                        .font(OCFont.semibold(15))
                        .foregroundColor(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(submitting || loading)
    }

    private func outlineButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(OCFont.medium(15))
                .foregroundColor(OCTheme.orangeDeep)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .overlay(
                    RoundedRectangle(cornerRadius: 25, style: .continuous)
                        .stroke(OCTheme.orange.opacity(0.55), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 数据

    private func load() async {
        if user == nil { loading = true }
        do {
            let detail: UserDetail = try await APIClient.shared.get(Endpoints.Path.user(userId))
            user = detail.user
            isFriend = detail.isFriend ?? app.friends.contains { $0.user.id == userId }
            requestPending = detail.requestPending ?? false
            friendRequestsBlocked = detail.friendRequestsBlocked ?? false
            friendAddMode = detail.friendAddMode ?? ""
            friendQuestion = detail.friendQuestion ?? ""
            if isFriend {
                let cached = app.friends.first(where: { $0.user.id == userId })?.remark ?? ""
                remark = cached.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // Android 仅在非群内场景查询黑名单状态。
            blocked = groupId == nil ? await loadBlockedState() : false
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
        await loadMoments()
    }

    private func loadBlockedState() async -> Bool {
        do {
            let response: BlockedUsersResponse = try await APIClient.shared.get("/users/blocked")
            return response.blocked.contains { $0.id == userId }
        } catch {
            return blocked
        }
    }

    private func loadMoments() async {
        guard !momentsLoading else { return }
        momentsLoading = true
        do {
            let page: UserMomentsPage = try await APIClient.shared.get(
                Endpoints.Path.userMoments(userId),
                query: ["limit": "6"]
            )
            moments = Array(page.moments.prefix(6))
            momentsError = nil
        } catch {
            momentsError = OCPageError.text(of: error)
        }
        momentsLoading = false
    }

    private func openChat() {
        guard !openingChat else { return }
        if let existing = app.conversations.first(where: { !$0.isGroup && $0.peerId == userId }) {
            chatConversationId = existing.id
            chatRoute = true
            return
        }
        openingChat = true
        Task {
            do {
                let conversation = try await app.openDirectConversation(userId: userId)
                chatConversationId = conversation.id
                chatRoute = true
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            openingChat = false
        }
    }

    /// Android：普通添加走「验证语」弹窗；问题模式先回答再发送，验证语固定「我是橘子聊用户」。
    private func sendApply(answer: String?, message: String? = nil) {
        guard !submitting else { return }
        let text = (answer ?? message ?? applyMessage).trimmingCharacters(in: .whitespacesAndNewlines)
        if friendAddMode == "question", text.isEmpty {
            app.showToast("请填写验证答案")
            return
        }
        submitting = true
        Task {
            do {
                if friendAddMode == "question" {
                    _ = try await app.sendFriendRequest(to: userId, message: "我是橘子聊用户", answer: text)
                } else {
                    _ = try await app.sendFriendRequest(to: userId, message: text)
                }
                requestPending = true
                showApplySheet = false
                app.showToast("好友申请已发送")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            submitting = false
        }
    }

    private func saveRemark() {
        guard !submitting else { return }
        let value = remarkDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        submitting = true
        Task {
            do {
                var body: APIClient.JSONBody = [:]
                body["remark"] = value
                let _: EmptyResponse = try await APIClient.shared.patch(
                    Endpoints.Path.friend(userId),
                    body: body
                )
                remark = value
                showRemarkSheet = false
                await app.refreshFriends()
                app.showToast("备注已保存")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            submitting = false
        }
    }

    private func deleteFriend() {
        Task {
            do {
                let response: FriendDeleteResponse = try await APIClient.shared.delete(
                    Endpoints.Path.friend(userId)
                )
                let ids = [response.conversationId, chatConversationId].compactMap { $0 }
                for id in ids where id > 0 {
                    app.removeConversation(id: id)
                }
                isFriend = false
                await app.refreshFriends()
                await app.refreshConversations()
                app.showToast("已删除好友")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func setBlocked(_ value: Bool) {
        Task {
            do {
                if value {
                    let _: EmptyResponse = try await APIClient.shared.post("/users/\(userId)/block")
                } else {
                    let _: EmptyResponse = try await APIClient.shared.delete("/users/\(userId)/block")
                }
                blocked = value
                if value {
                    isFriend = false
                    requestPending = false
                }
                // 拉黑会解除好友关系（服务端 users.js 已做），必须同步刷新通讯录好友列表。
                await app.refreshFriends()
                await app.refreshConversations()
                app.showToast(value ? "已加入黑名单" : "已解除黑名单")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }
}

// MARK: - 好友验证问题弹窗

/// Android `FriendQuestionDialog`：标题 18 Bold + OrangeSoft 问题框 + 输入框 + 取消 / 发送申请。
struct FriendQuestionOverlay: View {
    let question: String
    let onDismiss: () -> Void
    let onConfirm: (String) -> Void

    @State private var answer = ""

    private var trimmed: String {
        answer.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            OCTheme.dialogScrim
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }
            OCDialogCard {
                Text("回答问题")
                    .font(OCFont.bold(18))
                    .foregroundColor(OCTheme.text)
                VStack(alignment: .leading, spacing: 3) {
                    Text("验证问题")
                        .font(OCFont.medium(10.5))
                        .foregroundColor(OCTheme.orangeDeep)
                    Text(question)
                        .font(OCFont.regular(14))
                        .foregroundColor(OCTheme.text)
                        .lineSpacing(20 - 14 - 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(OCTheme.orangeSoft)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.top, 12)

                OCInputField(
                    placeholder: "输入你的答案",
                    text: $answer,
                    submitLabel: .done,
                    onSubmit: { if !trimmed.isEmpty { onConfirm(trimmed) } }
                )
                .padding(.top, 12)

                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    OCDialogActionButton(title: "取消", action: onDismiss)
                    OCDialogActionButton(
                        title: "发送申请",
                        primary: true,
                        enabled: !trimmed.isEmpty,
                        action: { onConfirm(trimmed) }
                    )
                }
                .padding(.top, 16)
            }
        }
    }
}

// MARK: - 分享名片

/// 分享个人名片：选好友 → POST /users/{id}/share，逐条统计成功/失败。
/// 对齐 Android `ShareFriendCardDialog`：22 圆角弹窗、标题 18 Bold、复选框 + 38 头像、底部已选计数 + 取消/分享。
struct ShareFriendCardSheet: View {
    @EnvironmentObject private var app: AppState
    let userId: Int
    let name: String

    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<Int>()
    @State private var sending = false
    @State private var maxCount = 10
    @State private var loaded = false

    private var friends: [Friend] {
        app.friends.filter { $0.user.id != userId }
    }

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "分享好友名片", onBack: { dismiss() })
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text("选择好友，名片会以卡片消息发送给对方")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                    if friends.isEmpty {
                        Text("还没有可分享的好友")
                            .font(OCFont.regular(13))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 60)
                    } else {
                        ForEach(friends) { friend in
                            Button {
                                toggle(friend.user.id)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(
                                        systemName: selected.contains(friend.user.id)
                                            ? "checkmark.square.fill"
                                            : "square"
                                    )
                                    .font(OCFont.regular(19))
                                    .foregroundColor(
                                        selected.contains(friend.user.id)
                                            ? OCTheme.orange
                                            : OCTheme.secondaryText
                                    )
                                    OCAvatar(
                                        url: friend.user.avatar,
                                        size: 38,
                                        corner: 11,
                                        name: friend.displayName
                                    )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(friend.displayName)
                                            .font(OCFont.medium(14))
                                            .foregroundColor(OCTheme.text)
                                            .lineLimit(1)
                                        let signature = (friend.user.signature ?? "")
                                            .trimmingCharacters(in: .whitespacesAndNewlines)
                                        if !signature.isEmpty {
                                            Text(signature)
                                                .font(OCFont.regular(10))
                                                .foregroundColor(OCTheme.secondaryText)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            OCRowDivider(inset: 16)
                        }
                    }
                }
                .padding(.bottom, 14)
            }
            bottomBar
        }
        .background(OCTheme.background)
        .task {
            guard !loaded else { return }
            loaded = true
            if let config: PublicConfig = try? await APIClient.shared.get(Endpoints.Path.config),
               config.groupShareMaxCount > 0 {
                maxCount = min(max(config.groupShareMaxCount, 1), 50)
            }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Text("已选 \(selected.count)/\(maxCount)")
                .font(OCFont.regular(12))
                .foregroundColor(selected.count >= maxCount ? OCTheme.danger : OCTheme.secondaryText)
            Spacer(minLength: 0)
            Button {
                dismiss()
            } label: {
                Text("取消")
                    .font(OCFont.regular(14))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(sending)
            Button {
                share()
            } label: {
                Text(sending ? "分享中…" : "分享")
                    .font(OCFont.semibold(14))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(
                        selected.isEmpty || sending
                            ? OCTheme.orange.opacity(0.45)
                            : OCTheme.orange
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(selected.isEmpty || sending)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(OCTheme.card)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private func toggle(_ userId: Int) {
        if selected.contains(userId) {
            selected.remove(userId)
        } else if selected.count >= maxCount {
            app.showToast("最多选择 \(maxCount) 位好友")
        } else {
            selected.insert(userId)
        }
    }

    private func share() {
        guard !selected.isEmpty, !sending else { return }
        sending = true
        Task {
            do {
                var body: APIClient.JSONBody = [:]
                body["userIds"] = Array(selected)
                let response: ShareCardResponse = try await APIClient.shared.post(
                    Endpoints.Path.userShare(userId),
                    body: body
                )
                let sent = response.sentCount ?? selected.count
                if response.failedCount > 0 {
                    app.showToast("已分享给 \(sent) 位好友，\(response.failedCount) 位分享失败")
                } else {
                    app.showToast("已分享给 \(sent) 位好友")
                }
                dismiss()
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            sending = false
        }
    }
}

// MARK: - 举报用户

/// 举报用户：单选预设理由 + 选填补充说明，POST /users/{id}/report。
struct ReportUserSheet: View {
    @EnvironmentObject private var app: AppState
    let userId: Int

    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var detail = ""
    @State private var submitting = false
    @State private var errorText: String?

    private let reasons = ["色情低俗", "诈骗欺诈", "骚扰辱骂", "违法违规", "其他"]

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "举报用户", onBack: { if !submitting { dismiss() } })
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("请选择举报原因，可补充说明")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)

                    ForEach(reasons, id: \.self) { item in
                        Button {
                            reason = item
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill(reason == item ? OCTheme.orange : Color.clear)
                                        .frame(width: 18, height: 18)
                                        .overlay(
                                            Circle().stroke(
                                                reason == item ? Color.clear : OCTheme.separator,
                                                lineWidth: 1.5
                                            )
                                        )
                                    if reason == item {
                                        Image(systemName: "checkmark")
                                            .font(OCFont.bold(11))
                                            .foregroundColor(.white)
                                    }
                                }
                                Text(item)
                                    .font(reason == item ? OCFont.semibold(15) : OCFont.regular(15))
                                    .foregroundColor(OCTheme.text)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    TextEditor(text: $detail)
                        .font(OCFont.bodyMedium)
                        .foregroundColor(OCTheme.text)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 88, maxHeight: 110)
                        .padding(8)
                        .background(OCTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous)
                                .stroke(OCTheme.separator, lineWidth: 1)
                        )
                        .onChange(of: detail) { value in
                            if value.count > 200 { detail = String(value.prefix(200)) }
                        }

                    Text("\(detail.count)/200")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)

                    if let errorText {
                        Text(errorText)
                            .font(OCFont.regular(12))
                            .foregroundColor(OCTheme.danger)
                    }

                    OCPrimaryButton(
                        title: "提交举报",
                        loading: submitting,
                        enabled: !reason.isEmpty && !submitting,
                        action: submit
                    )
                    .padding(.top, 4)
                }
                .padding(20)
            }
        }
        .background(OCTheme.background)
    }

    private func submit() {
        guard !reason.isEmpty, !submitting else { return }
        submitting = true
        errorText = nil
        Task {
            do {
                var body: APIClient.JSONBody = [:]
                body["reason"] = reason
                body["detail"] = detail.trimmingCharacters(in: .whitespacesAndNewlines)
                let _: EmptyResponse = try await APIClient.shared.post(
                    Endpoints.Path.userReport(userId),
                    body: body
                )
                app.showToast("已提交，我们会尽快处理")
                dismiss()
            } catch {
                let apiError = error as? APIClientError
                if apiError?.code == "ALREADY_REPORTED" {
                    app.showToast("你已经举报过了")
                    dismiss()
                } else {
                    errorText = OCPageError.text(of: error)
                }
            }
            submitting = false
        }
    }
}

// MARK: - 接口模型

struct UserMomentsPage: Decodable {
    var moments: [Moment] = []
    var hasMore: Bool = false

    private enum CodingKeys: String, CodingKey { case moments, hasMore }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        moments = (try? c.decodeIfPresent([Moment].self, forKey: .moments)) ?? []
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
    }
}

struct ShareCardResponse: Decodable {
    var sentCount: Int?
    var failedCount: Int

    private enum CodingKeys: String, CodingKey { case sent, sentCount, failed }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else {
            sentCount = nil
            failedCount = 0
            return
        }
        let sent = (try? c.decodeIfPresent(Int.self, forKey: .sent)) ?? nil
        let override = (try? c.decodeIfPresent(Int.self, forKey: .sentCount)) ?? nil
        sentCount = override ?? sent
        let failedIds = (try? c.decodeIfPresent([Int].self, forKey: .failed)) ?? nil
        failedCount = failedIds?.count ?? 0
    }
}

