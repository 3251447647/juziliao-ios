import SwiftUI
import AVFoundation
import UIKit
import LiveKit

struct GroupMeetingVideoTile: Identifiable {
    let id: String
    let identity: String
    let name: String
    let track: VideoTrack
    let isScreen: Bool
}

/// 成员条数据：identity 为 LiveKit 参与者身份（即用户 ID 字符串）。
struct MeetingMemberItem: Identifiable {
    let id: String
    let identity: String
    let name: String
    let avatar: String?
    let vipLevel: Int
    let isPretty: Bool
    let isLocal: Bool
    let isSpeaking: Bool
    let isMuted: Bool
}

final class GroupMeetingController: NSObject, ObservableObject {
    enum MeetingState: Equatable {
        case idle
        case connecting
        case connected
        case failed(String)
    }

    @Published private(set) var state: MeetingState = .idle
    @Published private(set) var meeting: ActiveMeeting?
    @Published private(set) var remoteScreenTrack: VideoTrack?
    @Published private(set) var remoteVideos: [GroupMeetingVideoTile] = []
    @Published private(set) var localVideoTrack: VideoTrack?
    @Published private(set) var microphoneMuted = false
    @Published private(set) var cameraEnabled = false
    @Published private(set) var screenSharing = false
    @Published private(set) var speakingIds: Set<String> = []
    /// 麦克风静音身份集合：远端取音频轨 isMuted（未发布麦克风视为静音），本地取本地音频轨。
    @Published private(set) var mutedIds: Set<String> = []
    /// 已被移出会议的成员：媒体层断开前先隐藏，避免残影。
    @Published private(set) var removedIdentities: Set<String> = []
    @Published private(set) var participantCount = 1
    @Published private(set) var remoteParticipantIds: [String] = []
    @Published private(set) var participantNames: [String: String] = [:]
    @Published private(set) var localIdentity = ""
    @Published private(set) var localSpeaking = false
    @Published private(set) var comments: [GroupMeetingComment] = []

    private(set) var room: Room?
    private var hostId: Int?
    private var isHost = false
    private var disconnecting = false
    private var loadingComments = false

    func join(groupId: Int, isHost: Bool, isCall: Bool = false) async {
        self.isHost = isHost
        let label = isCall ? "群通话" : "群会议"
        onMain {
            self.state = .connecting
            self.comments = []
        }

        let microphoneAllowed = await requestMicrophone()
        guard microphoneAllowed else {
            fail("缺少麦克风权限，无法加入\(label)")
            return
        }

        do {
            let response = isCall
                ? try await APIClient.shared.joinGroupCall(groupId: groupId)
                : try await APIClient.shared.joinGroupMeeting(groupId: groupId)
            if let meeting = response.meeting {
                hostId = meeting.starterId
                onMain { self.meeting = meeting }
            }
            guard let sfu = response.sfu,
                  sfu.isEnabled,
                  let url = sfu.connectURL,
                  let token = sfu.connectToken else {
                fail(response.meeting == nil ? "\(label)已结束" : "\(label)服务未配置")
                return
            }

            configureAudioSession()
            let options = RoomOptions(
                defaultScreenShareCaptureOptions: ScreenShareCaptureOptions(
                    appAudio: true,
                    useBroadcastExtension: false
                ),
                adaptiveStream: true,
                dynacast: true
            )
            let newRoom = Room(delegate: self, roomOptions: options)
            room = newRoom
            try await newRoom.connect(url: url, token: token)
            try? await newRoom.localParticipant.setMicrophone(enabled: true)

            if isHost, !isCall {
                let cameraAllowed = await requestCamera()
                if cameraAllowed {
                    try? await newRoom.localParticipant.setCamera(enabled: true)
                } else {
                    toast("相机权限未开启，已以语音方式加入会议")
                }
            }

            refreshTracks(from: newRoom)
            onMain {
                self.microphoneMuted = false
                self.state = .connected
            }
        } catch {
            let message = (error as? ApiError)?.message ?? "\(label)连接失败"
            fail(message)
            await teardown()
        }
    }

    func disconnect() async {
        await teardown()
        onMain {
            self.state = .idle
            self.meeting = nil
            self.comments = []
        }
    }

    func leave(groupId: Int) async {
        await disconnect()
    }

