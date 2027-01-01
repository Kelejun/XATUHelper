import Foundation

enum AppError: LocalizedError {
    case badURL
    case parseFailed
    case needCaptcha
    case sessionExpired
    case loginFailed(String)
    case reloginFailed(String)
    case emptyTimetable
    case noClassTable
    case network(String)

    var errorDescription: String? {
        switch self {
        case .badURL:
            return "地址拼装失败"
        case .parseFailed:
            return "页面结构和预期不一样，可能学校又改版了"
        case .needCaptcha:
            return "这次登录要验证码或者手机动态码，跟着弹出来的网页登一次就好"
        case .sessionExpired:
            return "登录已过期，请重新登录"
        case .loginFailed(let message):
            return message
        case .reloginFailed(let message):
            return message
        case .emptyTimetable:
            return "没解析到课程，可能是学期还没开学"
        case .noClassTable:
            return "这个账号没有班级课表"
        case .network(let message):
            return "网络错误：\(message)"
        }
    }
}

/// 记一下每次请求的 302 链，出问题能看出是在哪儿打转
final class NetRedirectTracer: NSObject, URLSessionTaskDelegate {
    static var lastHops: [String] = []

    private var buffer: [String] = []

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        buffer.append(request.url?.absoluteString ?? "")
        if buffer.count > 16 { buffer.removeFirst() }
        NetRedirectTracer.lastHops = buffer
        completionHandler(request)
    }
}

enum Net {
    private static let tracer = NetRedirectTracer()

    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config, delegate: tracer, delegateQueue: nil)
    }()

    /// 把 ATS / 超时这类系统错误连带着失败的域名一起吐出来，不然只看到一句笼统的提示
    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        let failing = ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        let host = failing?.host ?? (failing?.absoluteString ?? "")
        return host.isEmpty ? ns.localizedDescription : "\(ns.localizedDescription)（\(host)）"
    }

    static func isTransportProblem(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return false }
        return ns.code == NSURLErrorAppTransportSecurityRequiresSecureConnection
            || ns.code == NSURLErrorCannotFindHost
            || ns.code == NSURLErrorCannotConnectToHost
            || ns.code == NSURLErrorTimedOut
            || ns.code == NSURLErrorNetworkConnectionLost
    }

    static func isNetworkFailure(_ error: Error) -> Bool {
        if case AppError.network = error { return true }
        let ns = error as NSError
        guard ns.domain == NSURLErrorDomain else { return false }
        return ns.code != NSURLErrorCancelled && ns.code != NSURLErrorHTTPTooManyRedirects
    }

    /// 重定向打转时，把链子摊出来，方便判断是在 CAS 之间来回还是同一个地址死循环
    static var redirectTrail: String {
        guard !lastHops.isEmpty else { return "" }
        let tail = lastHops.suffix(6).map { hop in
            guard let url = URL(string: hop) else { return hop }
            return url.host.map { "\($0)\(url.path)" } ?? hop
        }
        return "；跳转：" + tail.joined(separator: " → ")
    }

    private static var lastHops: [String] { NetRedirectTracer.lastHops }

    static func formBody(_ pairs: [(String, String)]) -> String {
        pairs.map { pair in
            let value = pair.1.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            return "\(pair.0)=\(value)"
        }.joined(separator: "&")
    }
}

/// 金智 CAS 统一身份认证
struct CASService {
    private static let loginPage = "https://authserver.xatu.edu.cn/authserver/login"
    static let service = "http://jwgl2018.xatu.edu.cn/eams/homeExt.action"
    static let graduateService = PayService.casService

    private static let diagnosticLock = NSLock()
    private static var _lastError = ""
    private static var _diagnosticEvents: [String] = []
    private static let maxDiagnosticEvents = 60

    static var lastError: String {
        get {
            diagnosticLock.lock()
            defer { diagnosticLock.unlock() }
            return _lastError
        }
        set {
            diagnosticLock.lock()
            _lastError = newValue
            diagnosticLock.unlock()
        }
    }

