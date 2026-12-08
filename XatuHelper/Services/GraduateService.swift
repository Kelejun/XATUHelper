import Foundation

/// 西安工业大学研究生管理信息系统（http://yjsy.xatu.edu.cn/pyxx/）网络服务。
struct GraduateService {
    static let base = "http://yjsy.xatu.edu.cn/pyxx"
    static let loginURLString = "\(base)/login.aspx"
    static let defaultURLString = "\(base)/Default.aspx"
    static let captchaBaseURLString = "\(base)/PageTemplate/NsoftPage/yzm/createyzm.aspx"

    static var lastError = ""
    static var lastTimetableRaw = ""
    static var lastGradeRaw = ""

    struct LoginSession {
        let hiddenFields: [(name: String, value: String)]
        let captchaData: Data
    }

    /// 清除研究生系统的会话 Cookie，拉取 login.aspx 隐含字段和验证码图片。
    func prepareLoginSession() async throws -> LoginSession {
        clearCookies()
        guard let loginURL = URL(string: Self.loginURLString) else { throw AppError.badURL }
        let (pageData, pageResponse) = try await fetch(loginURL, referer: nil)
        guard let html = decodeText(pageData) else { throw AppError.parseFailed }

        // 检查是否被异常跳走
        if let landed = pageResponse.url?.path.lowercased(), !landed.contains("login.aspx"), !GraduateParser.isLoginPage(html, responseURL: pageResponse.url) {
            throw AppError.parseFailed
        }

        let hidden = GraduateParser.extractHiddenInputs(from: html)
        guard !hidden.isEmpty else { throw AppError.parseFailed }

        let stamp = Int64(Date().timeIntervalSince1970 * 1000)
        guard let captchaURL = URL(string: "\(Self.captchaBaseURLString)?id=\(stamp)") else {
            throw AppError.badURL
        }
        let (captchaData, _) = try await fetch(captchaURL, referer: Self.loginURLString)
        guard !captchaData.isEmpty else { throw AppError.parseFailed }

        return LoginSession(hiddenFields: hidden, captchaData: captchaData)
    }

    /// 提交学号、密码与图形验证码登录研究生系统。
    func login(username: String, password: String, captcha: String, session: LoginSession) async throws {
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCaptcha = captcha.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanUser.isEmpty, !password.isEmpty else {
            throw AppError.loginFailed("请输入学号和密码")
        }
        guard !cleanCaptcha.isEmpty else {
            throw AppError.loginFailed("请输入验证码")
        }
        guard let loginURL = URL(string: Self.loginURLString) else { throw AppError.badURL }

        var pairs = session.hiddenFields.map { ($0.name, $0.value) }
        pairs.append(("ctl00$txtusername", cleanUser))
        pairs.append(("ctl00$txtpassword", password))
        pairs.append(("ctl00$txtyzm", cleanCaptcha))
        pairs.append(("ctl00$ImageButton1.x", "10"))
        pairs.append(("ctl00$ImageButton1.y", "10"))

        var request = URLRequest(url: loginURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.loginURLString, forHTTPHeaderField: "Referer")
        request.httpBody = Data(Self.encodeForm(pairs).utf8)

        let (data, response) = try await perform(request)
        let html = decodeText(data) ?? ""
        let landedURL = response.url

        let succeeded = (landedURL?.path.lowercased().contains("default.aspx") == true)
            || (!GraduateParser.isLoginPage(html, responseURL: landedURL)
                && (html.contains("topbanner.aspx") || html.contains("leftmenu.aspx") || html.contains("PageFrame")))

        guard succeeded else {
            let reason = GraduateParser.extractLoginError(from: html) ?? "账号、密码或验证码错误"
            Self.lastError = reason
            throw AppError.loginFailed(reason)
        }
    }