    func toggleMicrophone() {
        let target = microphoneMuted
        guard let room else {
            onMain { self.microphoneMuted = !target }
            return
        }
        Task {
            do {
                try await room.localParticipant.setMicrophone(enabled: target)
                self.onMain { self.microphoneMuted = !target }
            } catch {
                self.toast("麦克风切换失败")
            }
        }
    }

    /// 指定麦克风开关：被主持人禁言时由信令事件调用 setMicrophone(enabled: false)。
    func setMicrophone(enabled: Bool) {
        guard let room else {
            onMain { self.microphoneMuted = !enabled }
            return
        }
        Task {
            try? await room.localParticipant.setMicrophone(enabled: enabled)
            self.onMain { self.microphoneMuted = !enabled }
            self.refreshTracks(from: room)
        }
    }

    /// 管理操作后的乐观更新：静音角标立即生效，随后由轨道状态覆盖。
    func applyMuteState(identity: String, muted: Bool) {
        guard !identity.isEmpty else { return }
        onMain {
            if muted {
                self.mutedIds.insert(identity)
            } else {
                self.mutedIds.remove(identity)
            }
        }
    }

    /// 被移出会议：先隐藏成员条中的目标，房间断开后自然消失。
    func applyKicked(identity: String) {
        guard !identity.isEmpty else { return }
        onMain {
            self.removedIdentities.insert(identity)
            self.remoteParticipantIds.removeAll { $0 == identity }
            self.remoteVideos.removeAll { $0.identity == identity }
            self.participantNames[identity] = nil
        }
    }

    func toggleCamera() {
        let target = !cameraEnabled
        guard let room else { return }
        Task {
            if target {
                let allowed = await self.requestCamera()
                guard allowed else {
                    self.toast("请在设置中开启相机权限")
                    return
                }
            }
            do {
                try await room.localParticipant.setCamera(enabled: target)
                self.refreshLocalTrack(from: room)
                self.onMain { self.cameraEnabled = target }
            } catch {
                self.toast("摄像头切换失败")
            }
        }
    }

    func toggleScreenShare() {
        guard isHost, let room else { return }
        // TODO: 接入 ReplayKit Broadcast Upload Extension，支持后台与跨 App 屏幕共享。
        let target = !screenSharing
        Task {
            do {
                _ = try await room.localParticipant.setScreenShare(enabled: target)
                self.onMain { self.screenSharing = target }
            } catch {
                self.toast("屏幕共享失败")
            }
        }
    }

