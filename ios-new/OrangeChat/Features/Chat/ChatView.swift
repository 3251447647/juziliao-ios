import Foundation
import SwiftUI
import UIKit
import PhotosUI

// MARK: - 行模型

enum ChatRowKind {
    case time
    case message
    case system
}

/// 聊天列表单行：时间分隔、气泡、系统消息共用一种行模型，数据变化时一次算好。
struct ChatRow: Identifiable {
    let id: String
    let kind: ChatRowKind
    let message: Message?
    let card: ChatCardPayload?
    let text: String
    let isMine: Bool
    let showName: Bool
    let senderName: String
    let roleLabel: String
}

// MARK: - 聊天页

@MainActor
struct ChatView: View {
    let conversationId: Int
    var fallbackTitle: String = ""

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @FocusState private var inputFocused: Bool
    @StateObject private var recorder = ChatVoiceRecorder()
    @StateObject private var audio = ChatAudioPlayer()

    @State private var rows: [ChatRow] = []
    @State private var messages: [Message] = []
    @State private var pinnedMessages: [Message] = []
    @State private var hasMore = true
    @State private var loading = true
    @State private var loadingMore = false
    @State private var loadError: String?
    @State private var draft = ""
    @State private var sending = false
    @State private var lastSentFailed = false
    @State private var scrollTarget: String?
    @State private var previewImage: ChatImageTarget?
    @State private var didLoad = false

    @State private var replyTarget: Message?
    @State private var actionTarget: Message?
    @State private var activeAlert: ChatAlert?
    @State private var selecting = false
    @State private var selectedIds = Set<Int>()
    @State private var reportReason = ""

    @State private var modal: ChatModal?
    @State private var callPayload: CallPayload?
    @State private var callTitle: String = ""
    @State private var callMode: String = "video"
    @State private var calling = false
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var uploadingImages = false
    @State private var sendingVoice = false

    private var meId: Int { app.me?.id ?? 0 }
    private var conversation: Conversation? { app.conversation(id: conversationId) }
    private var isGroup: Bool { conversation?.isGroup ?? false }
    private var title: String {
        let value = conversation?.displayTitle ?? ""
        return value.isEmpty ? fallbackTitle : value
    }

