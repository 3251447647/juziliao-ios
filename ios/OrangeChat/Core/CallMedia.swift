import Foundation
import AVFoundation
import SwiftUI
import UIKit
import LiveKit

// MARK: - SFU 凭证（/calls、/calls/:id/accept、call.incoming 的 sfu 字段）

struct SfuInfo: Decodable, Equatable {
    var enabled: Int?
    var url: String?
    var token: String?
    var room: String?

    private enum CodingKeys: String, CodingKey {
        case enabled
        case url
        case token
        case room
    }

    init(enabled: Int? = nil, url: String? = nil, token: String? = nil, room: String? = nil) {
        self.enabled = enabled
        self.url = url
        self.token = token
        self.room = room
    }

    /// 服务端历史数据里 enabled 可能是 1/true/"1"。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? container.decodeIfPresent(Int.self, forKey: .enabled) {
            enabled = value
        } else if let value = try? container.decodeIfPresent(Bool.self, forKey: .enabled) {
            enabled = value ? 1 : 0
        } else if let value = try? container.decodeIfPresent(String.self, forKey: .enabled) {
            enabled = Int(value) ?? (value == "true" ? 1 : 0)
        } else {
            enabled = nil
        }
        url = try? container.decodeIfPresent(String.self, forKey: .url)
        token = try? container.decodeIfPresent(String.self, forKey: .token)
        room = try? container.decodeIfPresent(String.self, forKey: .room)
    }

    var isEnabled: Bool { (enabled ?? 0) == 1 }

    var connectURL: String? {
        let value = (url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    var connectToken: String? {
        let value = (token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

// MARK: - LiveKit 视频渲染

/// 简化版 LiveKit 视频轨渲染：远端全屏画面与本地小窗共用。
struct LiveKitVideoTile: UIViewRepresentable {
    let track: VideoTrack

    func makeUIView(context: Context) -> LiveKit.VideoView {
        let view = LiveKit.VideoView()
        view.track = track
        return view
    }

    func updateUIView(_ uiView: LiveKit.VideoView, context: Context) {
        if uiView.track !== track {
            uiView.track = track
        }
    }

    static func dismantleUIView(_ uiView: LiveKit.VideoView, coordinator: Void) {
        uiView.track = nil
    }
}

// MARK: - 个人通话媒体控制

/// 一对一通话的 LiveKit 媒体层：连接 SFU、发布麦克风/摄像头、订阅远端音视频。
/// 只负责媒体，信令状态仍由 AppState 的 CallSession 驱动。
final class CallMediaController: NSObject, ObservableObject {
    enum MediaState: Equatable {
        case idle
        case connecting
        case connected
        case failed(String)
    }

    @Published private(set) var state: MediaState = .idle
    @Published private(set) var localVideoTrack: VideoTrack?
    @Published private(set) var remoteVideoTrack: VideoTrack?
    @Published private(set) var remoteAudioAvailable = false
    @Published private(set) var cameraEnabled = false
    @Published private(set) var microphoneMuted = false
    @Published private(set) var lastError: String?

    private(set) var room: Room?
    /// 已接通后连接意外断开：由 AppState 结束通话并写记录。回调在主线程。
    var onConnectionLost: ((String) -> Void)?

    var isConnected: Bool {
        if case .connected = state { return true }
        return false
    }

    // MARK: 连接

    /// 返回 false 时由调用方结束通话；lastError 内含可展示文案。
    func connect(sfu: SfuInfo, kind: CallMediaKind, speakerOn: Bool) async -> Bool {
        guard sfu.isEnabled, let url = sfu.connectURL, let token = sfu.connectToken else {
            fail("媒体服务未配置")
            return false
        }

        await disconnect()

        let micAllowed = await requestMicrophone()
        guard micAllowed else {
            fail("缺少麦克风权限，无法通话")
            return false
        }
        if kind == .video {
            let cameraAllowed = await requestCamera()
            guard cameraAllowed else {
                fail("缺少相机权限，无法通话")
                return false
            }
        }

        onMain {
            self.lastError = nil
            self.state = .connecting
        }
        configureAudioSession(speakerOn: speakerOn)

        let newRoom = Room()
        room = newRoom
        newRoom.add(delegate: self)

        do {
            try await newRoom.connect(url: url, token: token)
            configureAudioSession(speakerOn: speakerOn)

            try? await newRoom.localParticipant.setMicrophone(enabled: true)
            onMain { self.microphoneMuted = false }

            if kind == .video {
                do {
                    try await newRoom.localParticipant.setCamera(enabled: true)
                    onMain { self.cameraEnabled = true }
                } catch {
                    // 相机开启失败不阻断通话，由界面展示本地视频缺失。
                }
                var published: VideoTrack?
                for _ in 0..<6 {
                    published = refreshLocalVideo()
                    if published != nil { break }
                    try? await Task.sleep(nanoseconds: 120_000_000)
                }
                if published != nil {
                    onMain { self.cameraEnabled = true }
                }
            }

            refreshRemoteTracks(from: newRoom)
            onMain { self.state = .connected }
            return true
        } catch {
            await disconnect()
            fail("通话连接失败")
            return false
        }
    }

    func disconnect() async {
        let current = room
        room = nil
        current?.remove(delegate: self)
        await current?.disconnect()
        onMain {
            self.state = .idle
            self.localVideoTrack = nil
            self.remoteVideoTrack = nil
            self.remoteAudioAvailable = false
            self.cameraEnabled = false
            self.microphoneMuted = false
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: 通话控制

    func setMicrophone(enabled: Bool) {
        guard let room else {
            onMain { self.microphoneMuted = !enabled }
            return
        }
        Task { [weak self] in
            try? await room.localParticipant.setMicrophone(enabled: enabled)
            guard let self else { return }
            self.onMain { self.microphoneMuted = !enabled }
        }
    }

    func setSpeaker(on: Bool) {
        configureAudioSession(speakerOn: on)
        let session = AVAudioSession.sharedInstance()
        try? session.overrideOutputAudioPort(on ? .speaker : .none)
        try? session.setActive(true)
    }

    func switchCamera() {
        guard let room else { return }
        for publication in room.localParticipant.videoTracks where publication.source == .camera {
            guard let track = publication.track as? LocalVideoTrack,
                  let capturer = track.capturer as? CameraCapturer else { continue }
            Task { _ = try? await capturer.switchCameraPosition() }
            return
        }
    }

    // MARK: 权限与音频会话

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

    /// 语音/视频通话统一走 voiceChat，默认外放，允许蓝牙。
    private func configureAudioSession(speakerOn: Bool) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: [.defaultToSpeaker, .allowBluetooth]
        )
        try? session.overrideOutputAudioPort(speakerOn ? .speaker : .none)
        try? session.setActive(true)
    }

    // MARK: 轨道刷新

    @discardableResult
    private func refreshLocalVideo() -> VideoTrack? {
        var track: VideoTrack?
        if let room {
            for publication in room.localParticipant.videoTracks where publication.source == .camera {
                if let candidate = publication.track as? VideoTrack {
                    track = candidate
                    break
                }
            }
        }
        onMain { self.localVideoTrack = track }
        return track
    }

    private func refreshRemoteTracks(from source: Room) {
        guard let current = room, current === source else { return }
        var video: VideoTrack?
        var audioAvailable = false
        for participant in source.remoteParticipants.values {
            let cameraPublications = participant.videoTracks.filter { $0.source == .camera }
            let publication = cameraPublications.first(where: { !$0.isMuted })
                ?? cameraPublications.first
            if video == nil, let candidate = publication?.track as? VideoTrack {
                video = candidate
            }
            if participant.audioTracks.contains(where: { $0.track != nil && !$0.isMuted }) {
                audioAvailable = true
            }
        }
        onMain {
            if self.remoteVideoTrack !== video {
                self.remoteVideoTrack = video
            }
            self.remoteAudioAvailable = audioAvailable
        }
    }

    // MARK: 工具

    private func fail(_ message: String) {
        onMain {
            self.lastError = message
            self.state = .failed(message)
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

// MARK: - RoomDelegate

extension CallMediaController: RoomDelegate {
    func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) {
        refreshRemoteTracks(from: room)
    }

    func room(_ room: Room, participant: RemoteParticipant, didUnsubscribeTrack publication: RemoteTrackPublication) {
        refreshRemoteTracks(from: room)
    }

    func room(_ room: Room, participantDidConnect participant: RemoteParticipant) {
        refreshRemoteTracks(from: room)
    }

    func room(_ room: Room, participantDidDisconnect participant: RemoteParticipant) {
        refreshRemoteTracks(from: room)
    }

    func room(_ room: Room, participant: Participant, didUpdateState state: ParticipantState) {
        refreshRemoteTracks(from: room)
    }

    func room(_ room: Room, didUpdateSpeakingParticipants participants: [Participant]) {
        refreshRemoteTracks(from: room)
    }

    func room(
        _ room: Room,
        didUpdateConnectionState connectionState: ConnectionState,
        from oldConnectionState: ConnectionState
    ) {
        guard connectionState == .disconnected, self.room === room else { return }
        let wasConnected = isConnected
        onMain {
            if wasConnected {
                self.lastError = "通话已断开"
                self.state = .failed("通话已断开")
                self.onConnectionLost?("通话已断开")
            }
            self.localVideoTrack = nil
            self.remoteVideoTrack = nil
            self.remoteAudioAvailable = false
            self.cameraEnabled = false
        }
    }
}
