import SwiftUI
import PhotosUI
import UIKit

private struct HelpFAQ: Identifiable {
    let id = UUID()
    let question: String
    let answer: String
}

/// 帮助与反馈：与 Android `HelpFeedbackScreen` 的滚动 Column 逐段对齐。
///
/// 顺序（各段之间 18 间距）：12 顶部 → 「常见问题」标签 + FAQ 卡（问题 14 Medium + 箭头，
/// 展开后答案 12.5 / 行距 19，段间 0.5 分割线）→ 「意见反馈」标签 + 表单卡（输入框 → 张数与字数
/// → 64 图片格 → 提交按钮）→ 「我的反馈」标签 + 反馈卡列表 → 「联系我们」标签 + 客服/邮箱卡
/// → 版本号（居中）→ 28。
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
    private let maxImages = 6
    private let maxContentLength = 1000

    private let faqs: [HelpFAQ] = [
        HelpFAQ(
            question: "消息收发异常怎么办？",
            answer: "请先检查网络是否正常，下拉刷新会话列表。发送失败的消息可点击红色感叹号重试；离线期间的消息会在重新连接后自动同步。"
        ),
        HelpFAQ(
            question: "消息可以在多久内撤回？",
            answer: "自己发送的消息可在 2 分钟内撤回，超过时限将无法撤回。撤回后对方会话中的消息会同步移除。"
        ),
        HelpFAQ(
            question: "群聊人数上限是多少？",
            answer: "普通群最多 200 人；超级群按会员等级为 1000–2000 人；至尊群最多 5000 人。具体上限以创建群时显示的数值为准。"
        ),
        HelpFAQ(
            question: "靓号和会员如何购买？",
            answer: "进入「我的 - 资产与商城」即可选购靓号或开通会员。会员按等级享受专属等级徽章、等级昵称色、好友上限与群人数上限提升、专属客服等权益；靓号还可获得专属红色昵称与号码徽章。到期后相关权益会失效，续费后恢复。"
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
            VStack(spacing: 0) {
                Color.clear.frame(height: 12)

                HelpSectionLabel("常见问题")
                faqCard

                Color.clear.frame(height: 18)
                HelpSectionLabel("意见反馈")
                composerCard

                Color.clear.frame(height: 18)
                HelpSectionLabel("我的反馈")
                feedbackListCard

                Color.clear.frame(height: 18)
                HelpSectionLabel("联系我们")
                contactCard

                Color.clear.frame(height: 14)
                Text("橘子聊 v\(AppInfo.shortVersion)")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(maxWidth: .infinity)
                Color.clear.frame(height: 28)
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

    // MARK: - 常见问题

    private var faqCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(faqs.enumerated()), id: \.offset) { index, item in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expandedFAQ = expandedFAQ == index ? nil : index
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            Text(item.question)
                                .font(OCFont.medium(14))
                                .foregroundColor(OCTheme.text)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: expandedFAQ == index ? "chevron.up" : "chevron.down")
                                .font(.system(size: 18))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        if expandedFAQ == index {
                            Text(item.answer)
                                .font(OCFont.regular(12.5))
                                .foregroundColor(OCTheme.secondaryText)
                                .lineSpacing(6.5)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 7)
                        }
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if index != faqs.count - 1 {
                    Rectangle()
                        .fill(OCTheme.separator)
                        .frame(height: 0.5)
                        .padding(.horizontal, 15)
                }
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 意见反馈

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                if content.isEmpty {
                    Text("请描述你遇到的问题或建议…")
                        .font(OCFont.regular(15))
                        .foregroundColor(OCTheme.tertiaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $content)
                    .font(OCFont.regular(15))
                    .foregroundColor(OCTheme.text)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                    .frame(minHeight: 96)
                    .padding(4)
                    .onChange(of: content) { value in
                        if value.count > maxContentLength {
                            content = String(value.prefix(maxContentLength))
                        }
                        formError = nil
                    }
            }
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous)
                    .stroke(formError == nil ? OCTheme.separator : OCTheme.danger, lineWidth: 1)
            )

            if let formError {
                Text(formError)
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.danger)
                    .padding(.top, 4)
            }

            Color.clear.frame(height: 6)
            HStack(spacing: 0) {
                Text("可附最多 \(maxImages) 张图片")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
                Text("\(content.count)/\(maxContentLength)")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            Color.clear.frame(height: 10)
            imagePickerGrid

            Color.clear.frame(height: 14)
            OCPrimaryButton(
                title: submitting ? "提交中…" : "提交反馈",
                loading: submitting,
                enabled: canSubmit
            ) {
                submitFeedback()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// 对齐 Android `FeedbackImagePicker`：64 方块（圆角 10），右上角 18 圆移除钮，
    /// 未满 6 张时同尺寸虚线感「+」方块。
    private var imagePickerGrid: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(pickedImages.enumerated()), id: \.offset) { index, image in
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Button {
                        guard index < pickedImages.count else { return }
                        pickedImages.remove(at: index)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12))
                            .foregroundColor(.white)
                            .frame(width: 18, height: 18)
                            .background(Color.black.opacity(0.6))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(3)
                }
                .frame(width: 64, height: 64)
            }

            if pickedImages.count < maxImages {
                PhotosPicker(
                    selection: $pickerItems,
                    maxSelectionCount: maxImages - pickedImages.count,
                    matching: .images
                ) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(OCTheme.background)
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(OCTheme.separator, lineWidth: 1)
                        Image(systemName: "plus")
                            .font(.system(size: 22))
                            .foregroundColor(OCTheme.secondaryText)
                    }
                    .frame(width: 64, height: 64)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 我的反馈

    private var feedbackListCard: some View {
        VStack(spacing: 0) {
            if feedbackLoading && feedbacks.isEmpty {
                OCLoadingView()
            } else if let feedbackError, feedbacks.isEmpty {
                VStack(spacing: 8) {
                    Text(feedbackError)
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                    Button("重试") { Task { await loadFeedbacks(reset: true) } }
                        .font(OCFont.medium(13))
                        .foregroundColor(OCTheme.orange)
                }
                .padding(.vertical, 20)
            } else if feedbacks.isEmpty {
                OCEmptyState(icon: "tray", title: "还没有提交过反馈")
            } else {
                VStack(spacing: 10) {
                    ForEach(feedbacks) { item in
                        feedbackCard(item)
                    }
                }
                .padding(14)
                if !hasMore {
                    Text("没有更多了")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.tertiaryText)
                        .padding(.bottom, 10)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// FeedbackCard：13.5 昵称 + 徽章 + 状态药丸 → 6 → 内容 13 / 行距 19
    /// → 8 → 58 图片格 → 8 → 管理员回复块 → 6 → 10.5 时间。
    private func feedbackCard(_ item: FeedbackItem) -> some View {
        let status = statusStyle(item.status)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(app.me?.displayName ?? "我")
                    .font(OCFont.medium(13.5))
                    .foregroundColor(OCTheme.text)
                    .lineLimit(1)
                if (app.me?.effectiveVipLevel ?? 0) > 0 {
                    OCVipBadge(level: app.me?.effectiveVipLevel ?? 0)
                }
                if app.me?.isPretty == true {
                    OCCompactPrettyBadge(number: app.me?.orangeNumber ?? "")
                }
                Spacer(minLength: 8)
                Text(status.0)
                    .font(OCFont.regular(11))
                    .foregroundColor(status.1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(OCTheme.orangeSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Color.clear.frame(height: 6)
            Text(item.content)
                .font(OCFont.regular(13))
                .foregroundColor(OCTheme.text)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)

            if !item.images.isEmpty {
                Color.clear.frame(height: 8)
                FlowLayout(spacing: 6) {
                    ForEach(Array(item.images.prefix(9).enumerated()), id: \.offset) { _, url in
                        AsyncImage(url: Endpoints.mediaURL(url)) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFill()
                            } else {
                                OCTheme.background
                            }
                        }
                        .frame(width: 58, height: 58)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            if item.hasReply {
                Color.clear.frame(height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text("管理员回复")
                        .font(OCFont.medium(11))
                        .foregroundColor(OCTheme.orangeDeep)
                    Text(item.replyText)
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.text)
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(OCTheme.orangeSoft.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Color.clear.frame(height: 6)
            if item.createdAt > 0 {
                Text(TimeText.full(item.createdAt))
                    .font(OCFont.regular(10.5))
                    .foregroundColor(OCTheme.secondaryText)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear {
            if item.id == feedbacks.last?.id, hasMore, !loadingMore {
                Task { await loadMore() }
            }
        }
    }

    private func statusStyle(_ status: String) -> (String, Color) {
        switch status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "pending": return ("待处理", OCTheme.secondaryText)
        case "processing": return ("处理中", OCTheme.orange)
        case "replied", "handled", "resolved": return ("已回复", OCTheme.gold)
        case "closed", "rejected": return ("已关闭", OCTheme.secondaryText)
        default: return (status.isEmpty ? "待处理" : status, OCTheme.secondaryText)
        }
    }

    // MARK: - 联系我们

    private var contactCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            if customerServiceAvailable {
                if let id = supportConversationId, id > 0 {
                    NavigationLink {
                        ChatView(conversationId: id)
                    } label: {
                        SupportEntryLabel(title: "进入客服会话", enabled: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    OCPrimaryButton(
                        title: supportLoading ? "正在连接客服…" : "联系在线客服",
                        loading: supportLoading,
                        enabled: !supportLoading
                    ) {
                        contactSupport()
                    }
                }
                Color.clear.frame(height: 6)
                Text("工作日 9:00–21:00 在线，非在线时段也可以留言，客服上线后会回复。")
                    .font(OCFont.regular(11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                Color.clear.frame(height: 14)
                Rectangle().fill(OCTheme.separator).frame(height: 0.5)
                Color.clear.frame(height: 14)
            }

            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(OCTheme.orangeSoft)
                    Image(systemName: "envelope.fill")
                        .font(.system(size: 18))
                        .foregroundColor(OCTheme.orange)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text("反馈邮箱")
                        .font(OCFont.regular(11.5))
                        .foregroundColor(OCTheme.secondaryText)
                    Text(feedbackEmail)
                        .font(OCFont.semibold(14))
                        .foregroundColor(OCTheme.orangeDeep)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Color.clear.frame(height: 14)
            OCPrimaryButton(title: "发送反馈邮件") {
                sendMail()
            }
            Color.clear.frame(height: 10)
            Button {
                UIPasteboard.general.string = feedbackEmail
                app.showToast("反馈邮箱已复制")
            } label: {
                Text("复制反馈邮箱")
                    .font(OCFont.medium(12.5))
                    .foregroundColor(OCTheme.orangeDeep)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Color.clear.frame(height: 2)
            Text("反馈时请附上版本号 v\(AppInfo.shortVersion)、机型与问题截图，方便我们尽快定位。")
                .font(OCFont.regular(11))
                .foregroundColor(OCTheme.secondaryText)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 行为

    private func loadPickedImages() {
        guard !pickerItems.isEmpty else { return }
        let items = pickerItems
        pickerItems = []
        Task {
            for item in items {
                guard pickedImages.count < maxImages else { break }
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data),
                   let normalized = ImageTool.normalized(image, maxDimension: 1200) {
                    pickedImages.append(normalized)
                }
            }
        }
    }

    private func submitFeedback() {
        guard canSubmit else { return }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            formError = "请填写反馈内容"
            return
        }
        if text.count > maxContentLength {
            formError = "反馈内容最多 \(maxContentLength) 字"
            return
        }
        formError = nil
        submitting = true
        let images = pickedImages
        Task {
            do {
                var urls: [String] = []
                for image in images {
                    if let normalized = ImageTool.normalized(image, maxDimension: 1200) {
                        urls.append(try await APIClient.shared.uploadImage(normalized))
                    }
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

    private func contactSupport() {
        guard !supportLoading else { return }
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

    private func sendMail() {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = feedbackEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: "橘子聊问题反馈（v\(AppInfo.shortVersion)）"),
            URLQueryItem(
                name: "body",
                value: "\n\n\n---\n版本：v\(AppInfo.versionLine)\n设备：\(UIDevice.current.model)\n系统：\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
            )
        ]
        guard let url = components.url else {
            app.showToast("未找到可用的邮件应用")
            return
        }
        openURL(url) { accepted in
            if !accepted { app.showToast("未找到可用的邮件应用") }
        }
    }

    private func loadFeedbacks(reset: Bool) async {
        if reset && feedbacks.isEmpty { feedbackLoading = true }
        var query: [String: String] = ["limit": "20"]
        if !reset, let before = feedbacks.last?.id { query["before"] = "\(before)" }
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
}

/// HelpSectionLabel：12 Medium 副文字色，left 5 / bottom 8。
struct HelpSectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(OCFont.medium(12))
            .foregroundColor(OCTheme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 5)
            .padding(.bottom, 8)
    }
}

/// 「进入客服会话」按钮外观（只做 label，不嵌套按钮）。
private struct SupportEntryLabel: View {
    let title: String
    var enabled: Bool = true

    var body: some View {
        ZStack {
            OCTheme.gradient
            Text(title)
                .font(OCFont.medium(16))
                .foregroundColor(.white)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .clipShape(Capsule())
        .opacity(enabled ? 1 : 0.45)
    }
}