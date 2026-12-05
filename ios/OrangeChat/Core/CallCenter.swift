import Foundation
import AVFoundation

// MARK: - 通话模型（与后端 /calls 契约对齐）

/// 通话状态：服务端 status 字符串宽松映射，未知值按振铃处理。
enum CallStatus: String, Codable {
    case ringing
    case active
    case ended
    case rejected
    case missed
    case canceled

    init(server value: String?) {
        switch (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ringing", "calling", "pending", "created", "inviting":
            self = .ringing
        case "accepted", "active", "connected", "ongoing", "in_progress", "answered":
            self = .active
        case "ended", "finished", "hangup", "hung_up", "completed":
            self = .ended
        case "rejected", "declined", "refused":
            self = .rejected
        case "missed", "timeout", "no_answer", "unanswered":
            self = .missed
        case "canceled", "cancelled":
            self = .canceled
        default:
            self = .ringing
        }
    }
}

/// 个人通话对象：{id,conversationId,callerId,calleeId,kind,status,createdAt,answeredAt,endedAt}
struct Call: Codable, Identifiable, Hashable {
    var id: Int
    var conversationId: Int? = nil
    var callerId: Int? = nil
    var calleeId: Int? = nil
    var kind: String = "voice"
    var status: String = CallStatus.ringing.rawValue
    var createdAt: Int64? = nil
    var answeredAt: Int64? = nil
    var endedAt: Int64? = nil

    var callStatus: CallStatus { CallStatus(server: status) }
    var isPending: Bool { callStatus == .ringing }
    var isVideo: Bool { kind.lowercased() == "video" }

    private enum CodingKeys: String, CodingKey {
        case id
        case conversationId
        case callerId
        case calleeId
        case kind
        case status
        case createdAt
        case answeredAt
        case endedAt
    }

    init(
        id: Int,
        conversationId: Int? = nil,
        callerId: Int? = nil,
        calleeId: Int? = nil,
        kind: String = "voice",
        status: String = CallStatus.ringing.rawValue,
        createdAt: Int64? = nil,
        answeredAt: Int64? = nil,
        endedAt: Int64? = nil
    ) {
        self.id = id
        self.conversationId = conversationId
        self.callerId = callerId
        self.calleeId = calleeId
        self.kind = kind
        self.status = status
        self.createdAt = createdAt
        self.answeredAt = answeredAt
        self.endedAt = endedAt
    }

    /// 字段缺失/数字以字符串下发时保持可用，避免整条事件被丢弃。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = Self.decodeInt(container, .id) ?? 0
        conversationId = Self.decodeInt(container, .conversationId)
        callerId = Self.decodeInt(container, .callerId)
        calleeId = Self.decodeInt(container, .calleeId)
        kind = (try? container.decodeIfPresent(String.self, forKey: .kind)) ?? "voice"
        status = (try? container.decodeIfPresent(String.self, forKey: .status))
            ?? CallStatus.ringing.rawValue
        createdAt = Self.decodeInt64(container, .createdAt)
        answeredAt = Self.decodeInt64(container, .answeredAt)
        endedAt = Self.decodeInt64(container, .endedAt)
    }

    private static func decodeInt(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value = try? container.decodeIfPresent(Int.self, forKey: key) { return value }
        if let text = try? container.decodeIfPresent(String.self, forKey: key) { return Int(text) }
        return nil
    }

    private static func decodeInt64(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int64? {
        if let value = try? container.decodeIfPresent(Int64.self, forKey: key) { return value }
        if let value = try? container.decodeIfPresent(Double.self, forKey: key) { return Int64(value) }
        if let text = try? container.decodeIfPresent(String.self, forKey: key) { return Int64(text) }
        return nil
    }
}

enum CallMediaKind: String {
    case voice
    case video

    init(raw: String?) {
        self = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "video" ? .video : .voice
    }

    var title: String { self == .video ? "视频通话" : "语音通话" }
    var icon: String { self == .video ? "video.fill" : "phone.fill" }
}

