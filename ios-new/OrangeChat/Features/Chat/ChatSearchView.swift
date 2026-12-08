import Foundation
import SwiftUI

/// 聊天记录搜索：先本地过滤当前已加载消息并高亮，再用
/// `GET /messages/search?q=&conversationId=` 补充云端命中。
@MainActor
struct ChatSearchView: View {
    let conversationId: Int
    let title: String
    let localMessages: [Message]
    let onSelect: (Message) -> Void

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var keyword = ""
    @State private var remoteHits: [MessageSearchHit] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var generation = UUID()
    @FocusState private var focused: Bool

    private var meId: Int { app.me?.id ?? 0 }

    private var query: String {
        String(keyword.trimmingCharacters(in: .whitespacesAndNewlines).prefix(50))
    }

    private var localHits: [Message] {
        guard !query.isEmpty else { return [] }
        return localMessages
            .filter { ChatMessageKit.searchText($0).localizedCaseInsensitiveContains(query) }
            .sorted { $0.id > $1.id }
    }

    private var items: [ChatSearchDisplay] {
        guard !query.isEmpty else { return [] }
        var seen = Set<Int>()
        var result: [ChatSearchDisplay] = []
        for message in localHits where !seen.contains(message.id) {
            seen.insert(message.id)
            result.append(ChatSearchDisplay(message: message, source: "本会话"))
        }
        for hit in remoteHits where !seen.contains(hit.message.id) {
            seen.insert(hit.message.id)
            let source = hit.conversationTitle.isEmpty ? "云端记录" : hit.conversationTitle
            result.append(ChatSearchDisplay(message: hit.message, source: source))
        }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            searchField
            if loading {
                OCLoadingView(text: "搜索中…")
            }
            if let errorText {
                Text(errorText)
                    .font(.system(size: 12))
                    .foregroundColor(OCTheme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }
            resultsArea
        }
        .background(OCTheme.background)
        .presentationDetents([.large])
        .onChange(of: keyword) { _ in
            scheduleSearch()
        }
        .onDisappear {
            searchTask?.cancel()
        }
        .task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            if !Task.isCancelled {
                focused = true
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(OCTheme.secondaryText)
                    .frame(width: 32, height: 32)
                    .background(OCTheme.fieldBackground)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text("查找聊天记录")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(OCTheme.text)
                Text(title.isEmpty ? "当前会话" : title)
                    .font(.system(size: 11))
                    .foregroundColor(OCTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundColor(OCTheme.secondaryText)
            TextField("输入关键词", text: $keyword)
                .font(.system(size: 15))
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !keyword.isEmpty {
                Button {
                    keyword = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(OCTheme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(OCTheme.fieldBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var resultsArea: some View {
        if query.isEmpty {
            centeredEmpty(
                icon: "magnifyingglass",
                title: "搜索聊天记录",
                subtitle: "先过滤本会话已加载消息，再补充云端历史"
            )
        } else if items.isEmpty && loading {
            centeredEmpty(
                icon: "clock",
                title: "正在搜索",
                subtitle: "请稍候…"
            )
        } else if items.isEmpty {
            centeredEmpty(
                icon: "text.magnifyingglass",
                title: "没有找到相关聊天记录",
                subtitle: "换个关键词试试"
            )
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(items) { item in
                        resultRow(item)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private func centeredEmpty(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            OCEmptyState(icon: icon, title: title, subtitle: subtitle)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func resultRow(_ item: ChatSearchDisplay) -> some View {
        Button {
            onSelect(item.message)
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(senderName(item.message))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(OCTheme.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(TimeText.messageSeparator(item.message.createdAt))
                        .font(.system(size: 11))
                        .foregroundColor(OCTheme.tertiaryText)
                }
                highlighted(ChatMessageKit.searchText(item.message))
                    .font(.system(size: 14))
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                Text(item.source)
                    .font(.system(size: 10))
                    .foregroundColor(OCTheme.tertiaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(OCTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func senderName(_ message: Message) -> String {
        if (message.senderId ?? 0) == meId { return "我" }
        let value = message.senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "对方" : value
    }

    private func highlighted(_ text: String) -> Text {
        guard !query.isEmpty else { return Text(text) }
        var output = Text("")
        var cursor = text.startIndex
        while cursor < text.endIndex,
              let range = text.range(
                of: query,
                options: .caseInsensitive,
                range: cursor..<text.endIndex
              ) {
            output = output + Text(String(text[cursor..<range.lowerBound]))
            output = output + Text(String(text[range]))
                .foregroundColor(OCTheme.primary)
                .bold()
            cursor = range.upperBound
        }
        output = output + Text(String(text[cursor...]))
        return output
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let token = UUID()
        generation = token
        let value = query
        guard !value.isEmpty else {
            remoteHits = []
            errorText = nil
            loading = false
            return
        }
        loading = true
        errorText = nil
        remoteHits = []
        searchTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, generation == token else { return }
            do {
                let page: MessageSearchPage = try await APIClient.shared.get(
                    Endpoints.Path.messageSearch,
                    query: [
                        "q": value,
                        "limit": "30",
                        "conversationId": "\(conversationId)"
                    ]
                )
                guard !Task.isCancelled, generation == token else { return }
                remoteHits = page.results
                errorText = nil
            } catch {
                guard !Task.isCancelled, generation == token else { return }
                if let apiError = error as? APIClientError, apiError.isCancelled {
                    return
                }
                remoteHits = []
                errorText = OCPageError.text(of: error)
            }
            guard generation == token else { return }
            loading = false
        }
    }
}

private struct ChatSearchDisplay: Identifiable {
    let message: Message
    let source: String

    var id: Int { message.id }
}
