import Foundation
import Darwin
import UIKit

// MARK: - 信号上下文预置缓冲

// 信号处理里不能分配内存、不能拼接 String、不能加锁，路径与面包屑都在 install() 时
// 预先转成 C 缓冲；handler 只做 open/write/backtrace/close。

private let ocCrashBreadcrumbCapacity = 512
private let ocCrashBacktraceCapacity = 64

/// install() 时用 strdup 分配，信号上下文里只读这个裸指针（不碰 Swift Array/String）。
private var ocCrashSignalPath: UnsafeMutablePointer<CChar>?
private var ocCrashBreadcrumb = UnsafeMutablePointer<CChar>.allocate(capacity: ocCrashBreadcrumbCapacity)
private var ocCrashBreadcrumbLength = 0
private var ocCrashBacktrace = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: ocCrashBacktraceCapacity)
private var ocCrashNumberBuffer = UnsafeMutablePointer<CChar>.allocate(capacity: 24)
/// 最近几条面包屑的 Swift 文本，仅给未捕获异常 handler 使用（不进信号上下文）。
private var ocCrashRecentBreadcrumbText = ""

@_silgen_name("backtrace")
private func ocBacktrace(_ buffer: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ size: Int32) -> Int32

@_silgen_name("backtrace_symbols_fd")
private func ocBacktraceSymbolsFd(_ buffer: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ size: Int32, _ fd: Int32)

/// 只接受字面量，避免在信号上下文里触碰 String 存储。
private func ocSignalWrite(_ fd: Int32, _ text: StaticString) {
    guard text.hasPointerRepresentation else { return }
    _ = write(fd, text.utf8Start, text.utf8CodeUnitCount)
}

/// 手写十进制输出，替代 snprintf（后者不保证异步信号安全）。
private func ocSignalWriteInt(_ fd: Int32, _ value: Int64) {
    var number = value
    let negative = number < 0
    if negative { number = -number }
    var index = 24
    repeat {
        index -= 1
        ocCrashNumberBuffer[index] = CChar(48 + Int(number % 10))
        number /= 10
    } while number > 0
    if negative {
        index -= 1
        ocCrashNumberBuffer[index] = 45
    }
    _ = write(fd, ocCrashNumberBuffer + index, 24 - index)
}

/// 致命信号：先落盘崩溃现场，再把信号交还系统默认处理，避免吞掉崩溃。
/// 这里只碰 install() 预分配好的 C 缓冲与裸指针，避免 Swift 容器在信号上下文里加锁/分配。
private func ocHandleFatalSignal(_ code: Int32) {
    if let path = ocCrashSignalPath {
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        if fd >= 0 {
            ocSignalWrite(fd, "signal=")
            ocSignalWriteInt(fd, Int64(code))
            ocSignalWrite(fd, "\nbreadcrumb=")
            if ocCrashBreadcrumbLength > 0 {
                _ = write(fd, ocCrashBreadcrumb, ocCrashBreadcrumbLength)
            }
            ocSignalWrite(fd, "\nstack:\n")
            let frames = ocBacktrace(ocCrashBacktrace, Int32(ocCrashBacktraceCapacity))
            if frames > 0 {
                ocBacktraceSymbolsFd(ocCrashBacktrace, frames, fd)
            }
            _ = close(fd)
        }
    }
    _ = signal(code, SIG_DFL)
    _ = raise(code)
}

// MARK: - 上报数据

private struct CrashPendingReport: Codable {
    var signal: String
    var message: String
    var stack: String
    var breadcrumb: String
    var appVersion: String
    var systemVersion: String
    var device: String
}

/// 未捕获的 Objective-C 异常：不在信号上下文，可以正常写 JSON 文件。
private func ocHandleUncaughtException(_ exception: NSException) {
    let report = CrashPendingReport(
        signal: "NSException",
        message: "\(exception.name.rawValue): \(exception.reason ?? "")",
        stack: exception.callStackSymbols.joined(separator: "\n"),
        breadcrumb: ocCrashRecentBreadcrumbText,
        appVersion: CrashReporter.cachedAppVersion,
        systemVersion: CrashReporter.cachedSystemVersion,
        device: CrashReporter.cachedDevice
    )
    CrashReporter.persist(report: report)
}

// MARK: - CrashReporter