    static func recordDiagnostic(_ message: String, isError: Bool = false) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let line = "[\(formatter.string(from: Date()))] \(message)"
        diagnosticLock.lock()
        _diagnosticEvents.append(line)
        if _diagnosticEvents.count > maxDiagnosticEvents {
            _diagnosticEvents.removeFirst(_diagnosticEvents.count - maxDiagnosticEvents)
        }
        if isError {
            _lastError = message
        }
        diagnosticLock.unlock()
    }

    private static let sessionCookieNames: Set<String> = [
        "CASTGC", "TGC", "JSESSIONID", "GSESSIONID", "SERVERNAME",
        "SESSION", "ROUTE", "MOD_AUTH_CAS", "HAPPYVOYAGE",
        "DATALOOK_REIMBURSEMENT_TOKEN"
    ]

    static func isPreservedDeviceCookie(_ cookie: HTTPCookie) -> Bool {
        let domain = cookie.domain.lowercased()
        guard domain.contains("authserver.xatu.edu.cn") || domain.contains(".xatu.edu.cn") else {
            return false
        }
        let name = cookie.name.uppercased()
        return name == "MULTIFACTOR_BROWSER_FINGERPRINT"
            || name.contains("FINGERPRINT")
            || name.contains("LOCALE")
    }

    private static func isCampusCookie(_ cookie: HTTPCookie) -> Bool {
        let domain = cookie.domain.lowercased()
        return domain.contains("xatu.edu.cn") || domain.contains("222.25.2.89")
    }

    private static func cookieMatchesHost(_ cookie: HTTPCookie, host: String) -> Bool {
        let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let target = host.lowercased()
        return target == domain || target.hasSuffix("." + domain)
    }

    static func clearTargetServiceSessionCookies(
        for serviceURLString: String,
        in storage: HTTPCookieStorage = .shared
    ) {
        CookieVault.sanitizePlainHTTPCookies(in: storage)
        guard let targetHost = URL(string: serviceURLString)?.host?.lowercased(), !targetHost.isEmpty else {
            return
        }
        for cookie in storage.cookies ?? []
        where cookieMatchesHost(cookie, host: targetHost)
            && !isPreservedDeviceCookie(cookie)
            && cookie.name != "semester.id"
            && sessionCookieNames.contains(cookie.name.uppercased()) {
            storage.deleteCookie(cookie)
        }
    }

    static func clearAuthSessionCookies(
        service: String,
        preserveGraduateCookies: Bool,
        in storage: HTTPCookieStorage = .shared
    ) {
        CookieVault.sanitizePlainHTTPCookies(in: storage)
        let targetHost = URL(string: service)?.host?.lowercased()
        for cookie in storage.cookies ?? [] where isCampusCookie(cookie) {
            let domain = cookie.domain.lowercased()
            if preserveGraduateCookies && (domain.contains("yjsy.xatu.edu.cn") || domain == "222.25.2.89") {
                continue
            }
            if isPreservedDeviceCookie(cookie) || cookie.name == "semester.id" {
                continue
            }
            guard sessionCookieNames.contains(cookie.name.uppercased()) else { continue }
            let isAuthCookie = cookieMatchesHost(cookie, host: "authserver.xatu.edu.cn")
            let isTargetCookie = targetHost.map { cookieMatchesHost(cookie, host: $0) } ?? false
            let isEamsCookie = !preserveGraduateCookies && cookieMatchesHost(cookie, host: "jwgl2018.xatu.edu.cn")
            if isAuthCookie || isTargetCookie || isEamsCookie {
                storage.deleteCookie(cookie)
            }
        }
    }

    static func clearAllCampusCookies(
        preserveGraduateCookies: Bool,
        preserveDeviceCookies: Bool = false,
        in storage: HTTPCookieStorage = .shared
    ) {
        for cookie in storage.cookies ?? [] where isCampusCookie(cookie) {
            let domain = cookie.domain.lowercased()
            if preserveGraduateCookies && (domain.contains("yjsy.xatu.edu.cn") || domain == "222.25.2.89") {
                continue
            }
            if preserveDeviceCookies && isPreservedDeviceCookie(cookie) {
                continue
            }
            storage.deleteCookie(cookie)
        }
    }

    static var cookieSummary: String {
        let cookies = (HTTPCookieStorage.shared.cookies ?? [])
            .filter { $0.domain.contains("xatu.edu.cn") || $0.domain.contains("222.25.2.89") }
        guard !cookies.isEmpty else { return "(无)" }
        let items = cookies.map { cookie -> String in
            let exp = cookie.expiresDate.map { ISO8601DateFormatter().string(from: $0) } ?? "session"
            return "\(cookie.domain)\(cookie.path):\(cookie.name)(exp=\(exp)\(cookie.isSecure ? ",secure" : ""))"
        }
        return items.joined(separator: ", ")
    }

    static var diagnosticDump: String {
        diagnosticLock.lock()
        let last = _lastError
        let events = _diagnosticEvents
        diagnosticLock.unlock()
        let eventText = events.isEmpty ? "(暂无事件)" : events.joined(separator: "\n")
        return """
        ===== 统一身份认证 (CAS) 诊断 =====
        最后一次错误: \(last.isEmpty ? "无" : last)
        当前校园 Cookie: \(cookieSummary)

        ----- 事件日志 -----
        \(eventText)
        """
    }

    private static func urlSummary(_ url: URL?) -> String {
        guard let url else { return "nil" }
        let host = url.host ?? "?"
        return "\(host)\(url.path)"
    }

    /// 网页兜底登录用的地址，默认和 API 登录走同一个 service
    static func loginURL(service: String = service) -> URL {
        var components = URLComponents(string: loginPage)
        components?.queryItems = [URLQueryItem(name: "service", value: service)]
        return components?.url ?? URL(string: loginPage)!
    }

    /// 只拿现有的统一认证票据换一次票，不填密码。
    /// 浏览器就是这么做的：cookie 还在，CAS 直接 302 带 ticket 回来。
    static func silentRenew(service: String = service) async throws -> Bool {
        clearTargetServiceSessionCookies(for: service)
        guard var components = URLComponents(string: loginPage) else { return false }
        components.queryItems = [URLQueryItem(name: "service", value: service)]
        guard let url = components.url else { return false }
        do {
            let (data, response) = try await Net.session.data(from: url)
            let httpStatus = (response as? HTTPURLResponse)?.statusCode ?? -1
            let host = response.url?.host ?? ""
            let html = String(data: data, encoding: .utf8) ?? ""
            let ok = !host.contains("authserver") && !html.contains("pwdEncryptSalt")
            recordDiagnostic(
                "silentRenew \(ok ? "成功" : "失败") status=\(httpStatus) landed=\(urlSummary(response.url)) hasSalt=\(html.contains("pwdEncryptSalt"))",
                isError: false
            )
            return ok
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw error
            }
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorHTTPTooManyRedirects {
                recordDiagnostic("silentRenew 异常（重定向循环）: \(Net.describe(error))\(Net.redirectTrail)", isError: false)
                return false
            }
            recordDiagnostic("silentRenew 网络异常（保留登录态）: \(Net.describe(error))\(Net.redirectTrail)", isError: false)
            throw AppError.network(Net.describe(error))
        }
    }

    /// 用学号密码登录，成功后 cookie 落在共享存储里。
    func login(
        username: String,
        password: String,
        service: String = Self.service,
        preserveGraduateCookies: Bool = false
    ) async throws {
        Self.clearAuthSessionCookies(service: service, preserveGraduateCookies: preserveGraduateCookies)
        guard var components = URLComponents(string: Self.loginPage) else { throw AppError.badURL }
        components.queryItems = [URLQueryItem(name: "service", value: service)]
        guard let url = components.url else { throw AppError.badURL }

        Self.recordDiagnostic("cas.login 开始 GET service=\(service) cookies=[\(Self.cookieSummary)]")
        let (pageData, pageResponse) = try await fetchWithRedirectRecovery(url, preserveGraduateCookies: preserveGraduateCookies)
        guard let html = String(data: pageData, encoding: .utf8) else {
            Self.recordDiagnostic("cas.login GET 响应不是 UTF-8 文本", isError: true)
            throw AppError.parseFailed
        }

        // 统一认证那边的会话还活着时会带着 ticket 直接跳回业务系统，页面上根本没有登录表单。
        // 这种其实已经登录成功、cookie 也落地了，直接返回。
        let landedHost = pageResponse.url?.host ?? ""
        let getStatus = (pageResponse as? HTTPURLResponse)?.statusCode ?? -1
        if !landedHost.contains("authserver"), !html.contains("pwdEncryptSalt") {
            Self.recordDiagnostic("cas.login GET 复用现有会话成功 status=\(getStatus) landed=\(Self.urlSummary(pageResponse.url))")
            return
        }

        // captchaSwitch 打开表示这次一定要填验证码，纯 API 过不去，直接交给网页
        if Self.captchaRequired(in: html) {
            Self.recordDiagnostic("cas.login GET 检测到 captchaSwitch 开启 status=\(getStatus) landed=\(Self.urlSummary(pageResponse.url))", isError: true)
            throw AppError.needCaptcha
        }

        guard let salt = html.firstMatch(#"id="pwdEncryptSalt"[^>]*value="([^"]*)""#),
              let execution = html.firstMatch(#"id="execution"[^>]*value="([^"]*)""#) else {
            let hasSalt = html.contains("pwdEncryptSalt")
            let hasExecution = html.contains("execution")
            Self.recordDiagnostic("cas.login GET 缺少表单字段 status=\(getStatus) landed=\(Self.urlSummary(pageResponse.url)) hasSalt=\(hasSalt) hasExecution=\(hasExecution) len=\(html.count)", isError: true)
            throw AppError.parseFailed
        }
        let lt = html.firstMatch(#"id="lt"[^>]*value="([^"]*)""#) ?? ""

        let body = Net.formBody([
            ("username", username),
            ("password", Crypto.encryptPassword(password, salt: salt)),
            ("passwordText", ""),
            ("captcha", ""),
            ("_eventId", "submit"),
            ("cllt", "userNameLogin"),
            ("dllt", "generalLogin"),
            ("lt", lt),
            ("execution", execution),
            ("rmShown", "1")
        ])

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(body.utf8)

        let (responseData, response): (Data, URLResponse)
        do {
            (responseData, response) = try await Net.session.data(for: request)
        } catch {
            Self.recordDiagnostic("cas.login POST 网络错误: \(Net.describe(error))\(Net.redirectTrail)", isError: true)
            throw AppError.network(Net.describe(error))
        }
        let postStatus = (response as? HTTPURLResponse)?.statusCode ?? -1
        let finalHost = response.url?.host ?? ""
        let finalHTML = String(data: responseData, encoding: .utf8) ?? ""

        if finalHost.contains("authserver") || finalHTML.contains("id=\"pwdEncryptSalt\"") {
            // 登录失败回到的页面本身就带验证码/动态码字样，不能只看提示文案。
            // 先看服务端是不是把验证码开关打开了——这就是"要验证码"最可靠的信号，
            // 这种情况下提示经常只写"用户名或密码错误"，照着显示会把人带沟里。
            if Self.captchaRequired(in: finalHTML) {
                Self.recordDiagnostic("cas.login POST 触发验证码 status=\(postStatus) landed=\(Self.urlSummary(response.url))", isError: true)
                throw AppError.needCaptcha
            }
            let message = errorMessage(from: finalHTML)
            if message.contains("验证码") || message.contains("动态码") {
                Self.recordDiagnostic("cas.login POST 提示需要验证码/动态码 status=\(postStatus) landed=\(Self.urlSummary(response.url)) msg=\(message)", isError: true)
                throw AppError.needCaptcha
            }
            Self.recordDiagnostic("cas.login POST 失败 status=\(postStatus) landed=\(Self.urlSummary(response.url)) msg=\(message)", isError: true)
            throw AppError.loginFailed(message)
        }
        Self.recordDiagnostic("cas.login POST 成功 status=\(postStatus) landed=\(Self.urlSummary(response.url))")
    }

    private func fetchWithRedirectRecovery(_ url: URL, preserveGraduateCookies: Bool) async throws -> (Data, URLResponse) {
        do {
            return try await Net.session.data(from: url)
        } catch let error as NSError where error.domain == NSURLErrorDomain && error.code == NSURLErrorHTTPTooManyRedirects {
            Self.recordDiagnostic("cas.login GET 触发重定向循环，清理校园 Cookie 后重试\(Net.redirectTrail)", isError: false)
            Self.clearAllCampusCookies(preserveGraduateCookies: preserveGraduateCookies, preserveDeviceCookies: false)
            return try await fetch(url)
        } catch {
            let desc = Net.describe(error)
            Self.recordDiagnostic("cas.login GET 网络错误: \(desc)\(Net.redirectTrail)", isError: true)
            throw AppError.network(desc)
        }
    }

    private func fetch(_ url: URL) async throws -> (Data, URLResponse) {
        do {
            return try await Net.session.data(from: url)
        } catch {
            let desc = Net.describe(error)
            Self.recordDiagnostic("cas.login GET 网络错误: \(desc)\(Net.redirectTrail)", isError: true)
            throw AppError.network(desc)
        }
    }

    /// 服务端的验证码开关。有的页面写 `var captchaSwitch = "1";`，
    /// 有的写 `captchaSwitch = 1;`，两种都认
    static func captchaRequired(in html: String) -> Bool {
        guard let value = html.firstMatch(#"captchaSwitch\s*=\s*['"]?([A-Za-z0-9]+)"#) else {
            return false
        }
        return value == "1" || value.lowercased() == "true"
    }

    private func errorMessage(from html: String) -> String {
        let patterns = [
            #"id="msg"[^>]*>(.*?)</"#,
            #"class="auth_error"[^>]*>(.*?)</"#,
            #"id="errorMsg"[^>]*>(.*?)</"#
        ]
        for pattern in patterns {
            if let text = html.firstMatch(pattern)?.strippingTags, !text.isEmpty {
                return text
            }
        }
        return "登录失败，账号或密码不对"
    }
}