    func sendComment(groupId: Int, text: String) async -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return false }
        do {
            let _: EmptyResponse = try await APIClient.shared.sendGroupMeetingComment(
                groupId: groupId,
                text: value
            )
            await loadComments(groupId: groupId)
            return true
        } catch {
            toast((error as? ApiError)?.message ?? "评论发送失败")
            return false
        }
    }

    func runCommentPolling(groupId: Int) async {
        while !Task.isCancelled {
            await loadComments(groupId: groupId)
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    func loadComments(groupId: Int) async {
        guard !loadingComments else { return }
        loadingComments = true
        defer { loadingComments = false }
        do {
            let response = try await APIClient.shared.groupMeetingComments(groupId: groupId)
            mergeComments(response.comments)
        } catch {}
    }

    private func mergeComments(_ incoming: [GroupMeetingComment]) {
        guard !incoming.isEmpty else { return }
        onMain {
            let existing = Set(self.comments.map { $0.id })
            let additions = incoming.filter { !existing.contains($0.id) }
            guard !additions.isEmpty else { return }
            self.comments.append(contentsOf: additions)
            self.comments.sort { lhs, rhs in
                let left = lhs.createdAt ?? 0
                let right = rhs.createdAt ?? 0
                if left == right { return lhs.id < rhs.id }
                return left < right
            }
            if self.comments.count > 300 {
                self.comments.removeFirst(self.comments.count - 300)
            }
        }
    }

    private func refreshTracks(from source: Room) {
        guard room === source else { return }
        let hostKey = hostId.map { String($0) }
        let participants = source.remoteParticipants.values.sorted { lhs, rhs in
            let left = lhs.identity?.stringValue ?? ""
            let right = rhs.identity?.stringValue ?? ""
            if left == hostKey { return true }
            if right == hostKey { return false }
            return left < right
        }

        var screen: VideoTrack?
        var videos: [GroupMeetingVideoTile] = []
        var identities: [String] = []
        var names: [String: String] = [:]
        var muted: Set<String> = []
        for participant in participants {
            let identity = participant.identity?.stringValue ?? ""
            let name = participant.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (name?.isEmpty == false ? name! : identity)
            if !identity.isEmpty {
                identities.append(identity)
                names[identity] = displayName
                // 未发布麦克风轨也视为静音，成员条需要给小角标。
                let micPublications = participant.audioTracks.filter {
                    $0.source != .screenShareAudio
                }
                let hasLiveMic = micPublications.contains { !$0.isMuted }
                if !hasLiveMic {
                    muted.insert(identity)
                }
            }
            let screenPublications = participant.videoTracks.filter {
                $0.source == .screenShareVideo
            }
            if screen == nil,
               let publication = screenPublications.first(where: { !$0.isMuted })
                    ?? screenPublications.first,
               let track = publication.track as? VideoTrack {
                screen = track
            }
            let cameraPublications = participant.videoTracks.filter {
                $0.source == .camera
            }
            if let publication = cameraPublications.first(where: { !$0.isMuted })
                ?? cameraPublications.first,
               let track = publication.track as? VideoTrack {
                videos.append(
                    GroupMeetingVideoTile(
                        id: "\(identity)-camera",
                        identity: identity,
                        name: displayName,
                        track: track,
                        isScreen: false
                    )
                )
            }
        }

        let localTrack = source.localParticipant.videoTracks
            .first(where: { $0.source == .camera })?
            .track as? VideoTrack
        let speaking = Set(source.activeSpeakers.compactMap { $0.identity?.stringValue })
        let localIdentity = source.localParticipant.identity?.stringValue ?? ""
        let localSpeaking = !localIdentity.isEmpty
            && source.activeSpeakers.contains { $0.identity?.stringValue == localIdentity }
        let localMicMuted = source.localParticipant.audioTracks
            .first { $0.source != .screenShareAudio }?
            .isMuted

        onMain {
            // 已被移出会议的成员在媒体层断开前先隐藏，避免出现残影。
            let removed = self.removedIdentities
            let visibleIds = identities.filter { !removed.contains($0) }
            let localMuted = localMicMuted ?? self.microphoneMuted
            var nextMuted = muted.subtracting(removed)
            if localMuted, !localIdentity.isEmpty {
                nextMuted.insert(localIdentity)
            }

            self.remoteScreenTrack = screen
            self.remoteVideos = videos.filter { !removed.contains($0.identity) }
            self.localVideoTrack = localTrack
            self.speakingIds = speaking.subtracting(removed)
            self.mutedIds = nextMuted
            self.participantCount = max(1, visibleIds.count + 1)
            self.remoteParticipantIds = visibleIds
            self.participantNames = names
            self.localIdentity = localIdentity
            self.localSpeaking = localSpeaking
            self.microphoneMuted = localMuted
        }
    }

    private func refreshLocalTrack(from source: Room) {
        guard room === source else { return }
        let publication = source.localParticipant.videoTracks.first {
            $0.source == .camera
        }
        let track = publication?.track as? VideoTrack
        onMain {
            self.localVideoTrack = track
            self.cameraEnabled = publication?.isMuted == false
        }
    }

    private func teardown() async {
        disconnecting = true
        let current = room
        room = nil
        current?.remove(delegate: self)
        await current?.disconnect()
        disconnecting = false
        onMain {
            self.remoteScreenTrack = nil
            self.remoteVideos = []
            self.localVideoTrack = nil
            self.microphoneMuted = false
            self.cameraEnabled = false
            self.screenSharing = false
            self.speakingIds = []
            self.mutedIds = []
            self.removedIdentities = []
            self.participantCount = 1
            self.remoteParticipantIds = []
            self.participantNames = [:]
            self.localIdentity = ""
            self.localSpeaking = false
        }
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
    }

    private func fail(_ message: String) {
        onMain { self.state = .failed(message) }
    }

    private func toast(_ text: String) {
        Task { @MainActor in
            AppState.shared.showToast(text)
        }
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: [.defaultToSpeaker, .allowBluetooth]
        )
        try? session.setActive(true)
    }

    private func requestMicrophone() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func requestCamera() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVCaptureDevice.requestAccess(for: .video) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func onMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }
}

extension GroupMeetingController: RoomDelegate {
    func room(_ room: Room, participantDidConnect participant: RemoteParticipant) {
        refreshTracks(from: room)
    }

