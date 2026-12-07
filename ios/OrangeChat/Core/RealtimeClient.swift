import Foundation

/// WebSocket 长连接：25 秒心跳，断线指数退避（1s、2s、4s…最长 30s）。
///
/// 生命周期约定：
/// - init 不做任何事，绝不自动建连；
/// - 只有 start(token:) 且 token 非空时才会建立连接；
/// - stop() 幂等，重复调用不会重复回调 onConnection。
final class RealtimeClient {
    static let shared = RealtimeClient()

    private var task: URLSessionWebSocketTask?
    private var session: URLSession?
    private var pingTimer: Timer?
    private var watchdogTimer: Timer?
    private var lastInboundAt = Date()
    private var lastConnectAt = Date()
    private var retryDelay: TimeInterval = 1
    /// 运行状态只在主线程读写：Timer、WS 回调、start/stop 都汇到主队列。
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
        guard !token.isEmpty else {
            // 没有 token 就不建连，避免拿着空 token 反复重连刷服务端。
            stop()
            return
        }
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
        invalidateTimers()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        if wasRunning {
            connected = false
            onConnection?(false)
        }
    }

    private func invalidateTimers() {
        pingTimer?.invalidate()
        pingTimer = nil
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    /// 停机但不发 onConnection 回调：只保证不再自动重连。
    private func halt() {
        stopped = true
        generation += 1
        reconnectScheduled = false
        invalidateTimers()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        connected = false
    }

    private func connect() {
        guard !stopped else { return }
        // token 可能在别处轮换过：每次重连都取最新值，避免一直用旧 token 被 401 拒绝。
        if let latest = SessionStore.shared.token, !latest.isEmpty {
            token = latest
        }
        guard !token.isEmpty, let url = Endpoints.wsURL(token: token) else {
            // 没有可用地址：彻底停机，下次显式 start 才会再试。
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
        // WS 回调可能落到后台队列，统一回主队列后再动状态。
        startPing()
        startWatchdog()
        let socketGeneration = generation
        receiveNext(task: socket, socketGeneration: socketGeneration)
    }

    /// 立即重连（忽略退避）：回前台或探测到网络恢复时主动拉活。
    func ensureConnected() {
        guard !stopped, !connected else { return }
        retryDelay = 1
        reconnectScheduled = false
        connect()
    }

    /// 断线后立即重连并重置退避：多线程探测同时触发时只建一条连接。
    /// 返回 false 表示连接被主动停机（不再自动重试）。
    func kick() -> Bool {
        guard !stopped else { return false }
        retryDelay = 1
        forceReconnect()
        return true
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
        invalidateTimers()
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
        task.send(.string(text)) { [weak self, weak task] error in
            guard error != nil, let task else { return }
            DispatchQueue.main.async {
                guard let self,
                      socketGeneration == self.generation,
                      self.task === task else { return }
                self.handleDrop()
            }
        }
    }

    private func receiveNext(task: URLSessionWebSocketTask, socketGeneration: Int) {
        task.receive { [weak self, weak task] result in
            DispatchQueue.main.async {
                // 切号/重连后旧 socket 的回调必须丢弃，避免旧账号事件污染新会话。
                guard let self,
                      !self.stopped,
                      let task,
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
                    // 递归续接下一帧；socket 被替换后仍会把当前 socket 传下去。
                    self.receiveNext(task: task, socketGeneration: socketGeneration)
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
        invalidateTimers()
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