/// 通话界面阶段：呼出 → 接通 → 结束；来电 → 接通 → 结束。
/// `connecting` 表示信令已接通、正在连 SFU，媒体真正连上后才进入 `connected`。
enum CallPhase: Equatable {
    case outgoing
    case incoming
    case connecting
    case connected
    case ended
}

enum CallOutcome: Equatable {
    case completed
    case canceled
    case declined
    case rejected
    case missed
    case failed

    var title: String {
        switch self {
        case .completed: return "通话结束"
        case .canceled: return "已取消"
        case .declined: return "对方已拒绝"
        case .rejected: return "已拒绝"
        case .missed: return "未接听"
        case .failed: return "呼叫失败"
        }
    }
}

/// 一次通话的本地会话：承载真实信令状态、SFU 凭证与静音/扬声器开关。
struct CallSession: Identifiable {
    let localId: UUID
    var call: Call
    /// 服务端下发的 SFU 凭证；仅信令模式下为 nil 或 enabled=0。
    var sfu: SfuInfo? = nil
    var phase: CallPhase
    var isCaller: Bool
    var peerName: String
    var peerAvatar: String?
    var startedAt: Date
    var connectedAt: Date? = nil
    var endedAt: Date? = nil
    var endText: String? = nil
    var durationSeconds: Int? = nil
    var busy = false
    var muted = false
    var speakerOn = true

    var id: UUID { localId }
    var conversationId: Int? { call.conversationId }
    var media: CallMediaKind { CallMediaKind(raw: call.kind) }
    var isRinging: Bool { phase == .outgoing || phase == .incoming }

    var elapsedSeconds: Int {
        if let durationSeconds { return max(0, durationSeconds) }
        guard let connectedAt else { return 0 }
        return max(0, Int(Date().timeIntervalSince(connectedAt)))
    }

    var statusLine: String {
        switch phase {
        case .outgoing:
            return "\(media.title) · 正在呼叫…"
        case .incoming:
            return "邀请你\(media.title)"
        case .connecting:
            return "\(media.title) · 正在接通…"
        case .connected:
            return "\(media.title) · 通话中"
        case .ended:
            return endText ?? "通话结束"
        }
    }
}

// MARK: - WebSocket 事件结构

struct CallIncomingPayload: Decodable {
    var call: Call
    var fromUser: User?
    var conversationId: Int?
    var sfu: SfuInfo?

    private enum Keys: String, CodingKey {
        case call
        case fromUser
        case conversationId
        case sfu
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        call = try container.decode(Call.self, forKey: .call)
        conversationId = try? container.decodeIfPresent(Int.self, forKey: .conversationId)
        // 用户结构不兼容时仅丢失昵称/头像，不影响来电事件本身。
        fromUser = (try? container.decodeIfPresent(User.self, forKey: .fromUser)) ?? nil
        sfu = (try? container.decodeIfPresent(SfuInfo.self, forKey: .sfu)) ?? nil
    }
}

struct CallUpdatePayload: Decodable {
    var call: Call
    var durationSeconds: Int?
    /// call.accepted 可能带 sfu；没有时沿用建单时的凭证。
    var sfu: SfuInfo?

    private enum Keys: String, CodingKey {
        case call
        case durationSeconds
        case sfu
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        call = try container.decode(Call.self, forKey: .call)
        sfu = (try? container.decodeIfPresent(SfuInfo.self, forKey: .sfu)) ?? nil
        if let seconds = try? container.decodeIfPresent(Int.self, forKey: .durationSeconds) {
            durationSeconds = seconds
        } else if let seconds = try? container.decodeIfPresent(Double.self, forKey: .durationSeconds) {
            durationSeconds = Int(seconds)
        } else {
            durationSeconds = nil
        }
    }
}

struct GroupCallStartedPayload: Decodable {
    var groupId: Int
    var message: Message?
    var kind: String?
    var starter: User?
}

