import Foundation
import Darwin
import UIKit

// MARK: - 信号上下文预置缓冲

// 信号处理里不能分配内存、不能拼接 String、不能加锁，路径与面包屑都在 install() 时
// 预先转成 C 缓冲；handler 只做 open/write/backtrace/close。

private let ocCrashBreadcrumbCapacity = 512
private let ocCrashBacktraceCapacity = 64

private var ocCrashSignalPath = [CChar]()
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
private func ocHandleFatalSignal(_ code: Int32) {
    ocCrashSignalPath.withUnsafeBufferPointer { path in
        guard let base = path.baseAddress else { return }
        let fd = open(base, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        guard fd >= 0 else { return }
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
    private static let payloadLimit = 20_000
    private static let breadcrumbLimit = 8

    private static let stateLock = NSLock()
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

        // 预先准备信号 handler 需要的 C 缓冲。
        ocCrashSignalPath = Array(fileURL(signalFileName).path.utf8CString)
        ocCrashBreadcrumb.initialize(repeating: 0, count: ocCrashBreadcrumbCapacity)
        ocCrashNumberBuffer.initialize(repeating: 0, count: 24)

        NSSetUncaughtExceptionHandler(ocHandleUncaughtException)
        _ = signal(SIGABRT, ocHandleFatalSignal)
        _ = signal(SIGSEGV, ocHandleFatalSignal)
        _ = signal(SIGBUS, ocHandleFatalSignal)
        _ = signal(SIGILL, ocHandleFatalSignal)
        _ = signal(SIGFPE, ocHandleFatalSignal)
        _ = signal(SIGTRAP, ocHandleFatalSignal)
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

    /// 启动后调用：有遗留崩溃文件就上报，成功即删除，失败留到下次启动重试。
    static func uploadPendingIfNeeded() {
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
        if let report = readPendingReport(), await post(report) {
            try? FileManager.default.removeItem(at: fileURL(pendingFileName))
        }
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
