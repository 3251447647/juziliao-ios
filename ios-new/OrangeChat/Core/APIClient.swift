import Foundation
import UIKit

/// 统一错误：所有网络层失败都收敛成这个类型，界面层只需读 message。
enum APIClientError: LocalizedError {
    case notConfigured
    case unauthorized(code: String?, message: String?)
    case server(code: String, message: String, status: Int)
    case network(String)
    case decoding(String)
    case upload(String)

    var errorDescription: String? { message }

    var message: String {
        switch self {
        case .notConfigured:
            return "服务器地址不可用，请检查网络或应用配置"
        case .unauthorized(_, let message):
            let text = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? "登录已过期，请重新登录" : text
        case .server(_, let message, _):
            let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? "服务器繁忙，请稍后重试" : text
        case .network(let text):
            return text.isEmpty ? "网络异常，请稍后重试" : text
        case .decoding:
            return "数据解析失败，请稍后重试"
        case .upload(let text):
            return text.isEmpty ? "上传失败，请稍后重试" : text
        }
    }

    /// 服务端业务错误码（如 ACCOUNT_BANNED / TOO_MANY_ATTEMPTS）。
    var code: String? {
        switch self {
        case .notConfigured: return "NOT_CONFIGURED"
        case .unauthorized(let code, _): return code ?? "UNAUTHORIZED"
        case .server(let code, _, _): return code
        case .network: return "NETWORK"
        case .decoding: return "DECODING"
        case .upload: return "UPLOAD"
        }
    }

    var statusCode: Int? {
        switch self {
        case .unauthorized: return 401
        case .server(_, _, let status): return status
        default: return nil
        }
    }

    var isUnauthorized: Bool {
        if case .unauthorized = self { return true }
        return false
    }

    var isCancelled: Bool {
        if case .network(let text) = self { return text == "已取消" }
        return false
    }
}

/// 服务端错误体：{"ok": false, "error": {"code", "message"}}。
private struct ServerErrorBody: Decodable {
    var code: String?
    var message: String?
}

/// 泛型客户端：自动附 Bearer token；401 时按 token 单飞刷新（同一 token 只刷一次）。
///
/// 线程约定：对外方法都是 async，回调发生在各自启动的 async 上下文中；
/// UI 侧持有本类的 `AppState` 是 `@MainActor`，因此所有状态回写都在主线程。
@MainActor
final class APIClient {
    static let shared = APIClient()

    private enum RefreshOutcome: Sendable {
        case success(String)
        case rejected
        case failed
    }

    /// 可直接使用的 JSON 请求体别名，避免各调用点重复拼装。
    typealias JSONBody = [String: Any]

    private let session: URLSession

    /// 刷新单飞：按「旧 token」复用同一个刷新任务。
    private let refreshLock = NSLock()
    private var refreshTask: Task<RefreshOutcome, Never>?

