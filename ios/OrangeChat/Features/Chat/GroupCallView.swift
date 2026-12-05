import SwiftUI
import LiveKit

private struct GroupCallSlot: Identifiable {
    let id: String
    let name: String
    let avatar: String?
    let vip: Int
    let isPretty: Bool
    let prettyNumber: String
    let isSpeaking: Bool
    let muted: Bool
}

/// 群语音通话页：三列九宫格，头像取自群成员资料，不作视频会议页复用。
@MainActor
struct GroupCallView: View {
    let groupId: Int
    var groupName: String = ""
    var groupAvatar: String? = nil
    var meeting: ActiveMeeting? = nil
    var isHost: Bool = false

    @ObservedObject private var session = MeetingSession.shared
    @ObservedObject private var controller = MeetingSession.shared.controller

    @State private var members: [GroupMember] = []
    @State private var loadedGroup: Group?
    @State private var showEndConfirm = false
    @State private var page = 0

    private let pageSize = 9

    private var app: AppState { AppState.shared }
    private var myUser: User? { app.me }

    private var groupTitle: String {
        if session.isActive, session.groupId == groupId,
           !session.groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return session.groupName
        }
        if !groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return groupName
        }
        if let name = loadedGroup?.name, !name.isEmpty {
            return name
        }
        return "群通话"
    }

    private var displayAvatar: String? {
        groupAvatar ?? session.groupAvatar ?? loadedGroup?.avatar
    }

    private var effectiveMeeting: ActiveMeeting? {
        meeting ?? loadedGroup?.activeCall ?? loadedGroup?.activeMeeting
    }

    private var myRole: String? {
        guard let myId = myUser?.id else { return nil }
        return members.first(where: { $0.user.id == myId })?.role
    }

    private var hostNow: Bool {
        if isHost { return true }
        if session.isActive, session.groupId == groupId, session.isHost { return true }
        if myRole == "owner" || myRole == "admin" { return true }
        guard let myId = myUser?.id else { return false }
        return effectiveMeeting?.isHost(userId: myId) ?? false
    }

    private var localSlot: GroupCallSlot {
        let name = myUser?.displayName ?? "我"
        return GroupCallSlot(
            id: "local",
            name: name.isEmpty ? "我" : name,
            avatar: myUser?.avatar,
            vip: myUser?.effectiveVipLevel ?? 0,
            isPretty: myUser?.isPretty ?? false,
            prettyNumber: myUser?.orangeNumber ?? "",
            isSpeaking: controller.localSpeaking
                || (!controller.localIdentity.isEmpty
                    && controller.speakingIds.contains(controller.localIdentity)),
            muted: controller.microphoneMuted
        )
    }

    private var slots: [GroupCallSlot] {
        var result: [GroupCallSlot] = [localSlot]
        let localId = controller.localIdentity
        let remoteIds = controller.remoteParticipantIds.filter {
            !$0.isEmpty && $0 != localId
        }
        for identity in remoteIds {
            result.append(remoteSlot(identity))
        }
        return result
    }

    private var pageCount: Int {
        max(1, Int((Double(slots.count) / Double(pageSize)).rounded(.up)))
    }

    private var currentPage: Int {
        min(max(page, 0), pageCount - 1)
    }

    private var pagedSlots: [GroupCallSlot] {
        let start = currentPage * pageSize
        return Array(slots.dropFirst(start).prefix(pageSize))
    }

    var body: some View {
        ZStack {
            Color(hex: 0x07110C).ignoresSafeArea()

            RadialGradient(
                colors: [Color(hex: 0x34C759).opacity(0.18), Color.clear],
                center: .top,
                startRadius: 0,
                endRadius: 420
            )
            .ignoresSafeArea()

            content
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .task {
            await loadMembers()
            await session.begin(
                groupId: groupId,
                groupName: groupTitle,
                groupAvatar: displayAvatar,
                kind: "call",
                isHost: hostNow,
                meeting: effectiveMeeting,
                conversationId: session.conversationId > 0 ? session.conversationId : nil
            )
        }
        .onChange(of: slots.count) { _ in
            if page > pageCount - 1 {
                page = max(0, pageCount - 1)
            }
        }
        .alert("结束群通话", isPresented: $showEndConfirm) {
            Button("取消", role: .cancel) {}
            Button("结束通话", role: .destructive) {
                Task { await session.end() }
            }
        } message: {
            Text("结束后所有成员将离开通话，通话入口也会关闭。")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch controller.state {
        case .idle, .connecting:
            connectingView
        case .failed(let message):
            failedView(message)
        case .connected:
            callContent
        }
    }

    private var connectingView: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color(hex: 0x34C759).opacity(0.16))
                    .frame(width: 112, height: 112)
                    .blur(radius: 20)
                OCAvatar(
                    url: displayAvatar,
                    size: 84,
                    corner: 28,
                    name: groupTitle,
                    isGroup: true
                )
            }

            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: Color(hex: 0x34C759)))
                .scaleEffect(1.15)

            VStack(spacing: 6) {
                Text("正在接入群通话…")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                Text("正在连接语音服务，请稍候")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.45))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func failedView(_ message: String) -> some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.06))
                    .frame(width: 76, height: 76)
                Image(systemName: "phone.slash.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundColor(Color(hex: 0x34C759))
            }

            Text(message)
                .font(.system(size: 15))
                .foregroundColor(.white.opacity(0.82))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            if message.contains("权限") {
                Button {
                    OCPermission.openSettings()
                } label: {
                    Text("去设置")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 24)
                        .frame(height: 38)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Button {
                OCHaptics.selection()
                Task { await session.leave() }
            } label: {
                Text("返回群聊")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 28)
                    .frame(height: 42)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
            }
            .buttonStyle(OCPressButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var callContent: some View {
        VStack(spacing: 0) {
            topBar
            participantGrid
            controlsBar
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                OCHaptics.selection()
                Task { await session.leave() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("退出通话")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(groupTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if hostNow {
                        Text("主持人")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(Color(hex: 0x34C759))
                            .padding(.horizontal, 6)
                            .frame(height: 16)
                            .background(Color(hex: 0x34C759).opacity(0.14))
                            .clipShape(Capsule())
                    }
                }

                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(hex: 0x34C759))
                        .frame(width: 5, height: 5)
                    Text(statusText)
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(CallOverlayView.timeText(session.elapsedSeconds))
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundColor(.white.opacity(0.8))
            }

            Button {
                OCHaptics.selection()
                session.minimize()
            } label: {
                Image(systemName: "rectangle.compress.vertical")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white.opacity(0.8))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("最小化")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var statusText: String {
        let count = max(1, controller.participantCount)
        if count <= 1 {
            return "等待成员加入…"
        }
        if pageCount > 1 {
            return "群通话中 · \(count) 人 · 第 \(currentPage + 1)/\(pageCount) 页"
        }
        return "群通话中 · \(count) 人"
    }

    private var participantGrid: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let pageSlots = pagedSlots
                let layoutCount = slots.count > pageSize ? pageSize : pageSlots.count
                let metrics = gridMetrics(count: layoutCount, size: geo.size)

                if pageSlots.count == 1, let slot = pageSlots.first {
                    participantCell(
                        slot,
                        width: metrics.cellWidth,
                        height: metrics.cellHeight
                    )
                    .frame(width: metrics.cellWidth, height: metrics.cellHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    LazyVGrid(columns: metrics.columns, spacing: metrics.spacing) {
                        ForEach(pageSlots) { slot in
                            participantCell(
                                slot,
                                width: metrics.cellWidth,
                                height: metrics.cellHeight
                            )
                            .frame(width: metrics.cellWidth, height: metrics.cellHeight)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if pageCount > 1 {
                pagerBar
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .layoutPriority(1)
    }

    private struct CallGridMetrics {
        let columns: [GridItem]
        let cellWidth: CGFloat
        let cellHeight: CGFloat
        let spacing: CGFloat
    }

    private func gridMetrics(count: Int, size: CGSize) -> CallGridMetrics {
        let spacing: CGFloat = 10
        let total = max(1, count)
        let columns: Int
        let rows: Int

        if total == 1 {
            columns = 1
            rows = 1
        } else if total == 2 {
            columns = 2
            rows = 1
        } else if total <= 4 {
            columns = 2
            rows = 2
        } else {
            columns = 3
            rows = Int((Double(total) / 3.0).rounded(.up))
        }

        var cellWidth = max(40, (max(0, size.width) - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        var cellHeight = max(60, (max(0, size.height) - spacing * CGFloat(rows - 1)) / CGFloat(rows))

        if total == 1 {
            cellWidth = min(cellWidth, 360)
            cellHeight = min(cellHeight, cellWidth * 1.12)
        } else if total == 2 {
            cellHeight = min(cellHeight, cellWidth * 1.32)
        }

        let items = Array(
            repeating: GridItem(.fixed(cellWidth), spacing: spacing),
            count: columns
        )
        return CallGridMetrics(
            columns: items,
            cellWidth: cellWidth,
            cellHeight: cellHeight,
            spacing: spacing
        )
    }

    private func participantCell(
        _ slot: GroupCallSlot,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let hasBadges = slot.vip > 0 || slot.isPretty
        let avatar = avatarSize(width: width, height: height, showBadges: hasBadges)
        let nameSize: CGFloat = width < 96 ? 10 : (width < 150 ? 11.5 : 14)
        let badgeHeight: CGFloat = width < 96 ? 12 : (width < 150 ? 14 : 16)

        return ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    slot.isSpeaking
                        ? Color(hex: 0x34C759).opacity(0.12)
                        : Color.white.opacity(0.05)
                )

            VStack(spacing: 6) {
                avatarView(slot, size: avatar)

                Text(slot.name)
                    .font(.system(size: nameSize, weight: .semibold))
                    .foregroundColor(
                        OCTheme.nicknameColor(
                            vipLevel: slot.vip,
                            pretty: slot.isPretty,
                            fallback: .white.opacity(0.9)
                        )
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 4)

                if hasBadges {
                    OCMemberBadges(
                        vipLevel: slot.vip,
                        pretty: slot.isPretty,
                        height: badgeHeight
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: badgeHeight, alignment: .center)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)

            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    if slot.muted {
                        Image(systemName: "mic.slash.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.white.opacity(0.9))
                            .frame(width: 20, height: 20)
                            .background(Color(hex: 0xFF3B30).opacity(0.85))
                            .clipShape(Circle())
                    }
                }
            }
            .padding(8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(
                    slot.isSpeaking
                        ? Color(hex: 0x34C759).opacity(0.75)
                        : Color.white.opacity(0.06),
                    lineWidth: slot.isSpeaking ? 1.4 : 0.7
                )
        )
        .shadow(
            color: slot.isSpeaking ? Color(hex: 0x34C759).opacity(0.25) : .clear,
            radius: 12
        )
        .animation(.easeInOut(duration: 0.18), value: slot.isSpeaking)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(slot.name)\(slot.isSpeaking ? "，正在说话" : "")\(slot.muted ? "，已静音" : "")"
        )
    }

    private func avatarSize(width: CGFloat, height: CGFloat, showBadges: Bool) -> CGFloat {
        let reserved = showBadges ? 80 : 58
        let maxByWidth = width - 32
        let maxByHeight = height - CGFloat(reserved)
        let cap: CGFloat = width >= 260 ? 132 : 96
        return min(cap, max(24, min(maxByWidth, maxByHeight)))
    }

    private func avatarView(_ slot: GroupCallSlot, size: CGFloat) -> some View {
        ZStack {
            if slot.isSpeaking {
                Circle()
                    .fill(Color(hex: 0x34C759).opacity(0.28))
                    .frame(width: size + 16, height: size + 16)
                    .blur(radius: 14)
            }

            OCAvatar(
                url: slot.avatar,
                size: size,
                name: slot.name,
                vipLevel: slot.vip,
                pretty: slot.isPretty,
                glow: false
            )
            .overlay(
                Circle()
                    .stroke(
                        slot.isSpeaking ? Color(hex: 0x34C759) : Color.clear,
                        lineWidth: 2.2
                    )
            )
            .shadow(
                color: slot.isSpeaking ? Color(hex: 0x34C759).opacity(0.55) : .clear,
                radius: 8
            )
        }
        .frame(width: size + 20, height: size + 20)
    }

    private var pagerBar: some View {
        HStack(spacing: 14) {
            pagerButton(
                icon: "chevron.left",
                label: "上一页",
                disabled: currentPage == 0
            ) {
                page = max(0, currentPage - 1)
            }

            Text("\(currentPage + 1) / \(pageCount)")
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundColor(.white.opacity(0.7))

            pagerButton(
                icon: "chevron.right",
                label: "下一页",
                disabled: currentPage >= pageCount - 1
            ) {
                page = min(pageCount - 1, currentPage + 1)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func pagerButton(
        icon: String,
        label: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            guard !disabled else { return }
            OCHaptics.selection()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white.opacity(disabled ? 0.25 : 0.85))
                .frame(width: 28, height: 28)
                .background(Color.white.opacity(disabled ? 0.03 : 0.08))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(label)
    }

    private var controlsBar: some View {
        HStack(spacing: 12) {
            controlButton(
                icon: controller.microphoneMuted ? "mic.slash.fill" : "mic.fill",
                title: controller.microphoneMuted ? "已静音" : "麦克风",
                tint: controller.microphoneMuted ? Color(hex: 0xFF5A52) : .white,
                fill: Color.white.opacity(controller.microphoneMuted ? 0.06 : 0.12)
            ) {
                OCHaptics.selection()
                controller.toggleMicrophone()
            }

            Spacer(minLength: 12)

            if hostNow {
                callPill(
                    icon: "xmark",
                    title: "退出",
                    tint: .white.opacity(0.72),
                    fill: Color.white.opacity(0.14)
                ) {
                    OCHaptics.selection()
                    Task { await session.leave() }
                }

                callPill(
                    icon: "phone.down.fill",
                    title: "结束通话",
                    tint: .white,
                    fill: Color(hex: 0xFF3B30)
                ) {
                    OCHaptics.selection()
                    showEndConfirm = true
                }
            } else {
                callPill(
                    icon: "phone.down.fill",
                    title: "离开",
                    tint: .white,
                    fill: Color(hex: 0xFF3B30)
                ) {
                    OCHaptics.selection()
                    Task { await session.leave() }
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: [Color.black.opacity(0.08), Color.black.opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func callPill(
        icon: String,
        title: String,
        tint: Color,
        fill: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundColor(tint)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(fill)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func controlButton(
        icon: String,
        title: String,
        tint: Color,
        fill: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(fill)
                        .frame(width: 50, height: 50)
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(tint)
                }
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.65))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func loadMembers() async {
        guard groupId > 0 else { return }
        do {
            let detail: GroupDetailResponse = try await APIClient.shared.get("/groups/\(groupId)")
            loadedGroup = detail.group
            members = detail.isMembersHidden ? [] : detail.members
        } catch {}
    }

    private func remoteSlot(_ identity: String) -> GroupCallSlot {
        let member = members.first(where: { String($0.user.id) == identity })
        let fallbackName = controller.participantNames[identity] ?? "群成员"
        let name = member?.displayName ?? fallbackName
        return GroupCallSlot(
            id: identity,
            name: name.isEmpty ? "群成员" : name,
            avatar: member?.user.avatar,
            vip: member?.user.effectiveVipLevel ?? 0,
            isPretty: member?.user.isPretty ?? false,
            prettyNumber: member?.user.orangeNumber ?? "",
            isSpeaking: controller.speakingIds.contains(identity),
            muted: false
        )
    }
}