    /// 获取研究生个人课表与可选学期列表。
    func fetchTimetable(studentID: String, semesterID: String? = nil) async throws -> (
        occurrences: [CourseOccurrence],
        semesters: [Semester],
        currentSemesterID: String
    ) {
        guard let url = timetableURL(studentID: studentID) else { throw AppError.badURL }
        let (data, response) = try await fetch(url, referer: Self.defaultURLString)
        guard let initialHTML = decodeText(data) else { throw AppError.parseFailed }
        Self.lastTimetableRaw = initialHTML

        if GraduateParser.isLoginPage(initialHTML, responseURL: response.url) {
            throw AppError.sessionExpired
        }

        let form = GraduateParser.extractTimetableForm(from: initialHTML)
        let defaultSemesterID = form.selectedSemesterID

        var finalHTML = initialHTML
        if let target = semesterID,
           !target.isEmpty,
           target != defaultSemesterID,
           let semesterField = form.semesterFieldName {
            var pairs = form.hiddenFields
            pairs.append((semesterField, target))
            if let buttonName = form.queryButtonName {
                pairs.append((buttonName, form.queryButtonValue ?? "查询"))
            }
            var post = URLRequest(url: url)
            post.httpMethod = "POST"
            post.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            post.setValue(url.absoluteString, forHTTPHeaderField: "Referer")
            post.httpBody = Data(Self.encodeForm(pairs).utf8)

            let (postData, postResponse) = try await perform(post)
            guard let postHTML = decodeText(postData) else { throw AppError.parseFailed }
            Self.lastTimetableRaw = postHTML
            if GraduateParser.isLoginPage(postHTML, responseURL: postResponse.url) {
                throw AppError.sessionExpired
            }
            finalHTML = postHTML
        }

        let occurrences = GraduateParser.parseTimetable(from: finalHTML)
        let resolvedSemesters = form.semesters.isEmpty
            ? [Semester(id: defaultSemesterID.isEmpty ? "current" : defaultSemesterID, name: "当前学期")]
            : form.semesters
        let resolvedCurrentID = defaultSemesterID.isEmpty ? (resolvedSemesters.first?.id ?? "") : defaultSemesterID
        return (occurrences, resolvedSemesters, resolvedCurrentID)
    }

    /// 获取研究生成绩列表与学分汇总。
    func fetchGrades(studentID: String) async throws -> (grades: [GradeRecord], summary: EamsService.GradeSummary?) {
        guard let url = gradeURL(studentID: studentID) else { throw AppError.badURL }
        let (data, response) = try await fetch(url, referer: Self.defaultURLString)
        guard let html = decodeText(data) else { throw AppError.parseFailed }
        Self.lastGradeRaw = html

        if GraduateParser.isLoginPage(html, responseURL: response.url) {
            throw AppError.sessionExpired
        }

        return GraduateParser.parseGrades(from: html)
    }

    // MARK: - 内部工具

    func clearCookies() {
        for cookie in HTTPCookieStorage.shared.cookies ?? []
        where cookie.domain.contains("yjsy.xatu.edu.cn") || cookie.domain.contains("222.25.2.89") {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
    }

    private func timetableURL(studentID: String) -> URL? {
        var components = URLComponents(string: "\(Self.base)/pygl/kbcx_xs.aspx")
        components?.queryItems = [URLQueryItem(name: "xh", value: studentID)]
        return components?.url
    }

    private func gradeURL(studentID: String) -> URL? {
        var components = URLComponents(string: "\(Self.base)/grgl/xskccjcx.aspx")
        components?.queryItems = [URLQueryItem(name: "xh", value: studentID)]
        return components?.url
    }

    private func fetch(_ url: URL, referer: String?) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url)
        if let referer {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await Net.session.data(for: request)
        } catch {
            Self.lastError = Net.describe(error)
            throw AppError.network(Net.describe(error))
        }
    }

    private func decodeText(_ data: Data) -> String? {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        let gbk = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: gbk))
    }

    private static let formAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    static func encodeForm(_ pairs: [(String, String)]) -> String {
        pairs.map { key, value in
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? key
            let encodedValue = value.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }.joined(separator: "&")
    }
}