    var body: some View {
        VStack(spacing: 0) {
            if !pinnedMessages.isEmpty {
                pinnedBar
            }
            messageArea
            bottomBar
        }
        .background(OCTheme.chatBackground.ignoresSafeArea())
        .ocToast(nil)
        .navigationTitle(selecting ? "已选 \(selectedIds.count) 条" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if selecting {
                    Button("取消") {
                        exitSelection()
                    }
                    .font(.system(size: 15))
                } else {
                    toolbarActions
                }
            }
        }
        .fullScreenCover(item: $callPayload) { payload in
            WebCallView(
                sfu: payload.sfu ?? SfuJoin(),
                title: callTitle,
                mode: callMode,
                onEnded: {
                    Task {
                        if payload.call.id > 0 {
                            try? await CallService.end(callId: payload.call.id)
                        }
                    }
                }
            )
        }
        .task { await handleAppear() }
        .onChange(of: app.latestMessage?.id) { _ in handleRealtime() }
        .onChange(of: pickedItems) { items in
            guard !items.isEmpty else { return }
            pickedItems = []
            Task { await sendImages(items) }
        }
        .onChange(of: recorder.reachedLimit) { reached in
            if reached {
                finishRecording()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocNewMessage)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId,
                  let message = info["message"] as? Message else { return }
            mergeMessage(message)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageRecalled)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId,
                  let messageId = info["messageId"] as? Int else { return }
            markRecalled(messageId)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageRead)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId else { return }
            rebuildRows()
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocMessageUpdated)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId,
                  let message = info["message"] as? Message else { return }
            replaceMessage(message)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ocConversationRemoved)) { note in
            guard let info = note.userInfo,
                  let target = info["conversationId"] as? Int, target == conversationId else { return }
            dismiss()
        }
        .fullScreenCover(item: $previewImage) { target in
            ChatImageViewer(url: target.url)
        }
        .sheet(item: $modal) { item in
            modalContent(item)
        }
        .confirmationDialog(
            Text(actionTitle),
            isPresented: actionBinding,
            titleVisibility: .visible,
            presenting: actionTarget
        ) { message in
            actionButtons(message)
        } message: { message in
            Text(ChatMessageKit.plainText(message))
        }
        .alert(alertTitle, isPresented: alertBinding, presenting: activeAlert) { item in
            switch item {
            case .delete(let request):
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    Task { await performDelete(request) }
                }
            case .report(let message):
                TextField("举报原因", text: $reportReason)
                Button("取消", role: .cancel) {
                    reportReason = ""
                }
                Button("提交", role: .destructive) {
                    submitReport(message)
                }
            }
        } message: { item in
            switch item {
            case .delete(let request):
                Text(deleteMessageText(request))
            case .report:
                Text("请填写举报原因（1-200 字），提交后由平台审核。")
            }
        }
        .onDisappear {
            audio.stop()
            if recorder.isRecording {
                recorder.cancel()
            }
        }
    }

    // MARK: 工具栏

    private func startCall(peerId: Int, video: Bool) {
        guard !calling else { return }
        calling = true
        callMode = video ? "video" : "voice"
        callTitle = video ? "视频通话" : "语音通话"
        Task {
            defer { calling = false }
            do {
                let payload = try await CallService.start(peerId: peerId, kind: callMode)
                guard let sfu = payload.sfu, sfu.enabled else {
                    app.showToast("通话服务暂不可用")
                    try? await CallService.end(callId: payload.call.id)
                    return
                }
                callPayload = payload
            } catch {
                app.showToast((error as? APIClientError)?.message ?? "发起通话失败")
            }
        }
    }

    private var toolbarActions: some View {
        HStack(spacing: 14) {
            if !isGroup, let peerId = app.conversation(id: conversationId)?.peerId, peerId > 0 {
                Button {
                    startCall(peerId: peerId, video: false)
                } label: {
                    Image(systemName: "phone")
                        .font(.system(size: 16, weight: .medium))
                }
                .accessibilityLabel("语音通话")
                .disabled(calling)

                Button {
                    startCall(peerId: peerId, video: true)
                } label: {
                    Image(systemName: "video")
                        .font(.system(size: 16, weight: .medium))
                }
                .accessibilityLabel("视频通话")
                .disabled(calling)
            }

            Button {
                modal = .search
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
            }
            .accessibilityLabel("搜索聊天记录")

            NavigationLink {
                ChatInfoView(conversationId: conversationId)
            } label: {
                Image(systemName: isGroup ? "person.3" : "person.crop.circle")
                    .font(.system(size: 16, weight: .medium))
            }
            .accessibilityLabel("聊天信息")

            Menu {
                Button {
                    Task { await reload() }
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                Button {
                    app.markConversationRead(conversationId)
                } label: {
                    Label("标记已读", systemImage: "checkmark.circle")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 17, weight: .medium))
            }
            .accessibilityLabel("更多")
        }
    }

    // MARK: 消息区

    private var pinnedBar: some View {
        Button {
            if let first = pinnedMessages.first {
                reveal(first)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text("\(pinnedMessages.count) 条置顶消息")
                    .font(.system(size: 12, weight: .medium))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundColor(OCTheme.goldText)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(OCTheme.pinnedBarFill)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private var messageArea: some View {
        ZStack {
            if messages.isEmpty {
                messagePlaceholder
            } else {
                messageList
            }
            if messages.isEmpty && loading {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var messagePlaceholder: some View {
        VStack(spacing: 12) {
            if let loadError {
                OCErrorView(message: loadError) {
                    Task { await reload() }
                }
            } else if !loading {
                OCEmptyState(
                    icon: "bubble.left.and.bubble.right",
                    title: "还没有消息",
                    subtitle: isGroup ? "打个招呼，让大家认识你" : "发条消息开始聊天吧"
                )
            }
        }
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    if loadingMore {
                        OCLoadingView(text: "加载中…")
                    } else if hasMore {
                        Text("上拉加载更多")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.tertiaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .onAppear { Task { await loadMore() } }
                    } else {
                        Text("没有更多消息了")
                            .font(.system(size: 11))
                            .foregroundColor(OCTheme.tertiaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    ForEach(rows) { row in
                        rowView(row)
                            .id(row.id)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .onChange(of: scrollTarget) { target in
                guard let target else { return }
                scrollTo(target, proxy: proxy)
            }
            .onAppear {
                guard let last = rows.last?.id else { return }
                proxy.scrollTo(last, anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: ChatRow) -> some View {
        switch row.kind {
        case .time:
            ChatTimeDivider(text: row.text)
        case .system:
            ChatSystemLine(text: row.text)
        case .message:
            if let message = row.message {
                ChatMessageRow(
                    message: message,
                    card: row.card,
                    isMine: row.isMine,
                    showName: row.showName,
                    senderName: row.senderName,
                    roleLabel: row.roleLabel,
                    myAvatar: app.me?.avatar,
                    myName: app.me?.displayName ?? "",
                    selecting: selecting,
                    selected: selectedIds.contains(message.id),
                    isPlayingVoice: audio.playingId == message.id,
                    onImageTap: { url in
                        previewImage = ChatImageTarget(id: url.absoluteString, url: url)
                    },
                    onCardTap: {
                        if let card = row.card {
                            modal = .card(ChatCardTarget(id: message.id, card: card))
                        }
                    },
                    onVoiceTap: {
                        toggleVoice(message)
                    },
                    onLongPress: {
                        beginActions(message)
                    },
                    onSelectToggle: {
                        toggleSelection(message.id)
                    },
                    onReplyTap: { id in
                        revealMessage(id: id)
                    }
                )
            }
        }
    }

    // MARK: 底部栏

    @ViewBuilder
    private var bottomBar: some View {
        if selecting {
            selectionBar
        } else if recorder.isRecording {
            recordingBar
        } else {
            inputBar
        }
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            if lastSentFailed {
                failureLine
            }
            if let replyTarget {
                replyStrip(replyTarget)
            }
            if uploadingImages || sendingVoice {
                mediaSendingLine
            }
            HStack(spacing: 8) {
                PhotosPicker(
                    selection: $pickedItems,
                    maxSelectionCount: 9,
                    matching: .images
                ) {
                    toolIcon("photo.on.rectangle")
                }
                .accessibilityLabel("发送图片")

                Button(action: startRecording) {
                    toolIcon("mic.fill")
                }
                .buttonStyle(.plain)
                .disabled(uploadingImages || sendingVoice)
                .accessibilityLabel("录制语音")

                inputField
                sendButton
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(OCTheme.inputBarFill)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private func toolIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 16, weight: .medium))
            .foregroundColor(OCTheme.text)
            .frame(width: 34, height: 34)
            .background(OCTheme.fieldBackground)
            .clipShape(Circle())
    }

    private var failureLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.circle.fill")
            Text("发送失败，请检查网络后重试")
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
        .foregroundColor(OCTheme.danger)
        .padding(.horizontal, 16)
    }

    private var mediaSendingLine: some View {
        HStack(spacing: 6) {
            ProgressView()
                .scaleEffect(0.7)
            Text(uploadingImages ? "图片上传中…" : "语音发送中…")
                .font(.system(size: 12))
                .foregroundColor(OCTheme.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }

    private func replyStrip(_ message: Message) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(OCTheme.primary)
                .frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text("回复 \(replySenderName(message))")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(OCTheme.primary)
                Text(ChatMessageKit.plainText(message))
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                replyTarget = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(OCTheme.tertiaryText)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(OCTheme.quoteFill)
    }

    private var inputField: some View {
        TextField("发消息…", text: $draft, axis: .vertical)
            .focused($inputFocused)
            .font(.system(size: 15))
            .lineLimit(1...5)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(OCTheme.fieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: OCTheme.fieldRadius, style: .continuous))
            .submitLabel(.send)
            .onSubmit { sendText() }
    }

    private var sendButton: some View {
        Button(action: sendText) {
            Image(systemName: "paperplane.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 38, height: 38)
                .background(canSend ? OCTheme.primary : OCTheme.tertiaryText)
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel("发送")
    }

    private var canSend: Bool {
        !sending
            && !uploadingImages
            && !sendingVoice
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var recordingBar: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(OCTheme.danger)
                .frame(width: 8, height: 8)
            Text("录音中 \(recorder.elapsed)s / 60s")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(OCTheme.text)
            Spacer(minLength: 0)
            Button("取消") {
                recorder.cancel()
            }
            .font(.system(size: 14))
            .foregroundColor(OCTheme.secondaryText)
            Button {
                finishRecording()
            } label: {
                Text("发送")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(OCTheme.primary)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(OCTheme.inputBarFill)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 0) {
            selectionAction(icon: "arrowshape.turn.up.right", title: "转发", danger: false) {
                forwardSelected()
            }
            selectionAction(icon: "star", title: "收藏", danger: false) {
                favoriteSelected()
            }
            selectionAction(icon: "trash", title: "删除", danger: true) {
                requestDeleteSelection()
            }
        }
        .background(OCTheme.inputBarFill)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(OCTheme.separator)
                .frame(height: 0.5)
        }
    }

    private func selectionAction(
        icon: String,
        title: String,
        danger: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                Text(title)
                    .font(.system(size: 11))
            }
            .foregroundColor(danger ? OCTheme.danger : OCTheme.text)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selectedIds.isEmpty)
        .opacity(selectedIds.isEmpty ? 0.45 : 1)
    }

    // MARK: 生命周期

    private func handleAppear() async {
        guard !didLoad else { return }
        didLoad = true
        await reload()
    }

    private func reload() async {
        loading = messages.isEmpty
        do {
            let page = try await app.loadMessages(conversationId: conversationId)
            messages = page.messages
            hasMore = page.hasMore
            loadError = nil
            rebuildRows()
            scrollTarget = rows.last?.id
            reportRead()
        } catch let error as APIClientError {
            loadError = error.message
        } catch {
            loadError = "网络异常，请稍后重试"
        }
        loading = false
        await loadPinned()
    }

    private func loadMore() async {
        guard hasMore, !loadingMore, !loading else { return }
        guard let first = messages.first, first.id > 0 else {
            hasMore = false
            return
        }
        loadingMore = true
        let firstRow = rows.first?.id
        do {
            let page = try await app.loadMessages(conversationId: conversationId, before: first.createdAt)
            let known = Set(messages.map { $0.id })
            let older = page.messages.filter { !known.contains($0.id) }
            messages.insert(contentsOf: older, at: 0)
            hasMore = page.hasMore && !older.isEmpty
            rebuildRows()
            scrollTarget = firstRow
        } catch {
            hasMore = true
        }
        loadingMore = false
    }

    private func loadPinned() async {
        do {
            let response: PinListResponse = try await APIClient.shared.get(
                Endpoints.Path.pins(conversationId)
            )
            pinnedMessages = response.messages
        } catch {
            // 置顶列表失败不影响聊天主流程。
        }
    }

    private func handleRealtime() {
        guard let message = app.latestMessage, message.conversationId == conversationId else { return }
        mergeMessage(message)
    }

    // MARK: 消息合并

    /// 统一入口：同一 id 就地替换、新 id 追加并按 id 排序；不重复上报已读。
    private func mergeMessage(_ message: Message) {
        guard message.id > 0 else { return }
        let isNew = !messages.contains { $0.id == message.id }
        if let index = messages.firstIndex(where: { $0.id == message.id }) {
            messages[index] = message
        } else {
            messages.append(message)
        }
        messages.sort { $0.id < $1.id }
        rebuildRows()
        scrollTarget = rows.last?.id
        if isNew && !isGroup && (message.senderId ?? 0) != meId {
            let id = message.id
            Task { await app.markConversationReadRemote(conversationId, lastMessageId: Int64(id)) }
        }
    }

    private func replaceMessage(_ message: Message) {
        guard let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
        messages[index] = message
        rebuildRows()
    }

    private func markRecalled(_ messageId: Int) {
        guard let index = messages.firstIndex(where: { $0.id == messageId }) else { return }
        messages[index].recalled = true
        rebuildRows()
        pinnedMessages.removeAll { $0.id == messageId }
    }

    private func reportRead() {
        guard !isGroup, let last = messages.last, last.id > 0, (last.senderId ?? 0) != meId else { return }
        let id = last.id
        Task { await app.markConversationReadRemote(conversationId, lastMessageId: Int64(id)) }
    }

    private func reveal(_ message: Message) {
        guard message.id > 0 else { return }
        if let target = message.conversationId, target != conversationId { return }
        if !messages.contains(where: { $0.id == message.id }) {
            messages.append(message)
            messages.sort { $0.id < $1.id }
            rebuildRows()
        }
        scrollTarget = "m-\(message.id)"
    }

    private func revealMessage(id: Int) {
        guard messages.contains(where: { $0.id == id }) else { return }
        scrollTarget = "m-\(id)"
    }

    // MARK: 发送文本

    private func sendText() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        if conversation?.isBanned == true {
            app.showToast("该群已被封禁，暂不能发送消息")
            return
        }
        let replyId = replyTarget?.id
        sending = true
        lastSentFailed = false
        draft = ""
        Task {
            do {
                _ = try await app.sendMessage(
                    conversationId: conversationId,
                    text: text,
                    replyToMessageId: replyId
                )
                replyTarget = nil
                lastSentFailed = false
            } catch let error as APIClientError {
                draft = text
                lastSentFailed = true
                app.showToast(error.message)
            } catch {
                draft = text
                lastSentFailed = true
                app.showToast("发送失败，请稍后重试")
            }
            sending = false
        }
    }

    // MARK: 发送图片

    private func sendImages(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty, !uploadingImages else { return }
        if conversation?.isBanned == true {
            app.showToast("该群已被封禁，暂不能发送消息")
            return
        }
        uploadingImages = true
        var sent = 0
        var firstError: String?
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data),
                      let jpeg = ImageTool.jpegData(image) else {
                    throw APIClientError.upload("图片读取失败")
                }
                let url = try await APIClient.shared.uploadImage(
                    data: jpeg,
                    fileName: "chat-\(UUID().uuidString).jpg"
                )
                let size = ImageTool.pixelSize(image)
                var object: [String: Any] = ["url": url]
                let width = Int(size.width.rounded())
                let height = Int(size.height.rounded())
                if width > 0, height > 0 {
                    object["width"] = width
                    object["height"] = height
                }
                let content = MediaContent.jsonString(object)
                _ = try await app.sendMessage(
                    conversationId: conversationId,
                    type: "image",
                    content: content,
                    mediaUrl: url
                )
                sent += 1
            } catch {
                if firstError == nil {
                    firstError = OCPageError.text(of: error)
                }
            }
        }
        uploadingImages = false
        if sent > 0 {
            app.showToast("已发送 \(sent) 张图片")
        }
        if let firstError, sent < items.count {
            app.showToast(firstError)
        }
    }

    // MARK: 语音

    private func startRecording() {
        guard !recorder.isRecording, !uploadingImages, !sendingVoice else { return }
        inputFocused = false
        Task {
            let started = await recorder.start()
            if !started {
                app.showToast("无法使用麦克风，请在系统设置中允许橘子聊访问麦克风")
            }
        }
    }

    private func finishRecording() {
        guard let result = recorder.stop() else {
            app.showToast("录音太短，请重新录制")
            return
        }
        sendingVoice = true
        Task {
            defer { sendingVoice = false }
            do {
                let data = try Data(contentsOf: result.url)
                let url = try await APIClient.shared.upload(
                    data: data,
                    fileName: "voice-\(UUID().uuidString).m4a",
                    mimeType: "audio/mp4"
                )
                ImageTool.removeTemp(path: result.url.path)
                _ = try await app.sendMessage(
                    conversationId: conversationId,
                    type: "voice",
                    content: "",
                    mediaUrl: url,
                    duration: max(1, result.duration)
                )
                app.showToast("语音已发送")
            } catch {
                ImageTool.removeTemp(path: result.url.path)
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private func toggleVoice(_ message: Message) {
        if audio.playingId == message.id {
            audio.stop()
            return
        }
        guard let url = Endpoints.mediaURL(
            message.mediaUrl ?? MediaContent.mediaURL(from: message.content)
        ) else {
            app.showToast("语音地址无效")
            return
        }
        Task {
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                guard data.count <= 20_000_000 else {
                    app.showToast("语音文件过大")
                    return
                }
                try audio.play(id: message.id, data: data)
            } catch {
                app.showToast("语音播放失败")
            }
        }
    }

    private func replySenderName(_ message: Message) -> String {
        if (message.senderId ?? 0) == meId { return "我" }
        let value = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "对方" : value
    }

    // MARK: 消息菜单

    private var actionBinding: Binding<Bool> {
        Binding(
            get: { actionTarget != nil },
            set: { value in if !value { actionTarget = nil } }
        )
    }

    private var actionTitle: String {
        guard let actionTarget else { return "消息操作" }
        return (actionTarget.senderId ?? 0) == meId ? "我的消息" : "消息操作"
    }

    @ViewBuilder
    private func actionButtons(_ message: Message) -> some View {
        if ChatMessageKit.copyText(message) != nil {
            Button("复制") {
                copyMessage(message)
            }
        }
        if message.id > 0 && !message.isRecalled {
            Button("引用") {
                startReply(message)
            }
        }
        if ChatMessageKit.canForward(message) {
            Button("转发") {
                presentForward([message])
            }
        }
        Button("多选") {
            enterSelection(with: message)
        }
        if message.id > 0 && !message.isRecalled {
            Button("收藏") {
                Task { await favoriteMessages([message]) }
            }
        }
        if canPin(message) {
            Button(pinnedMessages.contains(where: { $0.id == message.id }) ? "取消置顶" : "置顶") {
                Task { await togglePin(message) }
            }
        }
        if ChatMessageKit.canRecall(message, meId: meId) {
            Button("撤回", role: .destructive) {
                Task { await recall(message) }
            }
        }
        Button("删除", role: .destructive) {
            requestDelete(message)
        }
        if !((message.senderId ?? 0) == meId) && message.id > 0 && !message.isRecalled {
            Button("举报") {
                requestReport(message)
            }
        }
        Button("取消", role: .cancel) {}
    }

    private func beginActions(_ message: Message) {
        if selecting {
            toggleSelection(message.id)
        } else {
            actionTarget = message
        }
    }

    private func copyMessage(_ message: Message) {
        guard let text = ChatMessageKit.copyText(message) else { return }
        UIPasteboard.general.string = text
        app.showToast("已复制")
    }

    private func startReply(_ message: Message) {
        replyTarget = message
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            inputFocused = true
        }
    }

    private func presentForward(_ list: [Message]) {
        guard !list.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            modal = .forward(list)
        }
    }

    private func enterSelection(with message: Message) {
        selecting = true
        replyTarget = nil
        inputFocused = false
        selectedIds.insert(message.id)
    }

    private func toggleSelection(_ id: Int) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }

    private func exitSelection() {
        selecting = false
        selectedIds.removeAll()
    }

    private func canPin(_ message: Message) -> Bool {
        guard message.id > 0, !message.isRecalled else { return false }
        if isGroup {
            return conversation?.isManager ?? false
        }
        return true
    }

    private func forwardSelected() {
        let selected = messages.filter { selectedIds.contains($0.id) && ChatMessageKit.canForward($0) }
        guard !selected.isEmpty else {
            app.showToast("所选消息暂不支持转发")
            return
        }
        exitSelection()
        presentForward(selected)
    }

    private func favoriteSelected() {
        let selected = messages.filter { selectedIds.contains($0.id) && !$0.isRecalled }
        guard !selected.isEmpty else {
            app.showToast("所选消息暂不支持收藏")
            return
        }
        Task {
            await favoriteMessages(selected)
            exitSelection()
        }
    }

    private func favoriteMessages(_ list: [Message]) async {
        var count = 0
        var firstError: String?
        for message in list where message.id > 0 {
            do {
                let _: EmptyResponse = try await APIClient.shared.post(
                    Endpoints.Path.favorite(message.id)
                )
                count += 1
            } catch {
                if firstError == nil {
                    firstError = OCPageError.text(of: error)
                }
            }
        }
        if count > 0 {
            app.showToast(count > 1 ? "已收藏 \(count) 条" : "已收藏")
        }
        if let firstError {
            app.showToast(firstError)
        }
    }

    private func togglePin(_ message: Message) async {
        guard message.id > 0 else { return }
        let pinned = pinnedMessages.contains { $0.id == message.id }
        do {
            if pinned {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    "/messages/\(message.id)/pin"
                )
            } else {
                let _: EmptyResponse = try await APIClient.shared.post(
                    "/messages/\(message.id)/pin"
                )
            }
            await loadPinned()
            app.showToast(pinned ? "已取消置顶" : "已置顶")
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
    }

    private func recall(_ message: Message) async {
        guard message.id > 0 else { return }
        do {
            let response: MessageResponse = try await APIClient.shared.post(
                Endpoints.Path.recall(message.id)
            )
            if response.message.id > 0 {
                replaceMessage(response.message)
            } else {
                markRecalled(message.id)
            }
            await loadPinned()
            app.showToast("已撤回")
        } catch {
            app.showToast(OCPageError.text(of: error))
        }
    }

    private func requestDelete(_ message: Message) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            activeAlert = .delete(.single(message))
        }
    }

    private func requestDeleteSelection() {
        guard !selectedIds.isEmpty else { return }
        let ids = selectedIds
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            activeAlert = .delete(.selected(ids))
        }
    }

    private func requestReport(_ message: Message) {
        reportReason = ""
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            activeAlert = .report(message)
        }
    }

    private func submitReport(_ target: Message) {
        let reason = reportReason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else {
            app.showToast("请填写举报原因")
            return
        }
        let clipped = String(reason.prefix(200))
        reportReason = ""
        Task {
            do {
                let _: EmptyResponse = try await APIClient.shared.post(
                    "/messages/\(target.id)/report",
                    body: ["reason": clipped]
                )
                app.showToast("举报已提交")
            } catch {
                app.showToast(OCPageError.text(of: error))
            }
        }
    }

    private var alertTitle: String {
        guard let activeAlert else { return "" }
        switch activeAlert {
        case .delete(let request):
            switch request {
            case .single:
                return "删除消息"
            case .selected(let ids):
                return "删除所选 \(ids.count) 条消息"
            }
        case .report:
            return "举报消息"
        }
    }

    private func deleteMessageText(_ request: DeleteRequest) -> String {
        switch request {
        case .single:
            return "删除后仅对你隐藏，不影响对方。"
        case .selected:
            return "将删除所选消息，删除后仅对你隐藏，不影响对方。"
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { activeAlert != nil },
            set: { value in if !value { activeAlert = nil } }
        )
    }

    private func performDelete(_ request: DeleteRequest) async {
        switch request {
        case .single(let message):
            await hideMessages([message.id])
        case .selected(let ids):
            await hideMessages(Array(ids))
            exitSelection()
        }
    }

    private func hideMessages(_ ids: [Int]) async {
        guard !ids.isEmpty else { return }
        var success = Set<Int>()
        var firstError: String?
        for id in ids where id > 0 {
            do {
                let _: EmptyResponse = try await APIClient.shared.delete(
                    Endpoints.Path.message(id)
                )
                success.insert(id)
            } catch {
                if firstError == nil {
                    firstError = OCPageError.text(of: error)
                }
            }
        }
        if !success.isEmpty {
            messages.removeAll { success.contains($0.id) }
            pinnedMessages.removeAll { success.contains($0.id) }
            selectedIds.subtract(success)
            rebuildRows()
            app.showToast(success.count > 1 ? "已删除 \(success.count) 条" : "已删除")
        }
        if success.count < ids.count, let firstError {
            app.showToast(firstError)
        }
    }

    // MARK: 弹层内容

    @ViewBuilder
    private func modalContent(_ item: ChatModal) -> some View {
        switch item {
        case .forward(let list):
            ForwardPickerView(
                messages: list,
                excludingConversationId: conversationId
            )
        case .search:
            ChatSearchView(
                conversationId: conversationId,
                title: title,
                localMessages: messages
            ) { message in
                reveal(message)
            }
        case .card(let target):
            ChatCardDetailSheet(card: target.card)
        }
    }

    // MARK: 行构建

    private func rebuildRows() {
        rows = ChatRowBuilder.build(messages, isGroup: isGroup, meId: meId)
    }

    private func scrollTo(_ target: String, proxy: ScrollViewProxy) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 30_000_000)
            proxy.scrollTo(target, anchor: .bottom)
        }
    }
}