    func room(_ room: Room, participantDidDisconnect participant: RemoteParticipant) {
        refreshTracks(from: room)
    }

    func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) {
        refreshTracks(from: room)
    }

    func room(_ room: Room, participant: RemoteParticipant, didUnsubscribeTrack publication: RemoteTrackPublication) {
        refreshTracks(from: room)
    }

    func room(_ room: Room, participant: RemoteParticipant, didPublishTrack publication: RemoteTrackPublication) {
        refreshTracks(from: room)
    }

    func room(_ room: Room, participant: RemoteParticipant, didUnpublishTrack publication: RemoteTrackPublication) {
        refreshTracks(from: room)
    }

    func room(_ room: Room, participant: Participant, trackPublication: TrackPublication, didUpdateIsMuted isMuted: Bool) {
        refreshTracks(from: room)
    }

    func room(_ room: Room, didUpdateSpeakingParticipants participants: [Participant]) {
        refreshTracks(from: room)
    }

    func room(_ room: Room, participant: Participant, didUpdateState state: ParticipantState) {
        refreshTracks(from: room)
    }

    func room(_ room: Room, didUpdateConnectionState connectionState: ConnectionState, from oldConnectionState: ConnectionState) {
        guard connectionState == .disconnected, self.room === room, !disconnecting else { return }
        onMain {
            if case .connected = self.state {
                self.state = .failed("会话连接已断开")
            }
            self.remoteScreenTrack = nil
            self.remoteVideos = []
            self.localVideoTrack = nil
            self.remoteParticipantIds = []
            self.participantNames = [:]
            self.localIdentity = ""
            self.localSpeaking = false
            self.mutedIds = []
            self.removedIdentities = []
        }
    }
}

@MainActor
struct GroupMeetingView: View {
    let groupId: Int
    let groupName: String
    let groupAvatar: String?
    var meeting: ActiveMeeting? = nil
    var meetingTitle: String = "群会议"
    var isHost: Bool = false
    /// meeting=群会议；call=群通话（隐藏摄像头与屏幕共享）。
    var kind: String = "meeting"

    @ObservedObject private var session = MeetingSession.shared
    @ObservedObject private var controller = MeetingSession.shared.controller
    @State private var commentText = ""
    @State private var showEndConfirm = false
    @State private var showComments = true
    @FocusState private var commentFocused: Bool

    /// 群成员头像反查表：identity（用户 ID 字符串）→ 用户资料。
    @State private var memberUsers: [Int: User] = [:]
    @State private var myRole = ""
    @State private var groupOwnerId: Int?
    @State private var actionTarget: MeetingMemberItem?
    @State private var kickTarget: MeetingMemberItem?
    @State private var showKickConfirm = false
    @State private var memberBusy = false
    @State private var speakingPulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var app: AppState { AppState.shared }

    private var isCall: Bool {
        kind == "call" || meeting?.isCall == true || (session.isActive && session.groupId == groupId && session.isCall)
    }

    private var title: String {
        if session.isActive, session.groupId == groupId {
            return session.title
        }
        return meeting?.displayTitle ?? meetingTitle
    }

    private var stageTrack: VideoTrack? {
        controller.remoteScreenTrack
            ?? controller.remoteVideos.first?.track
            ?? controller.localVideoTrack
    }

    private var stageName: String {
        if controller.remoteScreenTrack != nil { return "屏幕共享" }
        if let first = controller.remoteVideos.first { return first.name }
        if controller.localVideoTrack != nil { return "我" }
        return groupName
    }

    private var isHostNow: Bool {
        if isHost { return true }
        if session.isActive, session.groupId == groupId, session.isHost { return true }
        guard let myId = app.me?.id else { return false }
        if let ownerId = groupOwnerId, ownerId == myId { return true }
        let role = myRole.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if role == "owner" || role == "admin" { return true }
        if let current = meeting ?? controller.meeting, current.isHost(userId: myId) { return true }
        return false
    }

    private var canManageMembers: Bool { isHostNow }

