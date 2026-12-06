import Foundation

enum XgYjError: LocalizedError {
    case missingCredentials
    case sessionExpired
    case serverMessage(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "请先登录西工印迹账号"
        case .sessionExpired:
            return "西工印迹登录已过期，请重新登录"
        case .serverMessage(let msg):
            return msg.isEmpty ? "请求失败，请稍后重试" : msg
        case .invalidResponse:
            return "西工印迹返回的数据格式异常"
        }
    }
}

/// 西工印迹（win.9xueqi.com）独立认证与接口客户端。
@MainActor
final class XgYjService: ObservableObject {
    static let shared = XgYjService()

    @Published private(set) var account: String?
    @Published private(set) var token: String?
    @Published private(set) var userInfo: XgYjUserInfo?

    var isConfigured: Bool {
        guard let account, !account.isEmpty else { return false }
        return Self.loadPassword(for: account) != nil || !(token ?? "").isEmpty
    }

    private let session: URLSession
    private var reloginTask: Task<String, Error>?

    private static let accountKey = "xatu.xgyj.account"
    private static let userInfoKey = "xatu.xgyj.userInfo"
    private static let tokenKeychainKey = "xgyj.__token__"

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: config)

        let savedAccount = UserDefaults.standard.string(forKey: Self.accountKey)
        self.account = savedAccount
        self.token = Keychain.loadPassword(account: Self.tokenKeychainKey)
        if let data = UserDefaults.standard.data(forKey: Self.userInfoKey),
           let info = try? JSONDecoder().decode(XgYjUserInfo.self, from: data) {
            self.userInfo = info
        }
    }

    // MARK: - 凭据与会话管理

    static func savedPassword(for account: String) -> String? {
        loadPassword(for: account)
    }

    private static func keychainAccount(for account: String) -> String {
        "xgyj.pwd.\(account)"
    }

    private static func loadPassword(for account: String) -> String? {
        Keychain.loadPassword(account: keychainAccount(for: account))
    }

    private func persistCredentials(account: String, password: String, token: String) throws {
        try Keychain.savePassword(password, account: Self.keychainAccount(for: account))
        try Keychain.savePassword(token, account: Self.tokenKeychainKey)
        UserDefaults.standard.set(account, forKey: Self.accountKey)
        self.account = account
        self.token = token
    }

    private func persistUserInfo(_ info: XgYjUserInfo) {
        self.userInfo = info
        if let data = try? JSONEncoder().encode(info) {
            UserDefaults.standard.set(data, forKey: Self.userInfoKey)
        }
    }

    func clearSession() {
        reloginTask?.cancel()
        reloginTask = nil
        if let account {
            Keychain.deletePassword(account: Self.keychainAccount(for: account))
        }
        Keychain.deletePassword(account: Self.tokenKeychainKey)
        UserDefaults.standard.removeObject(forKey: Self.accountKey)
        UserDefaults.standard.removeObject(forKey: Self.userInfoKey)
        self.account = nil
        self.token = nil
        self.userInfo = nil
    }

    func localStorageSeed() -> [String: String]? {
        guard let token, !token.isEmpty else { return nil }
        if let userInfo {
            return userInfo.localStorageSeed(token: token)
        }
        return [
            "Token": token,
            "schoolId": XgYjConstants.schoolId,
            "schoolName": XgYjConstants.schoolName,
            "schoologo": XgYjConstants.schoolLogo,
            "appWebsiteNavTitle": "第二课堂",
            "systemName": ""
        ]
    }

    // MARK: - 登录与自动保活

    func login(account: String, password: String) async throws -> XgYjUserInfo {
        let trimmedAccount = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAccount.isEmpty, !password.isEmpty else {
            throw XgYjError.missingCredentials
        }
        let newToken = try await authenticate(account: trimmedAccount, password: password)
        try persistCredentials(account: trimmedAccount, password: password, token: newToken)
        let info = try await fetchUserInfo()
        persistUserInfo(info)
        return info
    }

    func ensureLoggedIn() async throws -> String {
        if let token, !token.isEmpty {
            return token
        }
        return try await refreshToken()
    }

    private func refreshToken() async throws -> String {
        if let existing = reloginTask {
            return try await existing.value
        }
        guard let account, !account.isEmpty,
              let password = Self.loadPassword(for: account), !password.isEmpty else {
            throw XgYjError.missingCredentials
        }
        let task = Task<String, Error> { @MainActor in
            defer { self.reloginTask = nil }
            let newToken = try await self.authenticate(account: account, password: password)
            try self.persistCredentials(account: account, password: password, token: newToken)
            if self.userInfo == nil, let info = try? await self.fetchUserInfo() {
                self.persistUserInfo(info)
            }
            return newToken
        }
        reloginTask = task
        return try await task.value
    }

    private func authenticate(account: String, password: String) async throws -> String {
        let payload: [String: Any] = [
            "schoolCode": XgYjConstants.schoolId,
            "code": account,
            "password": password,
            "openId": ""
        ]
        let rawData = try await sendRaw(method: "POST", path: "/token", params: payload, authToken: nil)
        let envelope = try JSONDecoder().decode(XgYjEnvelope<XgYjTokenPayload>.self, from: rawData)
        guard envelope.code == 0, let accessToken = envelope.data?.accessToken, !accessToken.isEmpty else {
            throw XgYjError.serverMessage(envelope.msg ?? "账号或密码错误")
        }
        return accessToken
    }

    // MARK: - 业务接口

    func fetchUserInfo() async throws -> XgYjUserInfo {
        let data = try await requestData(method: "GET", path: "/student/user/my-info", params: nil)
        guard let jsonObject = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let innerObj = jsonObject["data"] else {
            throw XgYjError.invalidResponse
        }
        let innerData = try JSONSerialization.data(withJSONObject: innerObj)
        let rawJSON = String(data: innerData, encoding: .utf8) ?? ""
        var info = try JSONDecoder().decode(XgYjUserInfo.self, from: innerData)
        info.rawJSON = rawJSON
        persistUserInfo(info)
        return info
    }

    func fetchAchievement() async throws -> XgYjAchievementSummary {
        try await request(method: "GET", path: "/student/achievement/detail-app", params: nil)
    }

    func fetchTranscript(page: Int = 1, pageSize: Int = 30) async throws -> XgYjPageData<XgYjTranscriptItem> {
        try await request(
            method: "GET",
            path: "/student/user/transcript",
            params: ["pageNum": page, "pageSize": pageSize, "scoreStatus": 0]
        )
    }

    func fetchActivities(search: String = "", page: Int = 1, pageSize: Int = 10) async throws -> XgYjPageData<XgYjActivityItem> {
        try await request(
            method: "GET",
            path: "/page/activity/list",
            params: [
                "search": search,
                "pageNum": page,
                "pageSize": pageSize,
                "sortType": 1,
                "activityTime": "",
                "classifyId": 0,
                "status": "4,5,6,7",
                "level": 0,
                "organizationName": "",
                "fieldType": "activity_iseErollment",
                "keyWord": "switch"
            ]
        )
    }

    func fetchMyActivities(page: Int = 1, pageSize: Int = 20) async throws -> XgYjPageData<XgYjActivityItem> {
        try await request(
            method: "GET",
            path: "/activity/my-list",
            params: [
                "pageNum": page,
                "pageSize": pageSize,
                "applyStatus": "",
                "status": "1,3,4,5,6,7,8,9,10,11,12",
                "queryType": ""
            ]
        )
    }

    func fetchWaitSign(page: Int = 1, pageSize: Int = 30) async throws -> XgYjPageData<XgYjSignItem> {
        try await request(
            method: "GET",
            path: "/activity/my-sign-in-out-list",
            params: [
                "pageNum": page,
                "pageSize": pageSize,
                "name": ""
            ]
        )
    }

    func fetchActivityDetail(id: String) async throws -> XgYjActivityDetail {
        struct IdentityData: Decodable {
            let identity: Int?
        }
        let identityResp: IdentityData? = try? await request(
            method: "GET",
            path: "/activity/member/identity",
            params: ["activityId": id]
        )
        let path = (identityResp?.identity == 1)
            ? "/activity/detail/participant"
            : "/activity/detail/non-member"
        return try await request(method: "GET", path: path, params: ["id": id])
    }

    func enrollActivity(id: String) async throws {
        struct EmptyData: Decodable {}
        let _: EmptyData? = try await requestOptional(
            method: "POST",
            path: "/activity/enroll/person",
            params: ["id": id, "personMaterial": []]
        )
    }

    func cancelActivity(id: String, applyInfo: String = "") async throws {
        struct EmptyData: Decodable {}
        let _: EmptyData? = try await requestOptional(
            method: "POST",
            path: "/activity/enroll/cancel/person",
            params: ["id": id, "applyInfo": applyInfo]
        )
    }

    // MARK: - 底层网络请求（含 10001 自动重登）

    private func request<T: Decodable>(method: String, path: String, params: [String: Any]?) async throws -> T {
        let data = try await requestData(method: method, path: path, params: params)
        let envelope = try JSONDecoder().decode(XgYjEnvelope<T>.self, from: data)
        guard envelope.code == 0 else {
            throw XgYjError.serverMessage(envelope.msg ?? "请求失败（\(envelope.code)）")
        }
        guard let payload = envelope.data else {
            throw XgYjError.invalidResponse
        }
        return payload
    }

    private func requestOptional<T: Decodable>(method: String, path: String, params: [String: Any]?) async throws -> T? {
        let data = try await requestData(method: method, path: path, params: params)
        let envelope = try JSONDecoder().decode(XgYjEnvelope<T>.self, from: data)
        guard envelope.code == 0 else {
            throw XgYjError.serverMessage(envelope.msg ?? "操作失败（\(envelope.code)）")
        }
        return envelope.data
    }

    private func requestData(method: String, path: String, params: [String: Any]?) async throws -> Data {
        let currentToken = try await ensureLoggedIn()
        let firstData = try await sendRaw(method: method, path: path, params: params, authToken: currentToken)
        if isAuthExpired(firstData) {
            self.token = nil
            Keychain.deletePassword(account: Self.tokenKeychainKey)
            let refreshed = try await refreshToken()
            let retryData = try await sendRaw(method: method, path: path, params: params, authToken: refreshed)
            if isAuthExpired(retryData) {
                throw XgYjError.sessionExpired
            }
            return retryData
        }
        return firstData
    }

    private func isAuthExpired(_ data: Data) -> Bool {
        struct CodeOnly: Decodable { let code: Int }
        guard let decoded = try? JSONDecoder().decode(CodeOnly.self, from: data) else { return false }
        return decoded.code == 10001
    }

    private func sendRaw(method: String, path: String, params: [String: Any]?, authToken: String?) async throws -> Data {
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        guard var components = URLComponents(string: XgYjConstants.baseURL + normalizedPath) else {
            throw XgYjError.invalidResponse
        }

        let encodedParamsValue: String? = try params.map { dict in
            let jsonData = try JSONSerialization.data(withJSONObject: dict)
            guard let jsonString = String(data: jsonData, encoding: .utf8) else {
                throw XgYjError.invalidResponse
            }
            return Self.jsEncodeURI(jsonString).replacingOccurrences(of: "+", with: "%2B")
        }

        if method == "GET", let encodedParamsValue {
            components.queryItems = [URLQueryItem(name: "params", value: encodedParamsValue)]
        }

        guard let url = components.url else { throw XgYjError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        if let authToken, !authToken.isEmpty {
            request.setValue(authToken, forHTTPHeaderField: "Authorization")
        }

        if method == "POST", let encodedParamsValue {
            let bodyValue = Self.formPercentEncode(encodedParamsValue)
            request.httpBody = "params=\(bodyValue)".data(using: .utf8)
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw XgYjError.invalidResponse
        }
        if http.statusCode == 401 {
            // 统一包装成 10001 让上层走自动重登
            return Data(#"{"code":10001,"msg":"unauthorized"}"#.utf8)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw XgYjError.serverMessage("服务暂不可用（HTTP \(http.statusCode)）")
        }
        return data
    }

    /// 模拟 JS encodeURI（保留 unescaped + ;,/?:@&=+$#）
    private static func jsEncodeURI(_ string: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: ";,/?:@&=+$-_.!~*'()#")
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
    }

    private static func formPercentEncode(_ string: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return string.addingPercentEncoding(withAllowedCharacters: allowed) ?? string
    }
}
