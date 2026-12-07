import Foundation
import AVFoundation
import AudioToolbox
import Combine

/// 系统 AVAudioRecorder 录音（m4a），最长 60 秒。
/// 不依赖任何第三方 framework；权限失败时返回 false，由页面提示用户。
@MainActor
final class ChatVoiceRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var elapsed = 0
    @Published private(set) var reachedLimit = false

    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private var ticker: Task<Void, Never>?
    private var starting = false

    static let maxDuration = 60

    private enum RecorderError: Error {
        case cannotStart
    }

    func start() async -> Bool {
        guard !isRecording, !starting else { return true }
        starting = true
        defer { starting = false }
        let granted = await Self.requestPermission()
        guard granted else { return false }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetooth]
            )
            try session.setActive(true)

            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("oc-voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            let audioRecorder = try AVAudioRecorder(url: url, settings: settings)
            guard audioRecorder.record() else { throw RecorderError.cannotStart }

            recorder = audioRecorder
            fileURL = url
            elapsed = 0
            reachedLimit = false
            isRecording = true
            startTicker()
            return true
        } catch {
            cleanup()
            return false
        }
    }

    /// 返回录音文件与秒数；录音过短或文件缺失时为 nil。
    func stop() -> (url: URL, duration: Int)? {
        guard isRecording, let recorder, let fileURL else { return nil }
        let duration = min(Self.maxDuration, max(0, Int(recorder.currentTime.rounded())))
        recorder.stop()
        ticker?.cancel()
        ticker = nil
        isRecording = false
        self.recorder = nil
        self.fileURL = nil
        elapsed = 0
        deactivateSession()

        guard duration >= 1, FileManager.default.fileExists(atPath: fileURL.path) else {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
        return (fileURL, duration)
    }

    func cancel() {
        if let recorder {
            recorder.stop()
        }
        ticker?.cancel()
        ticker = nil
        isRecording = false
        recorder = nil
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
        fileURL = nil
        elapsed = 0
        reachedLimit = false
        deactivateSession()
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, self.isRecording else { return }
                let seconds = min(Self.maxDuration, max(0, Int(self.recorder?.currentTime ?? 0)))
                if seconds != self.elapsed {
                    self.elapsed = seconds
                }
                if seconds >= Self.maxDuration {
                    self.reachedLimit = true
                    return
                }
            }
        }
    }

    private func cleanup() {
        ticker?.cancel()
        ticker = nil
        recorder = nil
        if let fileURL {
            try? FileManager.default.removeItem(at: fileURL)
        }
        fileURL = nil
        isRecording = false
        elapsed = 0
        deactivateSession()
    }

    private func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}

/// 语音播放：先用 URLSession 下载音频数据，再交给 AVAudioPlayer。
/// 同一时刻只保留一个播放器，播放结束由轻量轮询清理状态。
@MainActor
final class ChatAudioPlayer: ObservableObject {
    @Published private(set) var playingId: Int?

    private var player: AVAudioPlayer?
    private var watcher: Task<Void, Never>?

    private enum PlaybackError: Error {
        case cannotStart
    }

    func play(id: Int, data: Data) throws {
        stop()
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        try session.setActive(true)

        let audioPlayer = try AVAudioPlayer(data: data)
        audioPlayer.prepareToPlay()
        guard audioPlayer.play() else { throw PlaybackError.cannotStart }
        player = audioPlayer
        playingId = id
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard let self else { return }
                if self.player?.isPlaying != true {
                    self.finish()
                    return
                }
            }
        }
    }

    func stop() {
        watcher?.cancel()
        watcher = nil
        player?.stop()
        player = nil
        playingId = nil
    }

    private func finish() {
        player = nil
        playingId = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
