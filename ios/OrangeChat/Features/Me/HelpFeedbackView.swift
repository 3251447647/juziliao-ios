import SwiftUI
import Foundation
import Darwin
import PhotosUI
import UIKit

private struct PickedFeedbackImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct HelpItem: Identifiable {
    let id: String
    let question: String
    let answer: String

    init(question: String, answer: String) {
        self.id = question
        self.question = question
        self.answer = answer
    }
}

@MainActor
struct HelpFeedbackView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.openURL) private var openURL

    @State private var supportOpening = false
    @State private var supportConversation: Conversation?
    @State private var showSupportChat = false

    @State private var content = ""
    @State private var images: [PickedFeedbackImage] = []
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var submitting = false
    @State private var uploadProgress: String?
    @State private var formError: String?

    @State private var feedbacks: [FeedbackItem] = []
    @State private var feedbackLoading = true
    @State private var feedbackError: String?

    private let feedbackEmail = "3251447647@qq.com"
    private let maxContentLength = 1000
    private let maxImages = 6

    private var customerServiceAvailable: Bool {
        app.publicConfig?.customerServiceAvailable == true
    }

    private var items: [HelpItem] {
        [
            HelpItem(
                question: "会员有哪些权益？",
                answer: "会员按等级展示专属徽章与昵称颜色（Lv1 绿、Lv2 蓝、Lv3 红、Lv4 黑金）；等级越高，好友上限与群成员上限越高，并可优先体验新功能。靓号昵称与号码为红色，与会员标识可同时展示。"
            ),
            HelpItem(
                question: "如何设置加我为好友的方式？",
                answer: "进入「我的 - 个人权限与隐私 - 加我为好友的方式」，可以关闭好友申请、选择验证方式、设置验证问题与答案，并开关群聊、二维码、名片等加我途径。"
            ),
            HelpItem(
                question: "如何设置在线状态和朋友圈可见范围？",
                answer: "进入「我的 - 个人权限与隐私 - 加我为好友的方式」：关闭「在线状态」后好友将看不到你的在线圆点；朋友圈可见范围可选择所有人、仅好友或仅自己。"
            ),
            HelpItem(
                question: "如何修改头像、昵称和签名？",
                answer: "进入「我的 - 编辑个人信息」，点击头像即可更换，昵称、签名和地区也在同一页面修改。"
            ),
            HelpItem(
                question: "如何撤回已发送的消息？",
                answer: "长按自己发送的消息，在 2 分钟内选择「撤回」。撤回后会话列表会显示撤回提示。"
            ),
            HelpItem(
                question: "会员或靓号没有到账怎么办？",
                answer: "先下拉刷新「我的」页面；仍未到账时，请在「帮助与反馈 - 意见反馈」提交问题，或发送邮件到 \(feedbackEmail)，并提供橘子号和订单时间。"
            ),
            HelpItem(
                question: "收不到新消息提醒？",
                answer: "请在系统设置中允许橘子聊发送通知，并确认「设置 - 新消息通知」已开启。"
            )
        ]
    }

    private var orangeNumber: String {
        (app.me?.orangeNumber ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedContent: String {
        content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 反馈邮件预填

    private var deviceModelText: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafeBytes(of: &systemInfo.machine) { raw -> String in
            let bytes = raw.prefix(while: { $0 != 0 })
            return String(decoding: bytes, as: UTF8.self)
        }
        return machine.isEmpty ? UIDevice.current.model : machine
    }

    private var mailSubject: String {
        orangeNumber.isEmpty ? "橘子聊问题反馈" : "橘子聊问题反馈（橘子号 \(orangeNumber)）"
    }

    private var mailBody: String {
        var lines = [
            "问题描述：",
            "",
            "",
            "————",
            "App 版本：\(AppInfo.versionLine)",
            "系统版本：\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            "机型：\(deviceModelText)"
        ]
        if !orangeNumber.isEmpty {
            lines.append("橘子号：\(orangeNumber)")
        }
        return lines.joined(separator: "\n")
    }

    private func feedbackMailURL() -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?#%+\n\r")
        let subject = mailSubject.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let body = mailBody.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: "mailto:\(feedbackEmail)?subject=\(subject)&body=\(body)")
    }

    private var canSubmit: Bool {
        !trimmedContent.isEmpty
            && trimmedContent.count <= maxContentLength
            && images.count <= maxImages
            && !submitting
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                feedbackComposer
                myFeedbackCard
                faqCard
                contactCard

                Text("联系客服时请附上橘子号、问题描述和相关截图，方便我们尽快定位处理。")
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                    .padding(.top, 2)

                Spacer(minLength: 20)
            }
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(OCTheme.background.ignoresSafeArea())
        .ocNavigationTitle("帮助与反馈")
        .ocHidesTabBar()
        .toolbar(.visible, for: .navigationBar)
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await loadFeedback()
        }
        .task {
            await app.loadPublicConfig()
            await loadFeedback()
        }
        .navigationDestination(isPresented: $showSupportChat) {
            if let conversation = supportConversation {
                ChatScreen(conversation: conversation)
            } else {
                EmptyView()
            }
        }
        .onChange(of: photoItems) { items in
            guard !items.isEmpty else { return }
            Task { @MainActor in
                await appendImages(items)
                photoItems = []
            }
        }
    }

    // MARK: - 反馈表单

    private var feedbackComposer: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("意见反馈")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(OCTheme.text)
                Text("问题和建议都可以提交")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                Spacer(minLength: 0)
            }

            ZStack(alignment: .topLeading) {
                if content.isEmpty {
                    Text("请描述你遇到的问题或建议（1-\(maxContentLength) 字）")
                        .font(.system(size: 14))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.8))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $content)
                    .font(.system(size: 14))
                    .foregroundColor(OCTheme.text)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                    .padding(6)
                    .frame(minHeight: 126)
                    .onChange(of: content) { value in
                        if value.count > maxContentLength {
                            content = String(value.prefix(maxContentLength))
                        }
                    }
            }
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(spacing: 10) {
                Text("\(trimmedContent.count)/\(maxContentLength)")
                    .font(.system(size: 11))
                    .foregroundColor(trimmedContent.count >= maxContentLength ? OCTheme.danger : OCTheme.secondaryText)
                Spacer()
                Text("最多 \(maxImages) 张图片")
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                spacing: 8
            ) {
                ForEach(images) { picked in
                    imageThumb(picked.image) {
                        images.removeAll { $0.id == picked.id }
                    }
                }
                if images.count < maxImages {
                    PhotosPicker(
                        selection: $photoItems,
                        maxSelectionCount: maxImages - images.count,
                        matching: .images
                    ) {
                        VStack(spacing: 5) {
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundColor(OCTheme.primary)
                            Text("添加图片")
                                .font(.system(size: 10))
                                .foregroundColor(OCTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .aspectRatio(1, contentMode: .fit)
                        .background(OCTheme.fieldBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            if let formError {
                Text(formError)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

            OCPrimaryButton(
                title: uploadProgress ?? "提交反馈",
                loading: submitting,
                enabled: canSubmit
            ) {
                submitFeedback()
            }
        }
        .padding(16)
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func imageThumb(_ image: UIImage, onRemove: @escaping () -> Void) -> some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay(
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                )
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 20, height: 20)
                    .background(Color.black.opacity(0.55))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(4)
            .accessibilityLabel("移除图片")
        }
    }

    // MARK: - 我的反馈

    private var myFeedbackCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("我的反馈")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(OCTheme.text)
                Spacer()
                if feedbackLoading {
                    ProgressView()
                        .scaleEffect(0.7)
                } else if !feedbacks.isEmpty {
                    Text("共 \(feedbacks.count) 条")
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.secondaryText)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 10)

            if feedbackLoading && feedbacks.isEmpty {
                OCLoadingView()
                    .padding(.vertical, 16)
            } else if let feedbackError, feedbacks.isEmpty {
                VStack(spacing: 8) {
                    Text(feedbackError)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await loadFeedback() }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else if feedbacks.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(OCTheme.secondaryText.opacity(0.7))
                    Text("还没有提交过反馈")
                        .font(.system(size: 13))
                        .foregroundColor(OCTheme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            } else {
                ForEach(feedbacks) { item in
                    feedbackRow(item)
                    if item.id != feedbacks.last?.id {
                        OCRowDivider(leading: 16)
                    }
                }
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func feedbackRow(_ item: FeedbackItem) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(TimeText.feed(item.createdAt))
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(item.statusTitle)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(statusColor(item).0)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(statusColor(item).1)
                    .clipShape(Capsule())
                    .fixedSize()
            }

            Text(item.content)
                .font(.system(size: 14))
                .foregroundColor(OCTheme.text)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)

            if !item.images.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(item.images.prefix(3).enumerated()), id: \.offset) { pair in
                        OCSquareRemoteImage(url: Endpoints.mediaURL(pair.element), displaySize: 54)
                            .frame(width: 54, height: 54)
                    }
                    if item.images.count > 3 {
                        Text("+\(item.images.count - 3)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(OCTheme.secondaryText)
                            .frame(width: 40, height: 54)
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
        case "replied", "resolved", "answered", "done", "closed":
            return (OCTheme.goldDeep, OCTheme.gold.opacity(0.14))
        case "processing", "reviewing", "in_progress":
            return (OCTheme.primary, OCTheme.primary.opacity(0.12))
        case "rejected":
            return (OCTheme.secondaryText, OCTheme.fieldBackground)
        default:
            return (OCTheme.primaryDark, OCTheme.primary.opacity(0.1))
        }
    }

    // MARK: - 常见问题与联系

    private var faqCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("常见问题")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(OCTheme.text)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 6)

            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.question)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(OCTheme.text)
                    Text(item.answer)
                        .font(.system(size: 12))
                        .foregroundColor(OCTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)

                if item.id != items.last?.id {
                    OCRowDivider(leading: 16)
                }
            }
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var contactCard: some View {
        VStack(spacing: 0) {
            if customerServiceAvailable {
                Button {
                    openSupport()
                } label: {
                    contactRow(
                        title: "联系在线客服",
                        value: supportOpening ? "连接中…" : "在线咨询"
                    )
                }
                .buttonStyle(.plain)
                .disabled(supportOpening)

                OCRowDivider(leading: 16)
            }

            Button {
                openFeedbackEmail()
            } label: {
                contactRow(title: "反馈邮箱", value: feedbackEmail)
            }
            .buttonStyle(.plain)

            OCRowDivider(leading: 16)

            if let url = URL(string: "https://juziliao.cn") {
                Link(destination: url) {
                    contactRow(title: "访问官网", value: "juziliao.cn")
                }
            }

            OCRowDivider(leading: 16)

            Button {
                guard !orangeNumber.isEmpty else { return }
                UIPasteboard.general.string = orangeNumber
                app.showToast("橘子号已复制")
            } label: {
                contactRow(
                    title: "复制我的橘子号",
                    value: orangeNumber.isEmpty ? "未设置" : orangeNumber,
                    showsChevron: false
                )
            }
            .buttonStyle(.plain)
            .disabled(orangeNumber.isEmpty)
        }
        .background(OCTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 16)
    }

    private func contactRow(title: String, value: String, showsChevron: Bool = true) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(OCTheme.text)
            Spacer()
            Text(value)
                .font(.system(size: 13))
                .foregroundColor(OCTheme.secondaryText)
                .lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText.opacity(0.45))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .contentShape(Rectangle())
    }

    // MARK: - 动作

    private func appendImages(_ items: [PhotosPickerItem]) async {
        for item in items {
            guard images.count < maxImages else { return }
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                images.append(PickedFeedbackImage(image: image))
                formError = nil
            }
        }
    }

    private func submitFeedback() {
        guard canSubmit else {
            if trimmedContent.isEmpty {
                formError = "请输入反馈内容"
            } else if trimmedContent.count > maxContentLength {
                formError = "反馈内容不能超过 \(maxContentLength) 字"
            }
            return
        }
        formError = nil
        submitting = true
        uploadProgress = images.isEmpty ? "提交中…" : "上传图片 0/\(images.count)"
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)

        Task {
            do {
                var urls: [String] = []
                for (index, picked) in images.enumerated() {
                    uploadProgress = "上传图片 \(index + 1)/\(images.count)"
                    guard let data = ImageUtil.jpegData(picked.image, maxDimension: 1280) else { continue }
                    let url = try await APIClient.shared.upload(
                        data: data,
                        filename: "feedback-\(UUID().uuidString).jpg",
                        mimeType: "image/jpeg"
                    )
                    urls.append(url)
                }

                uploadProgress = "提交中…"
                _ = try await APIClient.shared.submitFeedback(content: trimmedContent, images: urls)
                content = ""
                images = []
                photoItems = []
                uploadProgress = nil
                submitting = false
                app.showToast("反馈已提交，我们会尽快处理")
                await loadFeedback()
            } catch let error as ApiError {
                submitting = false
                uploadProgress = nil
                formError = error.message
            } catch {
                submitting = false
                uploadProgress = nil
                formError = "网络异常，请稍后重试"
            }
        }
    }

    private func loadFeedback() async {
        if feedbacks.isEmpty {
            feedbackLoading = true
        }
        defer { feedbackLoading = false }
        do {
            let list = try await APIClient.shared.fetchMyFeedback()
            feedbacks = list.sorted { $0.createdAt > $1.createdAt }
            feedbackError = nil
        } catch let error as ApiError {
            if case .unauthorized = error { return }
            if case .decoding = error {
                feedbacks = []
                feedbackError = nil
                return
            }
            if case .server(let code, _) = error,
               code == "NOT_FOUND" || code.hasPrefix("HTTP_404") {
                feedbacks = []
                feedbackError = nil
                return
            }
            if feedbacks.isEmpty { feedbackError = error.message }
        } catch {
            if feedbacks.isEmpty { feedbackError = "网络异常，请稍后重试" }
        }
    }

    private func openSupport() {
        guard !supportOpening else { return }
        supportOpening = true
        Task {
            defer { supportOpening = false }
            do {
                let conversation = try await APIClient.shared.openSupportConversation()
                app.upsertConversation(conversation)
                supportConversation = conversation
                showSupportChat = true
            } catch let error as ApiError {
                app.showToast(error.message)
            } catch {
                app.showToast("客服会话创建失败，请稍后重试")
            }
        }
    }

    private func openFeedbackEmail() {
        guard let url = feedbackMailURL() else { return }
        openURL(url) { accepted in
            guard !accepted else { return }
            Task { @MainActor in
                UIPasteboard.general.string = feedbackEmail
                app.showToast("未安装邮件应用，邮箱已复制")
            }
        }
    }
}