// MARK: - 行构建

private enum ChatRowBuilder {
    static func build(_ messages: [Message], isGroup: Bool, meId: Int) -> [ChatRow] {
        var result: [ChatRow] = []
        result.reserveCapacity(messages.count + 4)
        var previousTime: Int64?
        for message in messages {
            let rowKey = "m-\(message.id)"
            if TimeText.shouldShowSeparator(current: message.createdAt, previous: previousTime) {
                result.append(ChatRow(
                    id: "t-\(message.id)",
                    kind: .time,
                    message: nil,
                    card: nil,
                    text: TimeText.messageSeparator(message.createdAt),
                    isMine: false,
                    showName: false,
                    senderName: "",
                    roleLabel: ""
                ))
            }
            previousTime = message.createdAt
            if message.type == "system" || message.type == "group_notice" {
                result.append(ChatRow(
                    id: rowKey,
                    kind: .system,
                    message: message,
                    card: nil,
                    text: systemText(message),
                    isMine: false,
                    showName: false,
                    senderName: "",
                    roleLabel: ""
                ))
                continue
            }
            let isMine = (message.senderId ?? 0) == meId
            let name = senderName(message, isGroup: isGroup)
            result.append(ChatRow(
                id: rowKey,
                kind: .message,
                message: message,
                card: ChatCardPayload.parse(message.content),
                text: "",
                isMine: isMine,
                showName: isGroup && !isMine,
                senderName: name,
                roleLabel: roleLabel(message.senderGroupRole)
            ))
        }
        return result
    }