/// group.call.ended / group.meeting.ended：仅需会话标识与类型，用于收起本地会议页与悬浮窗。
struct GroupSessionEndedPayload: Decodable {
    var groupId: Int?
    var meetingId: Int?
    var durationSeconds: Int?
    var meeting: ActiveMeeting?
}

struct CallResponse: Decodable {
    var call: Call
    var sfu: SfuInfo?
}

/// GET /calls/pending 兼容 {calls:[…]} / {pending:[…]} / 直接数组。
struct PendingCallsResponse: Decodable {
    var calls: [Call]

    private enum Keys: String, CodingKey {
        case calls
        case pending
        case items
    }

    init(calls: [Call]) {
        self.calls = calls
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let array = try? single.decode([Call].self) {
            calls = array
            return
        }
        let container = try decoder.container(keyedBy: Keys.self)
        calls = (try? container.decode([Call].self, forKey: .calls))
            ?? (try? container.decode([Call].self, forKey: .pending))
            ?? (try? container.decode([Call].self, forKey: .items))
            ?? []
    }
}

// MARK: - 提示音

/// 振铃/回铃音：运行时合成 PCM 波形，避免依赖音频资源文件。
/// 使用 .ambient 分类，遵守静音键且不打断其他音频。
/// 仅在主线程（AppState）调用。
final class CallTonePlayer {
    static let shared = CallTonePlayer()

    enum Tone: Equatable {
        case ringback
        case ringtone
    }

    private var player: AVAudioPlayer?
    private(set) var tone: Tone?

    private init() {}

    func play(_ tone: Tone) {
        if self.tone == tone, player?.isPlaying == true { return }
        stop()
        guard let data = Self.wavData(for: tone) else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let audio = try AVAudioPlayer(data: data)
            audio.numberOfLoops = -1
            audio.volume = 0.35
            audio.prepareToPlay()
            guard audio.play() else {
                self.tone = nil
                return
            }
            player = audio
            self.tone = tone
        } catch {
            self.tone = nil
            player = nil
        }
    }

    func stop() {
        let wasPlaying = player != nil
        player?.stop()
        player = nil
        tone = nil
        if wasPlaying {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private static func wavData(for tone: Tone) -> Data? {
        let sampleRate = 8000
        let totalSeconds: Double = tone == .ringback ? 4.0 : 2.0
        // (起始秒, 时长秒, 频率)
        let segments: [(start: Double, duration: Double, frequency: Double)] = tone == .ringback
            ? [(0.0, 0.8, 440.0), (1.4, 0.8, 440.0)]
            : [(0.0, 0.4, 660.0), (0.5, 0.4, 660.0), (1.2, 0.4, 660.0)]
        let frameCount = Int(Double(sampleRate) * totalSeconds)
        var samples = [Int16](repeating: 0, count: frameCount)
        let amplitude = 0.34
        let fade = 0.02
        for segment in segments {
            let startFrame = Int(segment.start * Double(sampleRate))
            let frames = Int(segment.duration * Double(sampleRate))
            for offset in 0..<frames {
                let index = startFrame + offset
                guard index < frameCount else { break }
                let time = Double(offset) / Double(sampleRate)
                var envelope = 1.0
                if time < fade { envelope = time / fade }
                if segment.duration - time < fade {
                    envelope = max(0, (segment.duration - time) / fade)
                }
                let value = sin(2 * Double.pi * segment.frequency * time) * amplitude * envelope
                samples[index] = Int16(max(-1, min(1, value)) * Double(Int16.max))
            }
        }

        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            _ = withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        func appendText(_ text: String) {
            data.append(contentsOf: Array(text.utf8))
        }
        let byteCount = samples.count * 2
        appendText("RIFF")
        append(UInt32(36 + byteCount))
        appendText("WAVE")
        appendText("fmt ")
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2))
        append(UInt16(2))
        append(UInt16(16))
        appendText("data")
        append(UInt32(byteCount))
        for sample in samples {
            append(sample)
        }
        return data
    }
}
