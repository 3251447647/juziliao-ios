import SwiftUI

/// 发起群会议：填会议主题后开始。对齐 Android `GroupMeetingStartScreen`。
///
/// 为什么单独一页：Android 发起群会议前可以改主题，直接沿用群名会让人分不清
/// 是「群会议」还是「群通话」；这里是唯一能让主持人命名的入口。
struct GroupMeetingStartView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let groupId: Int
    /// 从通话卡片「重新发起」进入时可带出上次主题。
    var initialTopic: String = ""
    /// 开始成功后把目标交给聊天页打开 WebCallView。
    let onStarted: (GroupMeetingTarget) -> Void

    @State private var topic = ""
    @State private var group: Group?
    @State private var loading = true
    @State private var starting = false
    @State private var errorText: String?

    private static let defaultTitle = "群会议"

    var body: some View {
        VStack(spacing: 0) {
            OCAppTopBar(title: "发起群会议", onBack: { dismiss() })
            content
        }
        .background(OCTheme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task {
            if initialTopic.isEmpty, topic.isEmpty {
                topic = Self.defaultTitle
            } else if topic.isEmpty {
                topic = initialTopic
            }
            await load()
        }
    }

    @ViewBuilder
    private var content: some View {
        if loading && group == nil {
            OCLoadingView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorText, group == nil {
            OCErrorView(message: errorText) {
                Task { await load(force: true) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    OCAvatar(
                        url: group?.avatar ?? "",
                        size: 82,
                        corner: 22,
                        name: group?.name ?? "",
                        isGroup: true,
                        pretty: group?.hasPretty ?? false
                    )
                    .padding(.top, 28)

                    Text(group?.name ?? "群聊")
                        .font(OCFont.titleMedium)
                        .foregroundColor(OCTheme.text)
                        .padding(.top, 12)
                        .lineLimit(1)

                    Text("会议主题")
                        .font(OCFont.regular(12))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 26)

                    TextField("群会议", text: $topic)
                        .font(OCFont.regular(15))
                        .foregroundColor(OCTheme.text)
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(OCTheme.fieldBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.top, 8)
                        .onChange(of: topic) { value in
                            if value.count > 40 { topic = String(value.prefix(40)) }
                        }

                    Text("最多 40 字。与会成员会在群里看到会议入口。")
                        .font(OCFont.regular(11))
                        .foregroundColor(OCTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)

                    Button {
                        start()
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(starting ? OCTheme.orange.opacity(0.6) : OCTheme.orange)
                            if starting {
                                ProgressView().tint(.white)
                            } else {
                                Text("开始会议")
                                    .font(OCFont.semibold(15))
                                    .foregroundColor(.white)
                            }
                        }
                        .frame(height: 48)
                    }
                    .buttonStyle(.plain)
                    .disabled(starting)
                    .padding(.top, 28)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
        }
    }

    private func load(force: Bool = false) async {
        if !force, group != nil { return }
        loading = group == nil
        do {
            let detail: GroupDetailResponse = try await APIClient.shared.get(Endpoints.Path.group(groupId))
            group = detail.group
            errorText = nil
        } catch {
            errorText = OCPageError.text(of: error)
        }
        loading = false
    }

    private func start() {
        guard !starting else { return }
        starting = true
        let title = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { starting = false }
            do {
                let payload = try await CallService.startGroupMeeting(
                    groupId: groupId,
                    title: title.isEmpty ? Self.defaultTitle : title
                )
                guard let meeting = payload.meeting.id > 0 ? payload.meeting : nil,
                      let sfu = payload.sfu, sfu.enabled else {
                    app.showToast("会议服务暂不可用")
                    return
                }
                dismiss()
                onStarted(GroupMeetingTarget(
                    id: meeting.id,
                    groupId: groupId,
                    sfu: sfu,
                    title: meeting.title ?? ""
                ))
            } catch {
                app.showToast((error as? APIClientError)?.message ?? "发起群会议失败")
            }
        }
    }
}