    /// 成员条：自己固定在后，其他成员按控制器顺序；已被移出会议的成员不再展示。
    private var memberItems: [MeetingMemberItem] {
        var items: [MeetingMemberItem] = []
        let me = app.me
        let localId = controller.localIdentity
        items.append(
            MeetingMemberItem(
                id: "local",
                identity: localId,
                name: me?.displayName ?? "我",
                avatar: me?.avatar,
                vipLevel: me?.effectiveVipLevel ?? 0,
                isPretty: me?.isPretty ?? false,
                isLocal: true,
                isSpeaking: controller.localSpeaking
                    || (!localId.isEmpty && controller.speakingIds.contains(localId)),
                isMuted: controller.microphoneMuted
                    || (!localId.isEmpty && controller.mutedIds.contains(localId))
            )
        )
        for identity in controller.remoteParticipantIds {
            guard !identity.isEmpty, identity != localId else { continue }
            guard !controller.removedIdentities.contains(identity) else { continue }
            let uid = Int(identity)
            let user = uid.flatMap { memberUsers[$0] }
            let participantName = controller.participantNames[identity] ?? ""
            let fallbackName = participantName.isEmpty ? "群成员" : participantName
            items.append(
                MeetingMemberItem(
                    id: identity,
                    identity: identity,
                    name: user?.displayName ?? fallbackName,
                    avatar: user?.avatar,
                    vipLevel: user?.effectiveVipLevel ?? 0,
                    isPretty: user?.isPretty ?? false,
                    isLocal: false,
                    isSpeaking: controller.speakingIds.contains(identity),
                    isMuted: controller.mutedIds.contains(identity)
                )
            )
        }
        return items
    }

    /// 头部副标题：优先第一个说话的远端成员，否则正在说话的自己。
    private var speakingName: String? {
        if let remote = memberItems.first(where: { !$0.isLocal && $0.isSpeaking }) {
            return remote.name
        }
        if let local = memberItems.first(where: { $0.isLocal && $0.isSpeaking }) {
            return local.name
        }
        return nil
    }

