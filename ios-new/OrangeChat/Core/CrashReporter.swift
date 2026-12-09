import Foundation
import UIKit

/// 崩溃与静默卡死上报：后端 `POST /client-crash` 落盘为 client-crash.jsonl。
///
/// 为什么需要它：iOS 端「点进会话后卡死被系统强杀」在后台日志里只能看到
/// ABNORMAL_EXIT，没有堆栈；模块会同时记录面包屑与主线程卡死现场，
/// 便于定位是哪一屏把主队列堵住了。
///
/// 约定：
/// - 所有写入都在后台队列，绝不阻塞启动与 UI；
/// - 上报失败不影响任何业务，最多留待下次启动重试；
/// - 不采集消息内容等用户数据。
enum CrashReporter {
    private static let signalFile = "crash-signal.json"
    private static let runFile = "run.marker.json"
    private static let breadcrumbFile = "last-breadcrumb.txt"
    private static let queue = DispatchQueue(label: "cn.juziliao.chat.crash", qos: .utility)
    private static let maxStack = 12000
    private static let maxBreadcrumbs = 12

    private static var breadcrumbs: [String] = []
    private static var lastUploadAt: TimeInterval = 0
    private static var lastHangAt: TimeInterval = 0
    private static var watchdog: DispatchSourceTimer?

    // MARK: - 安装

    static func install() {
        NSSetUncaughtExceptionHandler { exception in
            CrashReporter.record(
                signal: "EXCEPTION",
                message: "\(exception.name.rawValue): \(exception.reason ?? "")",
                stack: exception.callStackSymbols.joined(separator: "\n")
            )
        }
        // `signal()` 只接受 C 函数指针（不能捕获上下文），因此用顶层函数。
        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP] {
            signal(sig, ocSignalHandler)
        }
        // 不能在这里写本轮运行标记：否则 reportPendingIfNeeded() 会把本轮标记
        // 当成「上次异常结束」，每次冷启动都误报一次。标记由 reportPending 写入。
        startHangWatchdog()
    }

    /// 记录一条操作面包屑（如 tapConversation id=47）。
    static func mark(_ text: String) {
        queue.async {
            breadcrumbs.append(text)
            if breadcrumbs.count > maxBreadcrumbs {
                breadcrumbs.removeFirst(breadcrumbs.count - maxBreadcrumbs)
            }
            try? joined().write(to: breadcrumbURL(), atomically: true, encoding: .utf8)
        }
    }

    /// 正常退到后台时调用：清除运行标记，避免把系统正常回收误判为卡死。
    static func markBackgroundSafely() {
        try? FileManager.default.removeItem(at: runURL())
    }

    // MARK: - 卡死看门狗

    private static func startHangWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: .seconds(3))
        timer.setEventHandler {
            let semaphore = DispatchSemaphore(value: 0)
            DispatchQueue.main.async { semaphore.signal() }
            // 主队列 4 秒都没能执行这一句，说明 UI 线程被堵住。
            if semaphore.wait(timeout: .now() + 4) == .timedOut {
                let now = Date().timeIntervalSince1970
                guard now - lastHangAt > 20 else { return }
                lastHangAt = now
                record(
                    signal: "HANG",
                    message: "主线程连续 4 秒无响应（看门狗线程栈，非主线程栈）",
                    stack: Thread.callStackSymbols.joined(separator: "\n"),
                    uploadImmediately: true
                )
            }
        }
        timer.resume()
        watchdog = timer
    }

    // MARK: - 上报

    /// 启动时调用：有遗留崩溃或是上次被强杀，就补报一次。
    static func reportPendingIfNeeded() {
        queue.async {
            if let data = try? Data(contentsOf: signalURL()) {
                upload(data)
                try? FileManager.default.removeItem(at: signalURL())
                return
            }
            // 运行标记还在 = 上次没有正常退到后台，多半是卡死/内存被系统强杀。
            if FileManager.default.fileExists(atPath: runURL().path) {
                let crumb = (try? String(contentsOf: breadcrumbURL(), encoding: .utf8)) ?? ""
                record(
                    signal: "ABNORMAL_EXIT",
                    message: "上次运行异常结束（无崩溃信号，疑似卡死被系统强杀）",
                    stack: "",
                    breadcrumb: String(crumb.suffix(400)),
                    uploadImmediately: true
                )
            }
            markRunStart()
        }
    }

    fileprivate static func record(
        signal: String,
        message: String,
        stack: String,
        breadcrumb: String? = nil,
        uploadImmediately: Bool = false
    ) {
        let body: [String: Any] = [
            "signal": signal,
            "message": String(message.prefix(800)),
            "stack": String(stack.prefix(maxStack)),
            "breadcrumb": String((breadcrumb ?? joined()).suffix(600)),
            "appVersion": versionLabel(),
            "systemVersion": UIDevice.current.systemVersion,
            "device": UIDevice.current.model
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        // 崩溃现场先落盘，保证下次启动还能补报。
        try? data.write(to: signalURL(), options: .atomic)
        if uploadImmediately {
            upload(data)
            try? FileManager.default.removeItem(at: signalURL())
        }
    }

    private static func upload(_ data: Data) {
        // 必须走 Endpoints.apiURL：手拼以 / 开头的相对路径会丢掉 base 里的 /api 前缀，
        // 结果打到不存在的地址，崩溃数据全部丢失。
        let url = Endpoints.apiURL("/client-crash")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { _, _, _ in }.resume()
    }

    // MARK: - 文件

    private static func directory() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    }

    private static func fileURL(_ name: String) -> URL? {
        directory()?.appendingPathComponent("OrangeChatCrash", isDirectory: true)
            .appendingPathComponent(name)
    }

    private static func signalURL() -> URL {
        let url = fileURL(signalFile) ?? URL(fileURLWithPath: NSTemporaryDirectory() + signalFile)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        return url
    }

    private static func runURL() -> URL {
        fileURL(runFile) ?? URL(fileURLWithPath: NSTemporaryDirectory() + runFile)
    }

    private static func breadcrumbURL() -> URL {
        fileURL(breadcrumbFile) ?? URL(fileURLWithPath: NSTemporaryDirectory() + breadcrumbFile)
    }

    private static func joined() -> String {
        breadcrumbs.joined(separator: " > ")
    }

    private static func markRunStart() {
        try? "\(Date().timeIntervalSince1970)".write(to: runURL(), atomically: true, encoding: .utf8)
    }

    private static func versionLabel() -> String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }

    fileprivate static func name(of sig: Int32) -> String {
        switch sig {
        case SIGABRT: return "SIGABRT"
        case SIGSEGV: return "SIGSEGV"
        case SIGBUS: return "SIGBUS"
        case SIGILL: return "SIGILL"
        case SIGFPE: return "SIGFPE"
        case SIGTRAP: return "SIGTRAP"
        default: return "SIGNAL(\(sig))"
        }
    }
}

/// 信号处理器：`signal()` 只接受 C 函数指针，所以必须是顶层非泛型、不捕获上下文的函数。
/// 注意：崩溃回调里只能用异步安全的少量 API（写文件 + 取调用栈已可用）。
private func ocSignalHandler(_ sig: Int32) {
    CrashReporter.record(
        signal: "SIGNAL",
        message: CrashReporter.name(of: sig),
        stack: Thread.callStackSymbols.joined(separator: "\n")
    )
}