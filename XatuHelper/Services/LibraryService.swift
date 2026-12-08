import Foundation

enum LibraryError: LocalizedError {
    case missingCredentials
    case needCaptcha
    case sessionExpired
    case serverMessage(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "请先登录统一身份认证账号"
        case .needCaptcha:
            return "统一身份认证需要验证码，请先在网页版完成一次登录"
        case .sessionExpired:
            return "图书馆会话已过期，请刷新重试"
        case .serverMessage(let msg):
            return msg.isEmpty ? "请求失败，请稍后重试" : msg
        case .invalidResponse:
            return "图书馆返回的数据格式异常"
        }
    }
}

/// 西安工业大学图书馆（space.xatu.edu.cn/mspace/）CAS 自动认证与接口客户端。
@MainActor
final class LibraryService: ObservableObject {
    static let shared = LibraryService()

    @Published private(set) var userInfo: LibraryUserInfo?
    @Published private(set) var stats: LibraryUserStats?
    @Published private(set) var loanQuotaText: String?

    private var hasVerifiedSession = false
    private var sessionTask: Task<Void, Error>?

    private static let userInfoKey = "xatu.library.userInfo"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.userInfoKey),
           let info = try? JSONDecoder().decode(LibraryUserInfo.self, from: data) {
            self.userInfo = info
        }
    }

    // MARK: - 会话管理与 CAS 自动保活

    func clearSession() {
        sessionTask?.cancel()
        sessionTask = nil
        hasVerifiedSession = false
        userInfo = nil
        stats = nil
        loanQuotaText = nil
        UserDefaults.standard.removeObject(forKey: Self.userInfoKey)

        HTTPCookieStorage.shared.cookies?.forEach { cookie in
            if cookie.domain.contains(LibraryConstants.spaceHost) {
                HTTPCookieStorage.shared.deleteCookie(cookie)
            }
        }
    }

    func ensureSession(forceRefresh: Bool = false) async throws {
        if hasVerifiedSession && !forceRefresh {
            return
        }
        if let running = sessionTask {
            try await running.value
            return
        }

        let task = Task<Void, Error> {
            defer { sessionTask = nil }
            let landedOnAuth = try await performCASTicketExchange()
            if landedOnAuth {
                let identity = Preferences.campusIdentity
                guard let studentID = Preferences.studentID,
                      !studentID.isEmpty,
                      let password = Keychain.effectiveCASPassword(account: studentID, identity: identity),
                      !password.isEmpty else {
                    throw LibraryError.missingCredentials
                }
                do {
                    try await CASService().login(
                        username: studentID,
                        password: password,
                        service: identity == .graduate ? LibraryConstants.casEntryURL : CASService.service,
                        preserveGraduateCookies: identity == .graduate
                    )
                } catch AppError.needCaptcha {
                    throw LibraryError.needCaptcha
                } catch {
                    throw LibraryError.serverMessage(error.localizedDescription)
                }
                let stillOnAuth = try await performCASTicketExchange()
                if stillOnAuth {
                    throw LibraryError.sessionExpired
                }
            }
            hasVerifiedSession = true
            CookieVault.pinAndSave()
        }
        sessionTask = task
        try await task.value
    }

    private func performCASTicketExchange() async throws -> Bool {
        guard let url = URL(string: LibraryConstants.casEntryURL) else {
            throw LibraryError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let (_, response) = try await Net.session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LibraryError.invalidResponse
        }
        let finalURL = http.url
        let isAuthPage = (finalURL?.host?.contains("authserver.xatu.edu.cn") ?? false)
            && (finalURL?.path.contains("/login") ?? false)
        return isAuthPage
    }

    private func persistUserInfo(_ info: LibraryUserInfo) {
        self.userInfo = info
        if let data = try? JSONEncoder().encode(info) {
            UserDefaults.standard.set(data, forKey: Self.userInfoKey)
        }
    }

    // MARK: - 业务接口

    @discardableResult
    func fetchUserInfo() async throws -> LibraryUserInfo {
        let info: LibraryUserInfo = try await get("/opac/users/info", requiresAuth: true)
        persistUserInfo(info)
        return info
    }

    @discardableResult
    func fetchUserStats() async throws -> LibraryUserStats {
        let result: LibraryUserStats = try await get("/opac/users/stats", requiresAuth: true)
        self.stats = result
        return result
    }

    @discardableResult
    func fetchLoanQuota() async throws -> String {
        let quota: String = try await get("/opac/users/loan_info", requiresAuth: true)
        self.loanQuotaText = quota
        return quota
    }

    func fetchLoans(page: Int = 1, pageSize: Int = 20) async throws -> LibraryPageData<LibraryLoanItem> {
        let query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "pageSize", value: String(pageSize))
        ]
        let pageData: LibraryPageData<LibraryLoanItem> = try await get("/opac/users/loans", query: query, requiresAuth: true)
        var items = pageData.items
        if !items.isEmpty,
           let maxData: LibraryPageData<LibraryMaxRenewItem> = try? await get("/opac/users/loan_max_renew_times", query: query, requiresAuth: true) {
            let maxByBarcode = Dictionary(
                maxData.items.map { ($0.barCode, $0.maxRenewTimes) },
                uniquingKeysWith: { first, _ in first }
            )
            for idx in items.indices {
                if let maxTimes = maxByBarcode[items[idx].barCode] {
                    items[idx].canRenewTimes = max(0, maxTimes - items[idx].renewTimes)
                }
            }
        }
        return LibraryPageData(total: pageData.total, items: items)
    }

    func renewBook(loanId: String) async throws -> LibraryRenewResult {
        let body: [String: Any] = ["loanId": loanId, "source": 1]
        return try await postJSON("/opac/users/renew", body: body, requiresAuth: true)
    }

    func renewAllBooks() async throws -> LibraryRenewAllResult {
        let body: [String: Any] = ["source": 1, "type": 0]
        return try await postJSON("/opac/users/renew_all", body: body, requiresAuth: true)
    }

    func fetchLoanHistory(page: Int = 1, pageSize: Int = 20) async throws -> LibraryPageData<LibraryHistoryItem> {
        let query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "pageSize", value: String(pageSize))
        ]
        return try await get("/opac/users/loan_hists", query: query, requiresAuth: true)
    }

    func searchBooks(
        keyword: String,
        field: LibrarySearchField = .all,
        page: Int = 1,
        pageSize: Int = 20
    ) async throws -> LibrarySearchResponse {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return LibrarySearchResponse(total: 0, actualTotal: 0, dataList: [])
        }
        let payload: [String: Any] = [
            "queryFieldList": [
                [
                    "logic": 0,
                    "field": field.rawValue,
                    "values": [trimmed],
                    "operator": "*"
                ]
            ],
            "filterFieldList": [],
            "page": page,
            "pageSize": pageSize,
            "sortField": "relevance",
            "sortType": "desc",
            "collapseField": "groupId",
            "indexName": "idx.opac"
        ]
        return try await postJSON("/opac/search/", body: payload, requiresAuth: false)
    }

    func fetchBookDetail(bibId: String) async throws -> LibraryBookDetail {
        let encoded = bibId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? bibId
        let data = try await requestRaw(
            method: "GET",
            path: "/opac/bibs/\(encoded)/infos",
            query: [
                URLQueryItem(name: "detail", value: "true"),
                URLQueryItem(name: "isMobile", value: "1")
            ],
            body: nil,
            requiresAuth: false
        )
        return try LibraryBookDetail.parse(bibId: bibId, data: data)
    }

    func fetchBookHoldings(bibId: String) async throws -> [LibraryHoldingItem] {
        let encoded = bibId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? bibId
        let payload: LibraryHoldingsPayload = try await get(
            "/opac/bibs/\(encoded)/holdings",
            query: [
                URLQueryItem(name: "isMobile", value: "1"),
                URLQueryItem(name: "relateStat", value: "1")
            ],
            requiresAuth: false
        )
        return payload.items
    }

    // MARK: - 网络底层

    private func get<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        requiresAuth: Bool
    ) async throws -> T {
        let data = try await requestRaw(method: "GET", path: path, query: query, body: nil, requiresAuth: requiresAuth)
        return try decodeEnvelope(data)
    }

    private func postJSON<T: Decodable>(
        _ path: String,
        body: [String: Any],
        requiresAuth: Bool
    ) async throws -> T {
        let bodyData = try JSONSerialization.data(withJSONObject: body)
        let data = try await requestRaw(method: "POST", path: path, query: [], body: bodyData, requiresAuth: requiresAuth)
        return try decodeEnvelope(data)
    }

    private func decodeEnvelope<T: Decodable>(_ data: Data) throws -> T {
        let envelope = try JSONDecoder().decode(LibraryEnvelope<T>.self, from: data)
        if envelope.code != 0 {
            throw LibraryError.serverMessage(envelope.msg ?? "请求失败（\(envelope.code)）")
        }
        guard let payload = envelope.data else {
            throw LibraryError.invalidResponse
        }
        return payload
    }

    private func requestRaw(
        method: String,
        path: String,
        query: [URLQueryItem],
        body: Data?,
        requiresAuth: Bool
    ) async throws -> Data {
        if requiresAuth {
            try await ensureSession()
        }

        let first = try await performHTTP(method: method, path: path, query: query, body: body)
        if isUnauthorized(status: first.status, data: first.data, url: first.finalURL) {
            hasVerifiedSession = false
            try await ensureSession(forceRefresh: true)
            let retry = try await performHTTP(method: method, path: path, query: query, body: body)
            if isUnauthorized(status: retry.status, data: retry.data, url: retry.finalURL) {
                throw LibraryError.sessionExpired
            }
            guard (200..<300).contains(retry.status) else {
                throw LibraryError.serverMessage("服务暂不可用（HTTP \(retry.status)）")
            }
            return retry.data
        }
        guard (200..<300).contains(first.status) else {
            throw LibraryError.serverMessage("服务暂不可用（HTTP \(first.status)）")
        }
        return first.data
    }

    private func isUnauthorized(status: Int, data: Data, url: URL?) -> Bool {
        if status == 401 || status == 403 {
            return true
        }
        if let host = url?.host, host.contains("authserver.xatu.edu.cn") {
            return true
        }
        if let prefix = String(data: data.prefix(64), encoding: .utf8),
           prefix.contains("<!DOCTYPE") || prefix.contains("<html") {
            return true
        }
        return false
    }

    private func performHTTP(
        method: String,
        path: String,
        query: [URLQueryItem],
        body: Data?
    ) async throws -> (status: Int, data: Data, finalURL: URL?) {
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        guard var components = URLComponents(string: LibraryConstants.baseAPIURL + normalized) else {
            throw LibraryError.invalidResponse
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw LibraryError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("chi", forHTTPHeaderField: "X-Hw-Lang")
        request.setValue("m", forHTTPHeaderField: "X-Hw-explorer")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await Net.session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw LibraryError.invalidResponse
        }
        return (http.statusCode, data, http.url)
    }
}