    var body: some View {
        ZStack {
            Color(hex: 0x08080B).ignoresSafeArea()

            RadialGradient(
                colors: [OCTheme.primary.opacity(0.14), Color.clear],
                center: .top,
                startRadius: 0,
                endRadius: 380
            )
            .ignoresSafeArea()

            content
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .task {
            await session.begin(
                groupId: groupId,
                groupName: groupName,
                groupAvatar: groupAvatar,
                kind: kind,
                isHost: isHost,
                meeting: meeting
            )
        }
        .task {
            await loadMemberDirectory()
        }
        .alert(isCall ? "结束群通话" : "结束会议", isPresented: $showEndConfirm) {
            Button("取消", role: .cancel) {}
            Button(isCall ? "结束通话" : "结束会议", role: .destructive) {
                endMeeting()
            }
        } message: {
            Text(isCall ? "结束后所有成员将离开通话，通话入口也会关闭。" : "结束后所有成员将离开会议，直播入口也会关闭。")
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
            meetingContent
        }
    }

    private var connectingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: OCTheme.primary))
                .scaleEffect(1.2)
            Text(isCall ? "正在接入群通话…" : "正在连接会议…")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.7))
        }
    }

    private func failedView(_ message: String) -> some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.06))
                    .frame(width: 74, height: 74)
                Image(systemName: isCall ? "phone.slash.fill" : "video.slash.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundColor(OCTheme.primary)
            }
            Text(message)
                .font(.system(size: 15))
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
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
                closeMeeting()
            } label: {
                Text("返回聊天")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 26)
                    .frame(height: 42)
                    .background(OCTheme.gradient)
                    .clipShape(Capsule())
            }
            .buttonStyle(OCPressButtonStyle())
        }
    }

    private var meetingContent: some View {
        VStack(spacing: 0) {
            topBar
            stage
            if controller.remoteScreenTrack == nil {
                memberStrip(compact: false)
            }
            if showComments {
                commentsPanel
            }
            commentComposer
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            controlsBar
        }
        .confirmationDialog(
            actionTarget?.name ?? "成员操作",
            isPresented: memberActionsPresented,
            titleVisibility: .visible,
            presenting: actionTarget
        ) { target in
            if target.isMuted {
                Button("解除静音") { requestMute(target, muted: false) }
            } else {
                Button("静音") { requestMute(target, muted: true) }
            }
            Button("移出会议", role: .destructive) {
                kickTarget = target
                actionTarget = nil
                // 等确认菜单完全收起后再弹二次确认，避免两个弹窗相互顶掉。
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    showKickConfirm = true
                }
            }
            Button("取消", role: .cancel) { actionTarget = nil }
        } message: { target in
            Text("仅主持人或群管理可管理会议成员。")
        }
        .alert("移出会议", isPresented: $showKickConfirm, presenting: kickTarget) { target in
            Button("取消", role: .cancel) { kickTarget = nil }
            Button("移出", role: .destructive) { requestKick(target) }
        } message: { target in
            Text("确定将「\(target.name)」移出当前会议？")
        }
    }

    private var memberActionsPresented: Binding<Bool> {
        Binding(
            get: { actionTarget != nil },
            set: { presented in
                if !presented { actionTarget = nil }
            }
        )
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                closeMeeting()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            VStack(spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle()
                        .fill(OCTheme.primary)
                        .frame(width: 5, height: 5)
                    Text(isCall ? "通话中 · \(controller.participantCount) 人" : "直播中 · \(controller.participantCount) 人")
                        .font(.system(size: 10.5))
                        .foregroundColor(.white.opacity(0.55))
                }
                if let speakingName {
                    Text("正在说话：\(speakingName)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(OCTheme.online)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 0)

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    showComments.toggle()
                }
            } label: {
                Image(systemName: showComments ? "text.bubble.fill" : "text.bubble")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(showComments ? OCTheme.primary : .white.opacity(0.8))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("评论")

            Button {
                OCHaptics.selection()
                commentFocused = false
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
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var stage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(0.035))

            if let track = stageTrack {
                LiveKitVideoTile(track: track)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else {
                VStack(spacing: 12) {
                    OCAvatar(
                        url: groupAvatar,
                        size: 82,
                        corner: 26,
                        name: groupName,
                        isGroup: true
                    )
                    Text(isCall ? "等待成员加入…" : "等待画面…")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.5))
                }
            }

            if controller.remoteScreenTrack != nil {
                VStack {
                    HStack {
                        HStack(spacing: 5) {
                            Image(systemName: "rectangle.on.rectangle")
                                .font(.system(size: 10, weight: .semibold))
                            Text("屏幕共享")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(OCTheme.primary.opacity(0.9))
                        .clipShape(Capsule())
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
            }

            VStack {
                Spacer(minLength: 0)
                HStack {
                    Text(stageName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.8))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(Color.black.opacity(0.42))
                        .clipShape(Capsule())
                    Spacer(minLength: 0)
                }
                .padding(12)
            }
            .opacity(controller.remoteScreenTrack == nil ? 1 : 0)

            if controller.remoteScreenTrack != nil {
                VStack {
                    Spacer(minLength: 0)
                    memberStrip(compact: true)
                        .padding(.bottom, 6)
                        .background(
                            LinearGradient(
                                colors: [Color.black.opacity(0), Color.black.opacity(0.55)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            } else {
                participantStrip
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 42)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .layoutPriority(1)
    }

    // MARK: 成员条

    /// 横向成员条：说话中头像外圈描边呼吸 + 昵称变绿加粗，静音成员右上角带角标。
    private func memberStrip(compact: Bool) -> some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: compact ? 10 : 14) {
                    ForEach(memberItems) { item in
                        memberBadge(item, compact: compact)
                    }
                }
                .padding(.horizontal, compact ? 12 : 14)
                .padding(.vertical, compact ? 4 : 7)
            }

            if memberBusy {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .scaleEffect(0.65)
                    .padding(.trailing, 12)
            }
        }
        .onAppear(perform: startSpeakingPulse)
    }

    private func memberBadge(_ item: MeetingMemberItem, compact: Bool) -> some View {
        let size: CGFloat = compact ? 28 : 44
        let interactive = canManageMembers && !item.isLocal && !memberBusy
        return VStack(spacing: compact ? 3 : 5) {
            ZStack {
                if item.isSpeaking {
                    Circle()
                        .stroke(OCTheme.online, lineWidth: 2)
                        .frame(width: size + 8, height: size + 8)
                        .opacity(speakingPulse ? 0.25 : 1)
                        .scaleEffect(speakingPulse ? 1.06 : 1)
                }
                OCAvatar(
                    url: item.avatar,
                    size: size,
                    name: item.name,
                    vipLevel: item.vipLevel,
                    pretty: item.isPretty
                )
                .overlay(
                    Circle()
                        .stroke(
                            item.isSpeaking ? OCTheme.online : Color.clear,
                            lineWidth: 2
                        )
                )
                if item.isMuted {
                    Image(systemName: "mic.slash.fill")
                        .font(.system(size: compact ? 6.5 : 8, weight: .bold))
                        .foregroundColor(.white.opacity(0.92))
                        .frame(width: compact ? 14 : 16, height: compact ? 14 : 16)
                        .background(Color(hex: 0x2A2A32))
                        .clipShape(Circle())
                        .frame(
                            width: size + 8,
                            height: size + 8,
                            alignment: .topTrailing
                        )
                }
            }
            .frame(width: size + 8, height: size + 8)

            HStack(spacing: 2) {
                Text(item.name)
                    .font(.system(size: compact ? 9 : 10.5, weight: item.isSpeaking ? .semibold : .regular))
                    .foregroundColor(item.isSpeaking ? OCTheme.online : .white.opacity(0.8))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if item.isLocal {
                    Text("我")
                        .font(.system(size: compact ? 7.5 : 8.5))
                        .foregroundColor(.white.opacity(0.42))
                }
            }
            .frame(maxWidth: compact ? 62 : 74)
        }
        .contentShape(Rectangle())
        .onTapGesture { presentMemberActions(item) }
        .onLongPressGesture(minimumDuration: 0.35) { presentMemberActions(item) }
        .opacity(interactive ? 1 : (item.isLocal ? 1 : 0.98))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(item.name)\(item.isLocal ? "，我" : "")\(item.isSpeaking ? "，正在说话" : "")\(item.isMuted ? "，已静音" : "")"
        )
        .accessibilityAddTraits(interactive ? .isButton : [])
    }

    private func startSpeakingPulse() {
        guard !reduceMotion, !speakingPulse else { return }
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
            speakingPulse = true
        }
    }

    /// 拉群详情建头像反查表：identity 为用户 ID 字符串，查不到时退回首字昵称。
    private func loadMemberDirectory() async {
        guard groupId > 0 else { return }
        do {
            let detail = try await APIClient.shared.fetchGroupDetail(groupId: groupId)
            var users: [Int: User] = [:]
            for member in detail.members {
                users[member.user.id] = member.user
            }
            memberUsers = users
            groupOwnerId = detail.group.ownerId
            myRole = (detail.myRole ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        } catch {}
    }

    private func presentMemberActions(_ item: MeetingMemberItem) {
        guard canManageMembers, !item.isLocal, !memberBusy else { return }
        guard let uid = Int(item.identity), uid > 0 else { return }
        OCHaptics.selection()
        actionTarget = item
    }

    private func requestMute(_ target: MeetingMemberItem, muted: Bool) {
        guard let uid = Int(target.identity), uid > 0, !memberBusy else { return }
        memberBusy = true
        actionTarget = nil
        OCHaptics.selection()
        Task { @MainActor in
            do {
                _ = try await APIClient.shared.muteMeetingMember(
                    groupId: groupId,
                    userId: uid,
                    muted: muted
                )
                controller.applyMuteState(identity: target.identity, muted: muted)
                app.showToast(muted ? "已静音\(target.name)" : "已解除\(target.name)的静音")
            } catch {
                app.showErrorToast(error, fallback: "操作失败，请稍后重试")
            }
            memberBusy = false
        }
    }

    private func requestKick(_ target: MeetingMemberItem) {
        guard let uid = Int(target.identity), uid > 0, !memberBusy else { return }
        memberBusy = true
        kickTarget = nil
        OCHaptics.impact(.medium)
        Task { @MainActor in
            do {
                _ = try await APIClient.shared.kickMeetingMember(
                    groupId: groupId,
                    userId: uid
                )
                controller.applyKicked(identity: target.identity)
                app.showToast("已将\(target.name)移出会议")
            } catch {
                app.showErrorToast(error, fallback: "操作失败，请稍后重试")
            }
            memberBusy = false
        }
    }

    private var participantStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let local = controller.localVideoTrack {
                    tileView(
                        track: local,
                        name: "我",
                        highlighted: false
                    )
                }
                ForEach(controller.remoteVideos) { video in
                    tileView(
                        track: video.track,
                        name: video.name,
                        highlighted: controller.speakingIds.contains(video.identity)
                    )
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func tileView(track: VideoTrack, name: String, highlighted: Bool) -> some View {
        ZStack {
            LiveKitVideoTile(track: track)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack {
                Spacer(minLength: 0)
                Text(name)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(.white.opacity(0.9))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.45))
            }
        }
        .frame(width: 76, height: 100)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    highlighted ? OCTheme.primary : Color.white.opacity(0.08),
                    lineWidth: highlighted ? 1.5 : 0.7
                )
        )
    }

    private var commentsPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(isCall ? "通话评论" : "会议评论")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.65))
                if !controller.comments.isEmpty {
                    Text("\(controller.comments.count)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.45))
                        .padding(.horizontal, 6)
                        .frame(height: 16)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                }
                Spacer(minLength: 0)
            }

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 10) {
                        if controller.comments.isEmpty {
                            Text("还没有评论，来说两句吧")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.32))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                        }
                        ForEach(controller.comments) { comment in
                            commentRow(comment)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("meeting-comment-bottom")
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: 118)
                .onChange(of: controller.comments.last?.id) { _ in
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo("meeting-comment-bottom", anchor: .bottom)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(Color.black.opacity(0.28))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(height: 0.5)
        }
    }

    private func commentRow(_ comment: GroupMeetingComment) -> some View {
        HStack(alignment: .top, spacing: 8) {
            OCAvatar(
                url: comment.avatar,
                size: 26,
                name: comment.displayName
            )
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(comment.displayName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(
                            OCTheme.nicknameColor(
                                vipLevel: comment.vip,
                                pretty: comment.isPretty,
                                fallback: .white.opacity(0.8)
                            )
                        )
                        .lineLimit(1)
                    if comment.vip > 0 {
                        OCVipBadge(level: comment.vip, height: 12, animated: false, shimmer: false)
                    }
                    if comment.isPretty {
                        OCPersonalPrettyBadge(
                            number: comment.prettyNumber,
                            height: 12,
                            animated: false
                        )
                    }
                }
                Text(comment.text)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.88))
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var commentComposer: some View {
        HStack(spacing: 10) {
            TextField("说点什么…", text: $commentText)
                .focused($commentFocused)
                .submitLabel(.send)
                .onSubmit(sendComment)
                .font(.system(size: 14))
                .foregroundColor(.white)
                .tint(OCTheme.primary)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(Color.white.opacity(0.07))
                .clipShape(Capsule())

            Button(action: sendComment) {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 38, height: 38)
                    .background(
                        commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? Color.white.opacity(0.1)
                            : OCTheme.primary
                    )
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var controlsBar: some View {
        HStack(spacing: 22) {
            controlButton(
                icon: controller.microphoneMuted ? "mic.slash.fill" : "mic.fill",
                title: controller.microphoneMuted ? "已静音" : "麦克风",
                active: !controller.microphoneMuted,
                tint: controller.microphoneMuted ? Color(hex: 0xFF5A52) : .white
            ) {
                controller.toggleMicrophone()
            }

            if !isCall {
                controlButton(
                    icon: controller.cameraEnabled ? "video.fill" : "video.slash.fill",
                    title: controller.cameraEnabled ? "摄像头" : "已关闭",
                    active: controller.cameraEnabled,
                    tint: controller.cameraEnabled ? .white : Color(hex: 0xFF5A52)
                ) {
                    controller.toggleCamera()
                }
            }

            if isHost, !isCall {
                controlButton(
                    icon: "rectangle.on.rectangle",
                    title: controller.screenSharing ? "停止共享" : "共享屏幕",
                    active: controller.screenSharing,
                    tint: controller.screenSharing ? OCTheme.primary : .white
                ) {
                    controller.toggleScreenShare()
                }
            }

            Button {
                closeMeeting()
            } label: {
                VStack(spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: 0xFF3B30))
                            .frame(width: 50, height: 50)
                        Image(systemName: isHost ? "stop.fill" : "phone.down.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    Text(isHost ? "结束" : "离开")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.65))
                }
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(
            LinearGradient(
                colors: [Color.black.opacity(0.1), Color.black.opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func controlButton(
        icon: String,
        title: String,
        active: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(active ? Color.white.opacity(0.12) : Color.white.opacity(0.06))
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
    }

    private func sendComment() {
        let text = commentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        commentText = ""
        OCHaptics.selection()
        Task {
            let sent = await controller.sendComment(
                groupId: groupId,
                text: text
            )
            if !sent, commentText.isEmpty {
                await MainActor.run {
                    commentText = text
                }
            }
        }
    }

    private func closeMeeting() {
        if isHost {
            showEndConfirm = true
            return
        }
        commentFocused = false
        Task {
            await session.leave()
        }
    }

    private func endMeeting() {
        commentFocused = false
        Task {
            await session.end()
        }
    }
}
