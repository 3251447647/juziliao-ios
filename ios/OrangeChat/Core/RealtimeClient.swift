import Foundation

/// WebSocket 长连接：25 秒心跳，断线指数退避（1s、2s、4s…最长 30s）。
final class RealtimeClient {
    static let shared = RealtimeClient()

    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var pingTimer: Timer?
    private var watchdogTimer: Timer?
    private var lastInboundAt = Date()
    private var lastConnectAt = Date()
    private var retryDelay: TimeInterval = 1
    private var stopped = true
    private var generation = 0
    private var token = ""
    private var connected = false
    private var reconnectScheduled = false

    var onEvent: ((WSEvent) -> Void)?
    var onConnection: ((Bool) -> Void)?

    var isConnected: Bool { connected }

    private init() {}

    func start(token: String) {
        if !stopped && self.token == token && task != nil {
            return
        }
        stop()
        self.token = token
        stopped = false
        generation += 1
        retryDelay = 1
        reconnectScheduled = false
        connect()
    }

    func stop() {
        let wasRunning = !stopped
        stopped = true
        generation += 1
        reconnectScheduled = false
        pingTimer?.invalidate()
        pingTimer = nil
        watchdogTimer?.invalidate()
        watchdogTimer = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        if wasRunning {
            connected = false
            onConnection?(false)
        }
    }

    private func connect() {
        // token 可能在别处轮换过：每次重连都取最新值，避免一直用旧 token 被 401 拒绝。
        if let latest = SessionStore.shared.token, !latest.isEmpty {
            token = latest
        }
        guard !stopped, let url = Endpoints.wsURL(token: token) else { return }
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
        receiveNext(socketGeneration: generation)
    }

    /// 立即重连（忽略退避）：回前台或探测到网络恢复时主动拉活。
    func ensureConnected() {
        guard !stopped, !connected else { return }
        retryDelay = 1
        reconnectScheduled = false
        connect()
    }

    /// 看门狗：URLSessionWebSocketTask 在半开连接下既不回调失败也不关闭，
    /// 只靠 receive 的错误回调会让状态永久停在未连接，界面一直显示断线横幅。
    private func startWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            guard let self, !self.stopped else { return }
            let now = Date()
            if !self.connected {
                if now.timeIntervalSince(self.lastConnectAt) > 20 {
                    self.forceReconnect()
                }
            } else if now.timeIntervalSince(self.lastInboundAt) > 75 {
                self.handleDrop()
            }
        }
    }

    private func forceReconnect() {
        guard !stopped else { return }
        connected = false
        retryDelay = 1
        reconnectScheduled = false
        generation += 1
        pingTimer?.invalidate()
        pingTimer = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        connect()
    }

    private func startPing() {
        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 25, repeats: true) { [weak self] _ in
            self?.sendObject(["type": "ping"])
        }
    }

    private func sendObject(_ object: [String: Any]) {
        guard let task,
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        let socketGeneration = generation
        task.send(.string(text)) { [weak self] error in
            guard error != nil else { return }
            DispatchQueue.main.async {
                guard let self,
                      socketGeneration == self.generation,
                      self.task === task else { return }
                self.handleDrop()
            }
        }
    }

    private func receiveNext(socketGeneration: Int) {
        guard let task else { return }
        task.receive { [weak self] result in
            DispatchQueue.main.async {
                // 切号/重连后旧 socket 的回调必须丢弃，避免旧账号事件污染新会话。
                guard let self,
                      !self.stopped,
                      socketGeneration == self.generation,
                      self.task === task else { return }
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
                    self.receiveNext(socketGeneration: socketGeneration)
                case .failure:
                    self.handleDrop()
                }
            }
        }
    }

    private func handle(text: String) {
        lastInboundAt = Date()
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let object = json as? [String: Any],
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
        let payload = object["data"] as? [String: Any] ?? [:]
        onEvent?(WSEvent(type: type, data: payload))
    }

    private func markConnected() {
        lastInboundAt = Date()
        guard !connected else { return }
        connected = true
        onConnection?(true)
    }

    private func handleDrop() {
        guard !stopped else { return }
        connected = false
        onConnection?(false)
        pingTimer?.invalidate()
        pingTimer = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        guard !stopped, !reconnectScheduled else { return }
        reconnectScheduled = true
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 30)
        let currentGeneration = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.stopped, currentGeneration == self.generation else { return }
            self.reconnectScheduled = false
            self.connect()
        }
    }
}