/// 崩溃采集：异常/信号先写 Documents 下的临时文件，下次启动 POST 到服务端后删除。
final class CrashReporter {
    static let shared = CrashReporter()

    private static let endpoint = URL(string: "https://juziliao.cn/api/client-crash")!
    private static let pendingFileName = "crash-pending.json"
    private static let signalFileName = "crash-signal.txt"
    private static let hangFileName = "crash-hang.txt"
    private static let runMarkerFileName = "run.marker"
    private static let lastBreadcrumbFileName = "last-breadcrumb.txt"
    private static let payloadLimit = 20_000
    private static let breadcrumbLimit = 8

    private static let stateLock = NSLock()
    private static let onceLock = NSLock()
    private static var onceKeys: Set<String> = []
    private static var installed = false
    private static var uploading = false

    static var cachedAppVersion = "unknown"
    static var cachedSystemVersion = "unknown"
    static var cachedDevice = "unknown"

    private var breadcrumbs: [String] = []

    private init() {}

    /// 幂等安装，须在 App 启动最早处调用。
    static func install() {
        stateLock.lock()
        let isFirstInstall = !installed
        installed = true
        stateLock.unlock()
        guard isFirstInstall else { return }

        cachedAppVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        cachedSystemVersion = UIDevice.current.systemVersion
        cachedDevice = UIDevice.current.model

        // 预先准备信号 handler 需要的 C 缓冲；路径用 strdup 固化成裸指针。
        if ocCrashSignalPath == nil {
            ocCrashSignalPath = strdup(fileURL(signalFileName).path)
        }
        ocCrashBreadcrumb.initialize(repeating: 0, count: ocCrashBreadcrumbCapacity)
        ocCrashNumberBuffer.initialize(repeating: 0, count: 24)

        markRunStart()
        startHangWatchdog()
        NSSetUncaughtExceptionHandler(ocHandleUncaughtException)
        _ = signal(SIGABRT, ocHandleFatalSignal)
        _ = signal(SIGSEGV, ocHandleFatalSignal)
        _ = signal(SIGBUS, ocHandleFatalSignal)
        _ = signal(SIGILL, ocHandleFatalSignal)
        _ = signal(SIGFPE, ocHandleFatalSignal)
        _ = signal(SIGTRAP, ocHandleFatalSignal)
    }

    /// 同一 key 进程内只落一条，供视图 body 求值路径做一次性定位（避免每次重算都刷屏）。
    static func markOnce(_ key: String) {
        onceLock.lock()
        let isFirst = onceKeys.insert(key).inserted
        onceLock.unlock()
        guard isFirst else { return }
        mark(key)
    }

    /// 记录崩溃前的操作轨迹：内存里保留最近 8 条，同时把最后一条同步到信号可读缓冲。
    static func mark(_ breadcrumb: String) {
        let text = String(breadcrumb.prefix(240))
        shared.record(text)
    }

    private func record(_ text: String) {
        CrashReporter.stateLock.lock()
        breadcrumbs.append(text)
        if breadcrumbs.count > CrashReporter.breadcrumbLimit {
            breadcrumbs.removeFirst(breadcrumbs.count - CrashReporter.breadcrumbLimit)
        }
        let recent = breadcrumbs.joined(separator: " | ")
        CrashReporter.stateLock.unlock()
        CrashReporter.storeSignalBreadcrumb(text)
        ocCrashRecentBreadcrumbText = recent
        try? text.write(to: CrashReporter.fileURL(CrashReporter.lastBreadcrumbFileName), atomically: true, encoding: .utf8)
    }

    private static func storeSignalBreadcrumb(_ text: String) {
        let bytes = Array(text.utf8.prefix(ocCrashBreadcrumbCapacity - 1))
        guard !bytes.isEmpty else {
            ocCrashBreadcrumbLength = 0
            return
        }
        for (index, byte) in bytes.enumerated() {
            ocCrashBreadcrumb[index] = CChar(bitPattern: byte)
        }
        ocCrashBreadcrumb[bytes.count] = 0
        ocCrashBreadcrumbLength = bytes.count
    }

    // MARK: - 运行标记 / 卡死看门狗

    /// 每次启动写运行标记；正常进入后台时清除。下次启动若标记仍在，说明上次被系统强杀（卡死/内存）。
    private static func markRunStart() {
        let text = "\(Date().timeIntervalSince1970)"
        try? text.write(to: fileURL(runMarkerFileName), atomically: true, encoding: .utf8)
    }

