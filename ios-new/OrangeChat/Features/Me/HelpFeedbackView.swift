import SwiftUI
import PhotosUI
import UIKit

private struct HelpFAQ: Identifiable {
    let question: String
    let answer: String

    var id: String { question }
}

/// 帮助与反馈：FAQ、意见反馈（最多 6 张图）、我的反馈、联系客服 / 邮箱。
struct HelpFeedbackView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openURL) private var openURL

    @State private var expandedFAQ: Int?
    @State private var content = ""
    @State private var pickedImages: [UIImage] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var submitting = false
    @State private var formError: String?

    @State private var feedbacks: [FeedbackItem] = []
    @State private var feedbackLoading = true
    @State private var feedbackError: String?
    @State private var hasMore = false
    @State private var loadingMore = false

    @State private var supportLoading = false
    @State private var supportConversationId: Int?

    private let feedbackEmail = "3251447647@qq.com"
    private let maxContentLength = 1000
    private let maxImages = 6
    private let pageSize = 20

    private let faqs: [HelpFAQ] = [
        HelpFAQ(
            question: "消息收发异常怎么办？",
            answer: "请先检查网络是否正常，下拉刷新会话列表。发送失败的消息可点击重试；离线期间的消息会在重新连接后自动同步。"
        ),
        HelpFAQ(
            question: "消息可以在多久内撤回？",
            answer: "自己发送的消息可在 2 分钟内撤回，超过时限将无法撤回。撤回后对方会话中的消息会同步移除。"
        ),
        HelpFAQ(
            question: "群聊人数上限是多少？",
            answer: "普通群最多 200 人；超级群按会员等级为 1000–2000 人；至尊群最多 5000 人。具体上限以创建群时显示为准。"
        ),
        HelpFAQ(
            question: "靓号和会员如何购买？",
            answer: "进入「我的 - 资产与商城」即可选购靓号或开通会员。会员享受专属徽章、昵称色、好友与群容量提升；靓号可获得专属红色昵称与号码徽章。"
        ),
        HelpFAQ(
            question: "如何保护账号安全？",
            answer: "不要向他人透露账号密码或验证码，不要安装非官方渠道的安装包。在公共设备登录后请及时退出，发现异常请立即修改密码并联系我们。"
        )
    ]

    private var customerServiceAvailable: Bool {
        app.publicConfig?.customerServiceAvailable == true
    }

    private var canSubmit: Bool {
        !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && content.count <= maxContentLength
            && pickedImages.count <= maxImages
            && !submitting
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                faqCard
                composerCard
                feedbackListCard
                contactCard
                Text("橘子聊 v\(AppInfo.shortVersion)")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .padding(.top, 10)
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 14)
        }
        .background(OCTheme.background)
        .navigationTitle("帮助与反馈")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await loadFeedbacks(reset: true) }
        .task {
            await app.loadPublicConfig()
            await loadFeedbacks(reset: true)
        }
        .onChange(of: pickerItems) { _ in
            loadPickedImages()
        }
    }

    // MARK: - FAQ

    private var faqCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(text: "常见问题")
            OCSectionCard {
                VStack(spacing: 0) {
                    ForEach(Array(faqs.enumerated()), id: \.offset) { index, item in
                        Button {
                            expandedFAQ = expandedFAQ == index ? nil : index
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 8) {
                                    Text(item.question)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(OCTheme.text)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 6)
                                    Image(systemName: expandedFAQ == index ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(OCTheme.tertiaryText)
                                }
                                if expandedFAQ == index {
                                    Text(item.answer)
                                        .font(.system(size: 12.5))
                                        .foregroundColor(OCTheme.secondaryText)
                                        .lineSpacing(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index != faqs.count - 1 { OCDivider() }
                    }
                }
            }
        }
    }

    // MARK: - 提交反馈

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionTitle(text: "意见反馈")
            OCSectionCard {
                VStack(alignment: .leading, spacing: 10) {
                    ZStack(alignment: .topLeading) {
                        if content.isEmpty {
                            Text("请描述你遇到的问题或建议…")
                                .font(.system(size: 14))
                                .foregroundColor(OCTheme.tertiaryText)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 10)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $content)
                            .font(.system(size: 14))
                            .foregroundColor(OCTheme.text)
                            .scrollContentBackground(.hidden)
                            .background(Color.clear)
                            .frame(minHeight: 110)
                            .onChange(of: content) { value in
                                if value.count > maxContentLength {
                                    content = String(value.prefix(maxContentLength))
                                }
                                formError = nil
                            }
                    }
                    .padding(4)
                    .background(OCTheme.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    HStack {
                        Text("可附最多 \(maxImages) 张图片")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.secondaryText)
                        Spacer()
                        Text("\(content.count)/\(maxContentLength)")
                            .font(.system(size: 11))
                            .foregroundColor(content.count >= maxContentLength ? OCTheme.danger : OCTheme.secondaryText)
                    }

                    imagePickerGrid

                    if let formError {
                        Text(formError)
                            .font(.system(size: 12))
                            .foregroundColor(OCTheme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    OCPrimaryButton(
                        title: submitting ? "提交中…" : "提交反馈",
                        loading: submitting,
                        enabled: canSubmit,
                        action: submitFeedback
                    )
                }
                .padding(14)
            }
        }
    }

    private var imagePickerGrid: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
            spacing: 8
        ) {
            ForEach(Array(pickedImages.enumerated()), id: \.offset) { index, image in
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 88)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Button {
                        guard index < pickedImages.count else { return }
                        pickedImages.remove(at: index)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 20, height: 20)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(4)
                }
            }
            if pickedImages.count < maxImages {
                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: maxImages - pickedImages.count,
                    matching: .images
                ) {
                    VStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 20, weight: .light))
                        Text("添加图片")
                            .font(.system(size: 10))
                    }
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(height: 88)
                    .frame(maxWidth: .infinity)
                    .background(OCTheme.fieldBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    // MARK: - 我的反馈

    private var feedbackListCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(text: "我的反馈")
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                if feedbackLoading {
                    ProgressView().scaleEffect(0.7)
                } else if !feedbacks.isEmpty {
                    Text("共 \(feedbacks.count) 条")
                        .font(.system(size: 11.5))
                        .foregroundColor(OCTheme.tertiaryText)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 6)

            OCSectionCard {
                VStack(spacing: 0) {
                    if feedbackLoading && feedbacks.isEmpty {
                        OCLoadingView()
                    } else if let feedbackError, feedbacks.isEmpty {
                        VStack(spacing: 8) {
                            Text(feedbackError)
                                .font(.system(size: 12))
                                .foregroundColor(OCTheme.secondaryText)
                                .multilineTextAlignment(.center)
                            Button("重试") { Task { await loadFeedbacks(reset: true) } }
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(OCTheme.primary)
                        }
                        .padding(.vertical, 20)
                    } else if feedbacks.isEmpty {
                        OCEmptyState(icon: "tray", title: "还没有提交过反馈")
                    } else {
                        ForEach(feedbacks) { item in
                            feedbackRow(item)
                                .onAppear {
                                    if item.id == feedbacks.last?.id, hasMore, !loadingMore {
                                        Task { await loadMore() }
                                    }
                                }
                            if item.id != feedbacks.last?.id { OCDivider() }
                        }
                        if loadingMore {
                            OCLoadingView(text: "加载中…")
                        } else if !hasMore {
                            Text("没有更多了")
                                .font(.system(size: 11))
                                .foregroundColor(OCTheme.tertiaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                    }
                }
            }
        }
    }

    private func feedbackRow(_ item: FeedbackItem) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(TimeText.messageSeparator(item.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 6)
                Text(item.statusTitle)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(statusColor(item).0)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(statusColor(item).1)
                    .clipShape(Capsule())
            }
            Text(item.content)
                .font(.system(size: 14))
                .foregroundColor(OCTheme.text)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)

            if !item.images.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(item.images.prefix(3).enumerated()), id: \.offset) { _, url in
                        AsyncImage(url: Endpoints.mediaURL(url)) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                OCTheme.fieldBackground
                            }
                        }
                        .frame(width: 52, height: 52)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    if item.images.count > 3 {
                        Text("+\(item.images.count - 3)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(width: 40, height: 52)
                    }
                }
            }

            if item.hasReply {
                VStack(alignment: .leading, spacing: 4) {
                    Text("管理员回复")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(OCTheme.primaryDark)
                    Text(item.replyText)
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(OCTheme.primary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusColor(_ item: FeedbackItem) -> (Color, Color) {
        switch item.statusKey {
        case "replied", "resolved", "answered", "done", "handled":
            return (OCTheme.goldDeep, OCTheme.gold.opacity(0.14))
        case "processing", "reviewing", "in_progress":
            return (OCTheme.primary, OCTheme.primary.opacity(0.12))
        case "closed", "rejected":
            return (OCTheme.secondaryText, OCTheme.fieldBackground)
        default:
            return (OCTheme.primaryDark, OCTheme.primary.opacity(0.1))
        }
    }

    // MARK: - 联系我们

    private var contactCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionTitle(text: "联系我们")
            OCSectionCard {
                VStack(spacing: 0) {
                    if customerServiceAvailable {
                        supportRow
                        OCDivider()
                    }
                    HStack(spacing: 12) {
                        OCIconTile(icon: "envelope.fill", size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("反馈邮箱")
                                .font(.system(size: 11.5))
                                .foregroundColor(OCTheme.secondaryText)
                            Text(feedbackEmail)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(OCTheme.primaryDark)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Button("复制") {
                            UIPasteboard.general.string = feedbackEmail
                            app.showToast("反馈邮箱已复制")
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(OCTheme.primary)
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 58)
                    OCDivider()
                    Button {
                        openMail()
                    } label: {
                        OCIconRow(icon: "paperplane.fill", title: "发送反馈邮件")
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("反馈时请附上版本号、机型和问题截图，方便我们尽快定位。")
                .font(.system(size: 11))
                .foregroundColor(OCTheme.secondaryText)
                .padding(.horizontal, 4)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var supportRow: some View {
        if let id = supportConversationId, id > 0 {
            NavigationLink {
                ChatView(conversationId: id)
            } label: {
                OCIconRow(icon: "headphones", title: "进入客服会话", subtitle: "在线客服已接入")
            }
            .buttonStyle(.plain)
        } else {
            Button {
                openSupport()
            } label: {
                OCIconRow(
                    icon: "headphones",
                    title: supportLoading ? "正在连接客服…" : "联系在线客服",
                    subtitle: "工作日 9:00–21:00 在线"
                )
            }
            .buttonStyle(.plain)
            .disabled(supportLoading)
        }
    }

    // MARK: - 数据

    private func loadPickedImages() {
        guard !pickerItems.isEmpty else { return }
        let items = pickerItems
        pickerItems = []
        Task {
            for item in items {
                guard pickedImages.count < maxImages else { break }
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data),
                   let normalized = ImageTool.normalized(image, maxDimension: 1400) {
                    pickedImages.append(normalized)
                }
            }
        }
    }

    private func submitFeedback() {
        guard canSubmit else { return }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        formError = nil
        submitting = true
        Task {
            do {
                var urls: [String] = []
                for image in pickedImages {
                    urls.append(try await APIClient.shared.uploadImage(image))
                }
                let body: APIClient.JSONBody = ["content": text, "images": urls]
                let _: FeedbackCreateResponse = try await APIClient.shared.post("/feedback", body: body)
                content = ""
                pickedImages = []
                app.showToast("反馈已提交，感谢你的建议")
                await loadFeedbacks(reset: true)
            } catch {
                formError = OCPageError.text(of: error)
            }
            submitting = false
        }
    }

    private func loadFeedbacks(reset: Bool) async {
        if reset && feedbacks.isEmpty { feedbackLoading = true }
        let before = reset ? nil : feedbacks.last?.id
        var query: [String: String] = ["limit": "\(pageSize)"]
        if let before, before > 0 { query["before"] = "\(before)" }
        do {
            let page: FeedbackListResponse = try await APIClient.shared.get("/feedback", query: query)
            if reset {
                feedbacks = page.feedback
            } else {
                let existing = Set(feedbacks.map { $0.id })
                feedbacks.append(contentsOf: page.feedback.filter { !existing.contains($0.id) })
            }
            hasMore = page.hasMore && !page.feedback.isEmpty
            feedbackError = nil
        } catch {
            if feedbacks.isEmpty { feedbackError = OCPageError.text(of: error) }
        }
        feedbackLoading = false
    }

    private func loadMore() async {
        guard hasMore, !loadingMore else { return }
        loadingMore = true
        await loadFeedbacks(reset: false)
        loadingMore = false
    }

    private func openSupport() {
        guard !supportLoading, customerServiceAvailable else {
            app.showToast("客服暂未开通")
            return
        }
        supportLoading = true
        Task {
            do {
                let response: ConversationResponse = try await APIClient.shared.post(
                    Endpoints.Path.supportConversation
                )
                app.upsertConversation(response.conversation)
                supportConversationId = response.conversation.id
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
            supportLoading = false
        }
    }

    private func openMail() {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = feedbackEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: "橘子聊问题反馈（v\(AppInfo.shortVersion)）"),
            URLQueryItem(
                name: "body",
                value: "\n\n\n---\n版本：v\(AppInfo.versionLine)\n系统：\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
            )
        ]
        guard let url = components.url else {
            app.showToast("未找到可用的邮件应用")
            return
        }
        openURL(url)
    }
}
