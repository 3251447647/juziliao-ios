import Foundation

/// WebSocket 长连接：25 秒心跳，断线指数退避（1s、2s、4s…最长 30s）。
///
/// 生命周期约定：
/// - init 不做任何事，绝不自动建连；
/// - 只有 `start(token:)` 且 token 非空时才会建立连接；
/// - token 为空或 WS 地址非法时直接停机，不进入重连循环；
/// - `stop()` 幂等，重复调用不会重复回调 onConnection。
///
/// 所有状态只在 main actor 上读写：Timer、WS 回调、start/stop 都汇到主线程。
@MainActor
final class RealtimeClient {
    static let shared = RealtimeClient()

    var onEvent: (@MainActor (WSEvent) -> Void)?
    var onConnection: (@MainActor (Bool) -> Void)?
    /// 每次进入退避重连时回调等待秒数（UI 可据此显示「连接中」）。
    var onRetryScheduled: (@MainActor (TimeInterval) -> Void)?

    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var pingTimer: Timer?
    private var watchdogTimer: Timer?
    private var lastInboundAt = Date()
    private var lastConnectAt = Date()
    private var retryDelay: TimeInterval = 1
    /// 用户意图：是否已显式 stop（决定要不要自动重连）。
    private var stoppedFlag = true
    private var generation = 0
    private var token = ""
    private(set) var isConnected = false
    private var reconnectScheduled = false
#if DEBUG
    /// DEBUG 下支持切换调试地址：`RealtimeClient.shared.overrideURL = URL(...)`。
    var overrideURL: URL?
#endif

    private init() {}

    /// 与 `shared` 完全独立的一实例，供独立会话使用；同样不会在 init 建连。
    static func make() -> RealtimeClient { RealtimeClient() }

    func start(token: String) {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            // 没有 token 就不建连，避免拿空 token 反复重连刷服务端。
            stop()
            return
        }
        if !stoppedFlag && self.token == value && task != nil {
            return
        }
        stop()
        self.token = value
        stoppedFlag = false
        generation += 1
        retryDelay = 1
        reconnectScheduled = false
        connect()
    }

    func stop() {
        let wasRunning = !stoppedFlag
        let wasConnected = isConnected
        stoppedFlag = true
        generation += 1
        reconnectScheduled = false
        invalidateTimers()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        isConnected = false
        if wasRunning && wasConnected {
            onConnection?(false)
        }
    }

    /// 回前台 / 网络恢复时主动拉活：重置退避并立即重连。
    func reconnectNow() {
        guard !stoppedFlag else { return }
        retryDelay = 1
        reconnectScheduled = false
        forceReconnect()
    }

    /// 仅在未建立连接时发起（回前台常用）。
    func ensureConnected() {
        guard !stoppedFlag, task == nil else { return }
        retryDelay = 1
        reconnectScheduled = false
        connect()
    }

    // MARK: - 连接

    private var socketURL: URL? {
#if DEBUG
        if let overrideURL { return overrideURL }
#endif
        return Endpoints.wsURL(token: token)
    }

    private func connect() {
        guard !stoppedFlag else { return }
        // token 可能已经在别处轮换：每次重连都取最新值。
        if let latest = SessionStore.shared.token, !latest.isEmpty {
            token = latest
        }
        guard let url = socketURL else {
            // 没有可用地址：彻底停机，等下次显式 start。
            halt()
            return
        }
        lastConnectAt = Date()
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.waitsForConnectivity = false
        let newSession = URLSession(configuration: configuration)
        session = newSession
        let socket = newSession.webSocketTask(with: url)
        task = socket
        socket.resume()
        startPing()
        startWatchdog()
        let socketGeneration = generation
        receiveNext(task: socket, socketGeneration: socketGeneration)
    }

    /// 停机但不发 onConnection 回调：只保证不再自动重连。
    private func halt() {
        stoppedFlag = true
        generation += 1
        reconnectScheduled = false
        invalidateTimers()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        isConnected = false
    }

    private func forceReconnect() {
        guard !stoppedFlag else { return }
        isConnected = false
        retryDelay = 1
        reconnectScheduled = false
        generation += 1
        invalidateTimers()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        connect()
    }

    private func receiveNext(task socket: URLSessionWebSocketTask, socketGeneration: Int) {
        socket.receive { [weak self, weak socket] result in
            Task { @MainActor [weak self] in
                guard let self, let socket else { return }
                guard !self.stoppedFlag,
                      socketGeneration == self.generation,
                      self.task === socket else { return }
                switch result {
                case .success(let message):
                    self.markConnected()
                    self.retryDelay = 1
                    switch message {
                    case .string(let text):
                        self.handle(text: text)
                    case .data(let data):
                        if let text = String(data: data, encoding: .utf8) {
                            self.handle(text: text)
                        }
                    @unknown default:
                        break
                    }
                    // 递归续接下一帧；socket 被替换后仍会把当前 socket 传下去。
                    self.receiveNext(task: socket, socketGeneration: socketGeneration)
                case .failure:
                    self.handleDrop()
                }
            }
        }
    }

    private func handle(text: String) {
        lastInboundAt = Date()
        guard let data = text.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["type"] as? String else {
            return
        }
        if type == "ping" {
            sendObject(["type": "pong"])
            return
        }
        if type == "pong" || type == "ready" {
            markConnected()
            return
        }
        let payload = (object["data"] as? [String: Any]) ?? [:]
        onEvent?(WSEvent(type: type, data: payload))
    }

    private func markConnected() {
        lastInboundAt = Date()
        guard !isConnected else { return }
        isConnected = true
        onConnection?(true)
    }

    private func handleDrop() {
        guard !stoppedFlag else { return }
        isConnected = false
        onConnection?(false)
        invalidateTimers()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        guard !stoppedFlag, !reconnectScheduled else { return }
        reconnectScheduled = true
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 30)
        onRetryScheduled?(delay)
        let currentGeneration = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !self.stoppedFlag, currentGeneration == self.generation else { return }
            self.reconnectScheduled = false
            self.connect()
        }
    }

    // MARK: - 心跳与看门狗

    private func invalidateTimers() {
        pingTimer?.invalidate()
        pingTimer = nil
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    /// 25 秒心跳：服务端按 ping 回复 pong，同时刷新 lastInboundAt。
    private func startPing() {
        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sendObject(["type": "ping"])
            }
        }
    }

    /// 半开连接既不回调失败也不关闭：靠看门狗兜底。
    private func startWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.stoppedFlag else { return }
                let now = Date()
                if !self.isConnected {
                    if now.timeIntervalSince(self.lastConnectAt) > 20 {
                        self.handleDrop()
                    }
                } else if now.timeIntervalSince(self.lastInboundAt) > 75 {
                    self.handleDrop()
                }
            }
        }
    }

    private func sendObject(_ object: [String: Any]) {
        guard let task,
              JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        let socketGeneration = generation
        task.send(.string(text)) { [weak self, weak task] error in
            guard error != nil, let task else { return }
            Task { @MainActor [weak self] in
                guard let self,
                      socketGeneration == self.generation,
                      self.task === task else { return }
                self.handleDrop()
            }
        }
    }

    /// 手动发送帧；未连接时静默丢弃。
    func send(_ object: [String: Any]) {
        guard !stoppedFlag else { return }
        sendObject(object)
    }
}
