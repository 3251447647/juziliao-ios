import SwiftUI

struct GroupMeetingStartView: View {
    let groupId: Int
    let groupName: String
    let groupAvatar: String?

    @Environment(\.dismiss) private var dismiss
    @State private var title = "群会议"
    @State private var starting = false
    @State private var errorText: String?

    private var trimmedTitle: String {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "群会议" : value
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x1B120A), Color(hex: 0x0B0B0F), Color(hex: 0x08080B)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [OCTheme.primary.opacity(0.22), Color.clear],
                center: .top,
                startRadius: 0,
                endRadius: 320
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 22) {
                    header
                    titleField
                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: 0xFF8A80))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    startButton
                    hint
                }
                .padding(.horizontal, 22)
                .padding(.top, 26)
                .padding(.bottom, 40)
            }
        }
        .navigationTitle("发起群会议")
        .ocHidesTabBar()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("取消") {
                    dismiss()
                }
                .foregroundColor(.white.opacity(0.8))
            }
        }
        .toolbarBackground(Color(hex: 0x0B0B0F), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onChange(of: title) { value in
            if value.count > 20 {
                title = String(value.prefix(20))
            }
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(OCTheme.primary.opacity(0.18))
                    .frame(width: 104, height: 104)
                    .blur(radius: 14)
                OCAvatar(
                    url: groupAvatar,
                    size: 82,
                    corner: 26,
                    name: groupName,
                    isGroup: true
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(OCTheme.primary.opacity(0.75), lineWidth: 1.2)
                )
            }
            VStack(spacing: 6) {
                Text(groupName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text("向全体群成员发起视频会议")
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.55))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    private var titleField: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("会议标题")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.6))
                Spacer(minLength: 0)
                Text("\(title.count)/20")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.35))
            }

            TextField("", text: $title)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(Color.white.opacity(0.07))
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(OCTheme.primary.opacity(0.4), lineWidth: 1)
                )
                .tint(OCTheme.primary)
        }
    }

    private var startButton: some View {
        Button(action: startMeeting) {
            ZStack {
                OCTheme.gradient
                if starting {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "video.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text("开始会议")
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundColor(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .clipShape(Capsule())
            .shadow(color: OCTheme.primary.opacity(0.35), radius: 16, x: 0, y: 8)
            .opacity(starting ? 0.75 : 1)
        }
        .buttonStyle(OCPressButtonStyle())
        .disabled(starting)
    }

    private var hint: some View {
        Text("发起后群成员会在聊天页看到「会议直播中」入口，可随时加入。")
            .font(.system(size: 12))
            .foregroundColor(.white.opacity(0.4))
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .padding(.horizontal, 16)
    }

    private func startMeeting() {
        guard !starting, groupId > 0 else { return }
        starting = true
        errorText = nil
        OCHaptics.impact(.medium)
        Task { @MainActor in
            defer { starting = false }
            do {
                let response = try await APIClient.shared.startGroupMeeting(
                    groupId: groupId,
                    title: trimmedTitle
                )
                guard let meeting = response.meeting else {
                    errorText = "会议信息异常，请稍后重试"
                    OCHaptics.error()
                    return
                }
                await AppState.shared.refreshConversations()
                await MeetingSession.shared.begin(
                    groupId: groupId,
                    groupName: groupName,
                    groupAvatar: groupAvatar,
                    kind: meeting.isCall ? "call" : "meeting",
                    isHost: true,
                    meeting: meeting,
                    conversationId: AppState.shared.conversations
                        .first(where: { $0.groupId == groupId })?.id
                )
                dismiss()
            } catch {
                errorText = (error as? ApiError)?.message ?? "发起群会议失败"
                OCHaptics.error()
            }
        }
    }
}
