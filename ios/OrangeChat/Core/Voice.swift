import Foundation
import AVFoundation
import Combine

@MainActor
final class VoiceRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: Int = 0
    @Published private(set) var permissionDenied = false

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var currentURL: URL?
    private var permissionState: Bool?

    func preparePermission(force: Bool = false) async {
        if permissionState != nil, !force { return }
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            permissionState = true
            permissionDenied = false
        case .denied:
            permissionState = false
            permissionDenied = true
        case .undetermined:
            let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                session.requestRecordPermission { allowed in
                    continuation.resume(returning: allowed)
                }
            }
            permissionState = granted
            permissionDenied = !granted
        @unknown default:
            permissionState = false
            permissionDenied = true
        }
    }

    @discardableResult
    func start() -> Bool {
        guard permissionState == true, !isRecording else { return false }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            let audioRecorder = try AVAudioRecorder(url: url, settings: settings)
            audioRecorder.prepareToRecord()
            guard audioRecorder.record(forDuration: 60) else {
                try? session.setActive(false, options: .notifyOthersOnDeactivation)
                return false
            }
            recorder = audioRecorder
            currentURL = url
            isRecording = true
            elapsed = 0
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                guard let self, let recorder = self.recorder else { return }
                let value = min(60, Int(recorder.currentTime.rounded(.down)))
                if value != self.elapsed {
                    self.elapsed = value
                }
            }
            return true
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            return false
        }
    }

    /// 返回录音文件与时长（秒）。不足 1 秒返回 nil。
    func stop() -> (URL, Int)? {
        timer?.invalidate()
        timer = nil
        guard let recorder, let url = currentURL else {
            reset()
            return nil
        }
        let duration = min(60, max(0, Int(recorder.currentTime.rounded())))
        recorder.stop()
        self.recorder = nil
        currentURL = nil
        isRecording = false
        elapsed = duration
        deactivateSession()
        if duration < 1 {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return (url, max(1, duration))
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        if let recorder {
            recorder.stop()
        }
        recorder = nil
        if let currentURL {
            try? FileManager.default.removeItem(at: currentURL)
        }
        currentURL = nil
        isRecording = false
        elapsed = 0
        deactivateSession()
    }

    private func reset() {
        isRecording = false
        elapsed = 0
        deactivateSession()
    }

    private func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

final class VoicePlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = VoicePlayer()

    @Published private(set) var playingKey: String?

    private var player: AVAudioPlayer?
    private var loadTask: Task<Void, Never>?

    func toggle(key: String, url: URL?) {
        if playingKey == key {
            stop()
            return
        }
        stop()
        guard let url else { return }
        playingKey = key
        if url.isFileURL {
            if let data = try? Data(contentsOf: url) {
                startPlayback(data: data, key: key)
            } else {
                playingKey = nil
            }
            return
        }
        loadTask = Task { [weak self] in
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                try Task.checkCancellation()
                await MainActor.run {
                    guard let self, self.playingKey == key else { return }
                    self.startPlayback(data: data, key: key)
                }
            } catch {
                await MainActor.run {
                    guard let self, self.playingKey == key else { return }
                    self.playingKey = nil
                }
            }
        }
    }

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        player?.stop()
        player = nil
        if playingKey != nil {
            playingKey = nil
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startPlayback(data: Data, key: String) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            let audioPlayer = try AVAudioPlayer(data: data)
            audioPlayer.delegate = self
            audioPlayer.prepareToPlay()
            guard audioPlayer.play() else {
                playingKey = nil
                return
            }
            player = audioPlayer
            playingKey = key
        } catch {
            playingKey = nil
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            self.player = nil
            self.playingKey = nil
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        DispatchQueue.main.async {
            self.player = nil
            self.playingKey = nil
        }
    }
}