    private static func senderName(_ message: Message, isGroup: Bool) -> String {
        guard isGroup else { return message.sender?.displayName ?? "对方" }
        let groupNickname = (message.senderGroupNickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !groupNickname.isEmpty { return groupNickname }
        let nickname = (message.sender?.nickname ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return nickname.isEmpty ? "群成员" : nickname
    }

    private static func roleLabel(_ role: String?) -> String {
        switch (role ?? "").lowercased() {
        case "owner": return "群主"
        case "admin": return "管理员"
        default: return ""
        }
    }

    private static func systemText(_ message: Message) -> String {
        let text = (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "系统消息" : text
    }
}

// MARK: - 时间分隔 / 系统消息

private struct ChatTimeDivider: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(OCTheme.tertiaryText)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
    }
}

private struct ChatSystemLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(OCTheme.secondaryText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - 弹层路由

private enum ChatModal: Identifiable {
    case forward([Message])
    case search
    case card(ChatCardTarget)

    var id: String {
        switch self {
        case .forward(let list):
            return "forward-" + list.map { String($0.id) }.joined(separator: "-")
        case .search:
            return "search"
        case .card(let target):
            return "card-\(target.id)"
        }
    }
}

private enum ChatAlert: Identifiable {
    case delete(DeleteRequest)
    case report(Message)

    var id: String {
        switch self {
        case .delete(let request):
            return "delete-\(request.id)"
        case .report(let message):
            return "report-\(message.id)"
        }
    }
}

private enum DeleteRequest: Identifiable {
    case single(Message)
    case selected(Set<Int>)

    var id: String {
        switch self {
        case .single(let message):
            return "single-\(message.id)"
        case .selected(let ids):
            return "selected-" + ids.sorted().map { String($0) }.joined(separator: "-")
        }
    }
}