    /// 正常退到后台时调用：清除运行标记，避免把正常杀进程误判成卡死。
    static func markCleanExit() {
        try? FileManager.default.removeItem(at: fileURL(runMarkerFileName))
    }

    /// 主线程卡死检测：后台定时 ping 主队列，连续 6 秒无响应就写卡死现场。
    /// 看门狗状态用类持有，避免在并发闭包里捕获可变变量。
    private final class HangProbe {
        private let lock = NSLock()
        private var lastPong = Date().timeIntervalSince1970
        func pong() {
            lock.lock()
            lastPong = Date().timeIntervalSince1970
            lock.unlock()
        }
        func silentSeconds() -> TimeInterval {
            lock.lock()
            defer { lock.unlock() }
            return Date().timeIntervalSince1970 - lastPong
        }
        func reset() {
            pong()
        }
    }

    private static func startHangWatchdog() {
        let queue = DispatchQueue(label: "oc.crash.hang", qos: .utility)
        let probe = HangProbe()
        queue.async {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 2, repeating: 2)
            timer.setEventHandler {
                DispatchQueue.main.async {
                    probe.pong()
                }
                let silent = probe.silentSeconds()
                if silent > 6 {
                    writeHangReport(silent: silent)
                    probe.reset()
                }
            }
            timer.resume()
        }
    }

    private static func writeHangReport(silent: TimeInterval) {
        let breadcrumb = (try? String(contentsOf: fileURL(lastBreadcrumbFileName), encoding: .utf8)) ?? ocCrashRecentBreadcrumbText
        let report = CrashPendingReport(
            signal: "HANG",
            message: "主线程卡死 \(Int(silent)) 秒（可能被系统强杀）",
            stack: "hang watchdog",
            breadcrumb: breadcrumb,
            appVersion: cachedAppVersion,
            systemVersion: cachedSystemVersion,
            device: cachedDevice
        )
        try? JSONEncoder().encode(report).write(to: fileURL(hangFileName), options: .atomic)
    }

    /// 启动后调用：有遗留崩溃文件就上报，成功即删除，失败留到下次启动重试。
    static func uploadPendingIfNeeded() {
        reportAbnormalExitIfNeeded()
        guard hasPendingReport() else { return }

        stateLock.lock()
        if uploading {
            stateLock.unlock()
            return
        }
        uploading = true
        stateLock.unlock()

        Task.detached(priority: .utility) {
            await performUpload()
            stateLock.lock()
            uploading = false
            stateLock.unlock()
        }
    }

    fileprivate static func persist(report: CrashPendingReport) {
        guard let data = try? JSONEncoder().encode(report) else { return }
        try? data.write(to: fileURL(pendingFileName), options: .atomic)
    }

    // MARK: - 上传

    private static func hasPendingReport() -> Bool {
        let manager = FileManager.default
        return manager.fileExists(atPath: fileURL(signalFileName).path)
            || manager.fileExists(atPath: fileURL(hangFileName).path)
            || manager.fileExists(atPath: fileURL(pendingFileName).path)
    }

    private static func performUpload() async {
        // 信号崩溃优先：它通常就是用户点会话后必现的那次崩溃。
        if FileManager.default.fileExists(atPath: fileURL(signalFileName).path) {
            if let report = readSignalReport(), await post(report) {
                try? FileManager.default.removeItem(at: fileURL(signalFileName))
            }
            return
        }
        if FileManager.default.fileExists(atPath: fileURL(hangFileName).path) {
            if let report = readJSONReport(hangFileName), await post(report) {
                try? FileManager.default.removeItem(at: fileURL(hangFileName))
            }
            return
        }
        if let report = readPendingReport(), await post(report) {
            try? FileManager.default.removeItem(at: fileURL(pendingFileName))
        }
    }

    /// 上次运行没有正常退到后台就消失了：多半是卡死/被强杀，补一条面包屑上报后清除标记。
    private static func reportAbnormalExitIfNeeded() {
        let marker = fileURL(runMarkerFileName)
        let manager = FileManager.default
        guard manager.fileExists(atPath: marker.path) else { return }
        if manager.fileExists(atPath: fileURL(signalFileName).path)
            || manager.fileExists(atPath: fileURL(hangFileName).path)
            || manager.fileExists(atPath: fileURL(pendingFileName).path) {
            return
        }
        let breadcrumb = (try? String(contentsOf: fileURL(lastBreadcrumbFileName), encoding: .utf8)) ?? ""
        let report = CrashPendingReport(
            signal: "ABNORMAL_EXIT",
            message: "上次运行异常结束（无崩溃信号，疑似卡死被系统强杀）",
            stack: "",
            breadcrumb: breadcrumb,
            appVersion: cachedAppVersion,
            systemVersion: cachedSystemVersion,
            device: cachedDevice
        )
        Task.detached(priority: .utility) {
            _ = await post(report)
        }
        try? manager.removeItem(at: marker)
        markRunStart()
    }

    private static func readJSONReport(_ name: String) -> CrashPendingReport? {
        guard let data = try? Data(contentsOf: fileURL(name)) else { return nil }
        return try? JSONDecoder().decode(CrashPendingReport.self, from: data)
    }

    private static func readPendingReport() -> CrashPendingReport? {
        guard let data = try? Data(contentsOf: fileURL(pendingFileName)) else { return nil }
        return try? JSONDecoder().decode(CrashPendingReport.self, from: data)
    }

    private static func readSignalReport() -> CrashPendingReport? {
        guard let data = try? Data(contentsOf: fileURL(signalFileName)),
              let text = String(data: data, encoding: .utf8) else { return nil }

        var signal = "0"
        var breadcrumb = ""
        var stack: [String] = []
        var inStack = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if inStack {
                stack.append(String(line))
                continue
            }
            if line.hasPrefix("signal=") {
                signal = String(line.dropFirst("signal=".count))
            } else if line.hasPrefix("breadcrumb=") {
                breadcrumb = String(line.dropFirst("breadcrumb=".count))
            } else if line.hasPrefix("stack:") {
                inStack = true
            }
        }
        guard !stack.isEmpty || !breadcrumb.isEmpty else { return nil }
        let name = signalName(signal)
        return CrashPendingReport(
            signal: signal,
            message: "fatal signal \(signal)" + (name.isEmpty ? "" : " (\(name))"),
            stack: stack.joined(separator: "\n"),
            breadcrumb: breadcrumb,
            appVersion: cachedAppVersion,
            systemVersion: cachedSystemVersion,
            device: cachedDevice
        )
    }

    private static func signalName(_ value: String) -> String {
        switch value {
        case "4": return "SIGILL"
        case "5": return "SIGTRAP"
        case "6": return "SIGABRT"
        case "8": return "SIGFPE"
        case "10": return "SIGBUS"
        case "11": return "SIGSEGV"
        default: return ""
        }
    }

    private static func post(_ report: CrashPendingReport) async -> Bool {
        // 服务端单次上限 20KB，按预算逐级收缩堆栈直到整包不超限。
        for stackBudget in [14_000, 10_000, 6_000, 2_000] {
            if let body = encodeBody(report, stackBudget: stackBudget), body.count <= payloadLimit {
                return await send(body)
            }
        }
        return false
    }

    private static func encodeBody(_ report: CrashPendingReport, stackBudget: Int) -> Data? {
        let payload = CrashPendingReport(
            signal: clipped(report.signal, maxBytes: 120),
            message: clipped(report.message, maxBytes: 2_000),
            stack: clipped(report.stack, maxBytes: stackBudget),
            breadcrumb: clipped(report.breadcrumb, maxBytes: 1_200),
            appVersion: clipped(report.appVersion, maxBytes: 120),
            systemVersion: clipped(report.systemVersion, maxBytes: 120),
            device: clipped(report.device, maxBytes: 120)
        )
        return try? JSONEncoder().encode(payload)
    }

    private static func send(_ body: Data) async -> Bool {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode) else { return false }
            return true
        } catch {
            return false
        }
    }

    /// 按 UTF-8 字节裁剪，避免中文超限；服务端单次上限 20KB。
    private static func clipped(_ text: String, maxBytes: Int) -> String {
        guard text.utf8.count > maxBytes else { return text }
        var result = ""
        var used = 0
        for character in text {
            let size = String(character).utf8.count
            if used + size > maxBytes - 3 { break }
            result.append(character)
            used += size
        }
        return result + "..."
    }

    private static func fileURL(_ name: String) -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(name)
    }
}