    /// 会话失效回调（401 且刷新失败时触发），由 AppState 绑定一次。
    var onUnauthorized: (@MainActor () -> Void)?

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 60
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = ["Accept": "application/json"]
        session = URLSession(configuration: configuration)
    }

    private var token: String? { SessionStore.shared.token }

    // MARK: - 泛型请求

    func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        try await perform(method: "GET", path: path, query: query, body: nil)
    }

    func post<T: Decodable>(_ path: String, body: Any? = nil, query: [String: String] = [:]) async throws -> T {
        try await perform(method: "POST", path: path, query: query, body: body)
    }

    func put<T: Decodable>(_ path: String, body: Any? = nil, query: [String: String] = [:]) async throws -> T {
        try await perform(method: "PUT", path: path, query: query, body: body)
    }

    func patch<T: Decodable>(_ path: String, body: Any? = nil, query: [String: String] = [:]) async throws -> T {
        try await perform(method: "PATCH", path: path, query: query, body: body)
    }

    func delete<T: Decodable>(_ path: String, body: Any? = nil, query: [String: String] = [:]) async throws -> T {
        try await perform(method: "DELETE", path: path, query: query, body: body)
    }

    /// 不需要解码结果的写操作。
    @discardableResult
    func send(_ method: String, _ path: String, body: Any? = nil) async throws -> EmptyResponse {
        try await perform(method: method, path: path, query: [:], body: body)
    }

    // MARK: - 专用接口

    func login(account: String, password: String) async throws -> AuthResponse {
        try await post(Endpoints.Path.login, body: ["account": account, "password": password])
    }

    func register(_ body: JSONBody) async throws -> AuthResponse {
        try await post(Endpoints.Path.register, body: body)
    }

    func fetchMe() async throws -> User {
        let payload: UserPayload = try await get(Endpoints.Path.me)
        return payload.user
    }

    func fetchPublicConfig() async throws -> PublicConfig {
        try await get(Endpoints.Path.config)
    }

    /// 主动刷新 token（启动时校验会话）；返回 false 表示会话已失效或网络失败。
    /// 网络错误不清 token：调用方应保留本地会话。
    func refreshTokenOnce() async throws -> Bool {
        guard let current = token else { return false }
        let outcome = await refreshToken(current)
        switch outcome {
        case .success(let token):
            return !token.isEmpty
        case .rejected, .failed:
            return false
        }
    }

    // MARK: - 请求实现

    private func perform<T: Decodable>(
        method: String,
        path: String,
        query: [String: String],
        body: Any?
    ) async throws -> T {
        let request = try makeRequest(method: method, path: path, query: query, body: body, useToken: true)
        let (data, response) = try await send(request: request)
        let http = response
        if http.statusCode == 401 {
            let tokenUsed = usedToken(from: request)
            let outcome = await refreshToken(tokenUsed)
            switch outcome {
            case .success(let refreshed):
                var retry = try makeRequest(method: method, path: path, query: query, body: body, useToken: true)
                retry.setValue("Bearer \(refreshed)", forHTTPHeaderField: "Authorization")
                let (retryData, retryHTTP) = try await send(request: retry)
                if retryHTTP.statusCode == 401 {
                    await notifyUnauthorized()
                    throw APIClientError.unauthorized(code: "HTTP_401", message: nil)
                }
                return try decodeEnvelope(retryData, status: retryHTTP.statusCode, path: path)
            case .rejected:
                await notifyUnauthorized()
                let serverError = Self.parseError(data)
                throw APIClientError.unauthorized(code: serverError?.code, message: serverError?.message)
            case .failed:
                throw APIClientError.network("登录状态校验失败，请检查网络")
            }
        }
        return try decodeEnvelope(data, status: http.statusCode, path: path)
    }

    private func makeRequest(
        method: String,
        path: String,
        query: [String: String],
        body: Any?,
        useToken: Bool
    ) throws -> URLRequest {
        guard Endpoints.isAPIConfigured else { throw APIClientError.notConfigured }
        let url = Endpoints.apiURL(path, query: query)
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw APIClientError.notConfigured
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = token, useToken, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try encodeBody(body)
        }
        return request
    }

    private func encodeBody(_ body: Any) throws -> Data {
        if let data = body as? Data { return data }
        if let object = body as? AnyEncodable {
            do {
                return try JSONEncoder().encode(object)
            } catch {
                throw APIClientError.decoding("请求参数编码失败")
            }
        }
        guard JSONSerialization.isValidJSONObject(body) else {
            throw APIClientError.decoding("请求参数不是合法 JSON")
        }
        do {
            return try JSONSerialization.data(withJSONObject: body)
        } catch {
            throw APIClientError.decoding("请求参数编码失败")
        }
    }

    private func send(request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIClientError.network("服务器响应异常")
            }
            return (data, http)
        } catch let error as APIClientError {
            throw error
        } catch let error as URLError {
            if error.code == .cancelled { throw APIClientError.network("已取消") }
            if error.code == .timedOut { throw APIClientError.network("请求超时，请检查网络") }
            if error.code == .notConnectedToInternet || error.code == .networkConnectionLost {
                throw APIClientError.network("网络已断开，请检查网络")
            }
            throw APIClientError.network("网络异常，请稍后重试")
        } catch {
            throw APIClientError.network("网络异常，请稍后重试")
        }
    }

    /// 解码 {"ok": true, "data": ...}；网关错误页 / 非 JSON 给出可读错误。
    private func decodeEnvelope<T: Decodable>(_ data: Data, status: Int, path: String) throws -> T {
        if !(200..<300).contains(status) {
            let serverError = Self.parseError(data)
            throw APIClientError.server(
                code: serverError?.code ?? "HTTP_\(status)",
                message: serverError?.message ?? "请求失败（\(status)）",
                status: status
            )
        }
        // 先按标准包装解；不是包装结构的（如 /health 直接回 {ok:true}）交给模型自己解。
        if let envelope = try? JSONDecoder().decode(APIEnvelope<T>.self, from: data) {
            if !envelope.ok {
                let payload = envelope.error
                throw APIClientError.server(
                    code: payload?.codeKey ?? "ERROR",
                    message: payload?.displayMessage ?? "请求失败",
                    status: status
                )
            }
            if let value = envelope.data { return value }
            if let empty = EmptyResponse() as? T { return empty }
            throw APIClientError.decoding("响应缺少 data：\(path)")
        }
        if data.isEmpty, let empty = EmptyResponse() as? T { return empty }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIClientError.decoding("数据解析失败：\(path)")
        }
    }

    private static func parseError(_ data: Data) -> ServerErrorBody? {
        guard let envelope = try? JSONDecoder().decode(APIEnvelope<EmptyResponse>.self, from: data),
              let payload = envelope.error else {
            return nil
        }
        return ServerErrorBody(code: payload.code, message: payload.message)
    }

    private func usedToken(from request: URLRequest) -> String? {
        guard let header = request.value(forHTTPHeaderField: "Authorization"),
              header.hasPrefix("Bearer ") else { return nil }
        return String(header.dropFirst("Bearer ".count))
    }

    @MainActor
    private func notifyUnauthorized() {
        onUnauthorized?()
    }

    // MARK: - Token 刷新（单飞）

    /// 同一个旧 token 的并发 401 只发一次 /auth/refresh。
    /// - success: 有新 token（或其它请求已经刷新过）
    /// - rejected: 服务端明确判定会话无效
    /// - failed: 网络 / 服务异常，保留本地 token，不登出
    private func refreshToken(_ staleToken: String?) async -> RefreshOutcome {
        let current = SessionStore.shared.token
        // 别的请求已经刷新过：直接用新 token 重试。
        if let current, let staleToken, current != staleToken, !current.isEmpty {
            return .success(current)
        }
        guard let fallback = current, !fallback.isEmpty else { return .rejected }

        let task: Task<RefreshOutcome, Never>
        refreshLock.lock()
        if let existing = refreshTask {
            task = existing
        } else {
            let newTask = Task<RefreshOutcome, Never> { [weak self] in
                guard let self else { return .failed }
                return await self.performRefresh(token: fallback)
            }
            refreshTask = newTask
            task = newTask
        }
        refreshLock.unlock()

        let result = await task.value
        refreshLock.lock()
        refreshTask = nil
        refreshLock.unlock()
        return result
    }

    /// 真正发 /auth/refresh。网络失败返回 failed（保留本地 token，不登出）。
    private func performRefresh(token: String) async -> RefreshOutcome {
        guard Endpoints.isAPIConfigured else { return .failed }
        var request = URLRequest(url: Endpoints.apiURL(Endpoints.Path.refresh))
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{}".utf8)
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failed }
            if http.statusCode == 401 {
                return .rejected
            }
            guard (200..<300).contains(http.statusCode) else { return .failed }
            guard let envelope = try? JSONDecoder().decode(APIEnvelope<AuthResponse>.self, from: data),
                  envelope.ok,
                  let payload = envelope.data,
                  !payload.token.isEmpty else {
                return .failed
            }
            SessionStore.shared.replaceToken(payload.token)
            SessionStore.shared.update(user: payload.user)
            NotificationCenter.default.post(name: .ocTokenRefreshed, object: nil)
            return .success(payload.token)
        } catch {
            return .failed
        }
    }

    // MARK: - 上传

    func uploadImage(data: Data, fileName: String = "image.jpg") async throws -> String {
        try await upload(data: data, fileName: fileName, mimeType: "image/jpeg")
    }

    func uploadImage(_ image: UIImage) async throws -> String {
        guard let data = ImageTool.jpegData(image) else {
            throw APIClientError.upload("图片处理失败")
        }
        return try await uploadImage(data: data)
    }

    func uploadVideo(data: Data, fileName: String = "video.mp4") async throws -> String {
        try await upload(data: data, fileName: fileName, mimeType: "video/mp4")
    }

    func uploadVideo(url: URL) async throws -> String {
        // 视频动辄几十 MB，必须在后台线程读盘：调用方（ChatView）在主 actor，
        // 直接 Data(contentsOf:) 会卡住 UI，用户表现为「选完视频就卡死」。
        let ext = url.pathExtension.lowercased()
        let name = ext.isEmpty ? "video.mp4" : "video.\(ext)"
        let mime = ext == "mov" ? "video/quicktime" : "video/mp4"
        let data = try await Task.detached(priority: .userInitiated) { () throws -> Data in
            do {
                return try Data(contentsOf: url, options: .mappedIfSafe)
            } catch {
                throw APIClientError.upload("读取视频失败")
            }
        }.value
        return try await upload(data: data, fileName: name, mimeType: mime)
    }

    /// multipart/form-data，字段名固定为 `file`（服务端 multipart.js 只接受该字段）。
    /// 返回服务端下发的绝对地址（/uploads/... 已拼好站点根）。
    func upload(data: Data, fileName: String, mimeType: String) async throws -> String {
        guard Endpoints.isAPIConfigured else { throw APIClientError.notConfigured }
        guard !data.isEmpty else { throw APIClientError.upload("文件为空") }
        var request = try await makeUploadRequest()
        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.multipartBody(
            boundary: boundary,
            field: "file",
            fileName: fileName,
            mimeType: mimeType,
            data: data
        )
        do {
            let (body, http) = try await send(request: request)
            if http.statusCode == 401 {
                let outcome = await refreshToken(token)
                switch outcome {
                case .success:
                    var retry = try await makeUploadRequest()
                    retry.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
                    retry.httpBody = Self.multipartBody(
                        boundary: boundary,
                        field: "file",
                        fileName: fileName,
                        mimeType: mimeType,
                        data: data
                    )
                    let (retryBody, retryHTTP) = try await send(request: retry)
                    return try Self.parseUpload(body: retryBody, status: retryHTTP.statusCode)
                case .rejected:
                    await notifyUnauthorized()
                    throw APIClientError.unauthorized(code: "HTTP_401", message: nil)
                case .failed:
                    throw APIClientError.network("登录状态校验失败，请检查网络")
                }
            }
            return try Self.parseUpload(body: body, status: http.statusCode)
        }
    }

    private func makeUploadRequest() async throws -> URLRequest {
        var request = URLRequest(url: Endpoints.apiURL(Endpoints.Path.upload))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 120
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private static func parseUpload(body: Data, status: Int) throws -> String {
        if !(200..<300).contains(status) {
            let serverError = parseError(body)
            throw APIClientError.upload(serverError?.message ?? "上传失败（\(status)）")
        }
        guard let envelope = try? JSONDecoder().decode(APIEnvelope<UploadResponse>.self, from: body) else {
            throw APIClientError.upload("上传响应解析失败")
        }
        guard envelope.ok, let url = envelope.data?.url, !url.isEmpty else {
            throw APIClientError.upload(envelope.error?.displayMessage ?? "上传失败")
        }
        return url
    }

    private static func multipartBody(
        boundary: String,
        field: String,
        fileName: String,
        mimeType: String,
        data: Data
    ) -> Data {
        var body = Data()
        let line = "--\(boundary)\r\n"
        body.append(Data(line.utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(field)\"; filename=\"\(fileName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return body
    }
}

/// 任意 Encodable 的擦除类型：调用方有模型时可直接传，不必降到 [String: Any]。
struct AnyEncodable: Encodable {
    private let encodeClosure: (Encoder) throws -> Void

    init<T: Encodable>(_ value: T) {
        encodeClosure = { encoder in try value.encode(to: encoder) }
    }

    func encode(to encoder: Encoder) throws {
        try encodeClosure(encoder)
    }
}
