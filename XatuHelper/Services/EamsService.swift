import Foundation

/// 课表类型：学生课表 / 班级课表
enum TableKind: String, Codable, CaseIterable, Identifiable {
    case student = "std"
    case classGroup = "class"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .student: return "学生课表"
        case .classGroup: return "班级课表"
        }
    }
}

/// 按 URL path 隔离并串行化树维教务同接口请求最小间隔，避免撞上 ClickSpeedFilter（不同路径互不阻塞）
private actor EamsActionPacer {
    static let shared = EamsActionPacer()
    private var nextAllowedAt: [String: Date] = [:]

    func waitTurn(forPath path: String, minInterval: TimeInterval) async throws -> TimeInterval {
        guard minInterval > 0 else { return 0 }
        let key = path.lowercased()
        let now = Date()
        let scheduled = max(now, nextAllowedAt[key] ?? now)
        nextAllowedAt[key] = scheduled.addingTimeInterval(minInterval)
        let wait = max(0, scheduled.timeIntervalSince(now))
        if wait > 0 {
            try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
        return wait
    }

    func recordCompleted(forPath path: String, minInterval: TimeInterval) {
        guard minInterval > 0 else { return }
        let key = path.lowercased()
        let candidate = Date().addingTimeInterval(minInterval)
        if let existing = nextAllowedAt[key], existing > candidate { return }
        nextAllowedAt[key] = candidate
    }

    func reset() {
        nextAllowedAt.removeAll()
    }
}

/// 树维 EAMS
struct EamsService {
    /// 最近一次学期列表接口的原始响应，设置页里可以复制出来排查
    static var lastSemesterRaw = ""
    /// 最近一次课表外壳页的原始 HTML
    static var lastShellRaw = ""
    /// 最近一次首页的原始 HTML（用来读"现在是第几周"）
    static var lastHomeRaw = ""
    /// 最后一次请求失败的原因（有的话）
    static var lastError = ""
    private static let diagnosticLock = NSLock()
    private static var _diagnosticEvents: [String] = []
    private static let maxDiagnosticEvents = 120

    static func recordDiagnostic(_ message: String, isError: Bool = false) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let line = "[\(formatter.string(from: Date()))] \(message)"
        diagnosticLock.lock()
        _diagnosticEvents.append(line)
        if _diagnosticEvents.count > maxDiagnosticEvents {
            _diagnosticEvents.removeFirst(_diagnosticEvents.count - maxDiagnosticEvents)
        }
        diagnosticLock.unlock()
        if isError {
            lastError = message
        }
    }

    static var recentEventsSummary: String {
        diagnosticLock.lock()
        let events = _diagnosticEvents
        diagnosticLock.unlock()
        return events.isEmpty ? "(暂无事件)" : events.joined(separator: "\n")
    }

    static func clearDiagnosticEvents() {
        diagnosticLock.lock()
        _diagnosticEvents.removeAll()
        diagnosticLock.unlock()
    }

    static func requestSummary(method: String, url: URL) -> String {
        let path = url.path
        if let query = url.query, !query.isEmpty {
            return "\(method) \(path)?\(query)"
        }
        return "\(method) \(path)"
    }

    private static func formatElapsedMs(since started: Date) -> Int {
        max(0, Int((Date().timeIntervalSince(started) * 1000).rounded()))
    }

    static func formatWaitSeconds(_ wait: TimeInterval) -> String {
        String(format: "%.2fs", max(0, wait))
    }
    /// 最近一次课表接口的原始响应
    static var lastTableRaw = ""
    /// 最近一次考试页外壳（stdExamTable.action）的原始 HTML
    static var lastExamShellRaw = ""
    /// 最近一次考试表（stdExamTable!examTable.action）的原始 HTML
    static var lastExamRaw = ""
    /// 最近一次考试刷新逐批次请求追踪摘要
    static var lastExamBatchSummary = ""
    /// 最近一次成绩页的原始 HTML
    static var lastGradeRaw = ""
    /// 成绩页外壳（带学期控件那一层）
    static var lastGradeShellRaw = ""
    /// 最近一次培养计划（完成情况）页的原始 HTML
    static var lastPlanRaw = ""
    static var lastPlanCatalogRaw = ""

    /// 成绩页底部/顶部自带的汇总（门数、总学分、平均绩点），有就直接用页面上的，
    /// 没有才退回自己算。
    struct GradeSummary {
        var count: Int?
        var credits: Double?
        var gpa: Double?

        var isEmpty: Bool { count == nil && credits == nil && gpa == nil }
    }

    static var lastGradeSummary: GradeSummary?
    /// 汇总那一小段原文，排查数字为什么不对时用
    static var lastGradeSummaryRaw = ""

    /// URLSession 报「重定向太多」，基本都是 CAS 在登录页和业务页之间打转，
    /// 说明本校那个会话已经坏了，按登录态失效处理，让上层清 cookie 重登。
    static func isRedirectLoop(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.code == NSURLErrorHTTPTooManyRedirects
    }

    /// 设置页诊断文件导出的内容
    static var diagnosticDump: String {
        let shell = lastShellRaw.isEmpty ? "(空，外壳页没抓到)" : String(lastShellRaw.prefix(30000))
        let semesters = lastSemesterRaw.isEmpty ? "(空，学期接口没抓到)" : String(lastSemesterRaw.prefix(30000))
        let retryText = rateLimitRetryDelays
            .map { String(format: "%.1fs", Double($0) / 1_000_000_000) }
            .joined(separator: ", ")
        return """
        ===== XATune 诊断数据 =====
        时间: \(Date())
        最后一次错误: \(lastError.isEmpty ? "无" : lastError)
        节流配置: sameActionMinInterval=\(String(format: "%.2f", sameActionMinInterval))s, retryDelays=[\(retryText)]

        ===== 教务请求时间线 =====
        \(recentEventsSummary)

        \(CASService.diagnosticDump)

        ===== 课表外壳页 courseTableForStd.action =====
        \(shell)

        ===== 首页 homeExt!main.action =====
        \(lastHomeRaw.isEmpty ? "(空)" : String(lastHomeRaw.prefix(20000)))

        ===== 学期接口 dataQuery.action =====
        \(semesters)

        ===== 课表接口 courseTableForStd!courseTable.action =====
        \(lastTableRaw.isEmpty ? "(空)" : String(lastTableRaw.prefix(6000)))

        ===== 考试批次追踪 =====
        \(lastExamBatchSummary.isEmpty ? "(空)" : lastExamBatchSummary)

        ===== 考试页外壳 stdExamTable.action =====
        \(lastExamShellRaw.isEmpty ? "(空)" : String(lastExamShellRaw.prefix(10000)))

        ===== 考试表 stdExamTable!examTable.action =====
        \(lastExamRaw.isEmpty ? "(空)" : String(lastExamRaw.prefix(20000)))

        ===== 成绩外壳 teach/grade/course/person.action =====
        \(lastGradeShellRaw.isEmpty ? "(空)" : String(lastGradeShellRaw.prefix(8000)))

        ===== 成绩汇总匹配到的原文 =====
        \(lastGradeSummaryRaw.isEmpty ? "(空，没匹配到汇总)" : lastGradeSummaryRaw)

        ===== 成绩表 person!search.action =====
        \(lastGradeRaw.isEmpty ? "(空)" : String(lastGradeRaw.prefix(20000)))

        ===== 培养计划（完成情况）myPlanCompl.action =====
        \(lastPlanRaw.isEmpty ? "(空)" : String(lastPlanRaw.prefix(20000)))

        ===== 教学计划 myPlan.action =====
        \(lastPlanCatalogRaw.isEmpty ? "(空)" : String(lastPlanCatalogRaw.prefix(20000)))
        """
    }

    private let base = "http://jwgl2018.xatu.edu.cn"

    struct Shell {
        var studentTableID: String
        var classTableID: String?
        var currentSemesterID: String
        var semesterTagID: String
        /// 培养方案/项目 ID，浏览器提交课表表单时会一起带上
        var projectID: String
    }

    struct ProjectTab: Equatable {
        var name: String
        var href: String?
        var projectID: String?
        var isSelected: Bool
    }

    struct MultiProjectWrapper: Equatable {
        var tabs: [ProjectTab]
        /// 当前选中的不是首选项目（「本科」/主修）时，需先请求该 `!index.action?projectId=...` 切换服务端会话项目
        var switchHref: String?
        /// 需进一步拉取的内页 `!innerIndex.action` 地址
        var innerPath: String
        /// 若已识别出目标项目 ID，可供兜底
        var projectID: String?
    }

    /// 识别树维多培养项目（如「本科 / 微专业」）外层切换壳页。
    /// 单项目页面与已进入 `!innerIndex.action` 的内页均不含多项目 `.navmenu`，返回 `nil`。
    static func parseMultiProjectWrapper(_ html: String, modulePath: String) -> MultiProjectWrapper? {
        guard let navBlock = html.firstMatch(
            #"(?is)<div[^>]*class\s*=\s*["'][^"']*\bnavmenu\b[^"']*["'][^>]*>([\s\S]*?)</div>"#
        ) else {
            return nil
        }

        let tabs: [ProjectTab] = navBlock.regexGroups(#"(?is)<a\b([^>]*)>([\s\S]*?)</a>"#).compactMap { groups in
            guard groups.count >= 2 else { return nil }
            let attrs = groups[0]
            let name = groups[1].strippingTags
                .replacingOccurrences(of: "&nbsp;", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let isSelected = attrs.range(of: #"(?i)\bselected\b"#, options: .regularExpression) != nil
            let rawHref = attrs.firstMatch(#"(?i)\bhref\s*=\s*["']([^"']+)["']"#)?
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let href: String?
            if let rawHref, !rawHref.isEmpty,
               !rawHref.lowercased().hasPrefix("javascript:"),
               !rawHref.hasPrefix("#") {
                href = rawHref
            } else {
                href = nil
            }
            let projectID = href?.firstMatch(#"(?i)(?:projectId|project\.id)=([0-9]+)"#)
            return ProjectTab(name: name, href: href, projectID: projectID, isSelected: isSelected)
        }

        let hasProjectSwitchLink = tabs.contains { tab in
            guard let href = tab.href else { return false }
            return href.contains("projectId=") || href.contains("project.id=") || href.contains("!index.action")
        }
        guard hasProjectSwitchLink else { return nil }

        let preferredTab = tabs.first(where: { $0.name == "本科" })
            ?? tabs.first(where: { $0.name.contains("本科") })
            ?? tabs.first(where: { $0.name.contains("主修") })
        let switchHref: String?
        if let preferredTab, !preferredTab.isSelected, let href = preferredTab.href {
            switchHref = href
        } else {
            switchHref = nil
        }

        let extractedInner = html.firstMatch(
            #"["']((?:https?://[^"'\s<>()]+)?[^"'\s<>()'"]*!innerIndex\.action(?:\?[^"'\s<>()'"]*)?)["']"#
        )?
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: CharacterSet(charactersIn: "?&"))
        let switchProjectID = switchHref?.firstMatch(#"(?i)(?:projectId|project\.id)=([0-9]+)"#)
        let innerPath = (extractedInner?.isEmpty == false ? extractedInner! : nil)
            ?? innerIndexPath(for: modulePath, projectID: switchProjectID ?? preferredTab?.projectID)
        let projectID = switchProjectID
            ?? innerPath.firstMatch(#"(?i)(?:projectId|project\.id)=([0-9]+)"#)
            ?? preferredTab?.projectID

        return MultiProjectWrapper(
            tabs: tabs,
            switchHref: switchHref,
            innerPath: innerPath,
            projectID: projectID
        )
    }

    private static func innerIndexPath(for modulePath: String, projectID: String?) -> String {
        let barePath = modulePath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? modulePath
        let inner: String
        if barePath.hasSuffix("!index.action") {
            inner = String(barePath.dropLast("!index.action".count)) + "!innerIndex.action"
        } else if barePath.hasSuffix(".action") {
            inner = String(barePath.dropLast(".action".count)) + "!innerIndex.action"
        } else {
            inner = barePath
        }
        if let projectID, !projectID.isEmpty {
            return "\(inner)?projectId=\(projectID)"
        }
        return inner
    }

    private func resolveURL(_ raw: String, relativeTo baseURL: URL) -> URL? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?&"))
        guard !cleaned.isEmpty else { return nil }
        if cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") {
            return URL(string: cleaned)
        }
        if cleaned.hasPrefix("/eams/") {
            return URL(string: base + cleaned)
        }
        if cleaned.hasPrefix("/") {
            return URL(string: base + "/eams" + cleaned)
        }
        return URL(string: cleaned, relativeTo: baseURL)?.absoluteURL
    }

    private func appendingQueryItems(_ items: [URLQueryItem], to url: URL) -> URL {
        guard !items.isEmpty, var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            return url
        }
        var existing = components.queryItems ?? []
        let existingNames = Set(existing.map(\.name))
        let missing = items.filter { !existingNames.contains($0.name) }
        guard !missing.isEmpty else { return url }
        existing.append(contentsOf: missing)
        components.queryItems = existing
        return components.url ?? url
    }

    /// 同路径教务请求最小间隔（秒），与树维 ClickSpeedFilter 2–3s 冷却对齐（测试中可覆写为 0）
    static var sameActionMinInterval: TimeInterval = 3.0
    /// 教务 ClickSpeedFilter 限流重试间隔（测试中可覆写为 [0, 0]）
    static var rateLimitRetryDelays: [UInt64] = [3_100_000_000, 4_500_000_000]
    /// 考试多批次额外等待（已由 EamsActionPacer 按 sameActionMinInterval 控制，默认 0 避免重复等待）
    static var examBatchPaceDelay: UInt64 = 0

    static func resetActionPacer() async {
        await EamsActionPacer.shared.reset()
    }

    static func waitActionTurn(forPath path: String) async throws -> TimeInterval {
        try await EamsActionPacer.shared.waitTurn(forPath: path, minInterval: sameActionMinInterval)
    }

    static func recordActionCompleted(forPath path: String) async {
        await EamsActionPacer.shared.recordCompleted(forPath: path, minInterval: sameActionMinInterval)
    }

    static func isRateLimited(_ html: String) -> Bool {
        html.contains("请不要过快点击")
            || html.contains("点击过快")
            || html.contains("操作过于频繁")
    }

    static func extractActionError(_ html: String) -> String? {
        guard html.range(of: #"\bactionError\b"#, options: .regularExpression) != nil else {
            return nil
        }
        if let inner = html.firstMatch(#"(?is)class\s*=\s*["'][^"']*\bui-state-error\b[^"']*["'][^>]*>([\s\S]*?)</div>"#) {
            let text = inner.strippingTags
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        let spans = html.regexGroups(#"(?is)class\s*=\s*["'][^"']*\bactionError\b[^"']*["'][\s\S]{0,600}?<span[^>]*>([^<]+)</span>"#)
            .compactMap { $0.first?.strippingTags.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return spans.first
    }

    private func fetchHTML(url: URL, label: String) async throws -> (html: String, finalURL: URL) {
        let result = try await fetchHTMLWithStatus(url: url, label: label)
        if !(200..<300).contains(result.statusCode) {
            let msg = "\(label)返回异常状态（HTTP \(result.statusCode)）"
            EamsService.lastError = msg
            throw AppError.network("\(label)服务器返回异常状态（HTTP \(result.statusCode)）")
        }
        return (result.html, result.finalURL)
    }

    private func fetchHTMLWithStatus(
        url: URL,
        label: String,
        extraHeaders: [String: String] = [:]
    ) async throws -> (statusCode: Int, html: String, finalURL: URL) {
        let maxAttempts = Self.rateLimitRetryDelays.count + 1
        let summary = Self.requestSummary(method: "GET", url: url)
        for attempt in 0..<maxAttempts {
            let waited = attempt == 0 ? try await Self.waitActionTurn(forPath: url.path) : 0
            let started = Date()
            let data: Data
            let response: URLResponse
            do {
                if extraHeaders.isEmpty {
                    (data, response) = try await Net.session.data(from: url)
                } else {
                    var request = URLRequest(url: url)
                    for (field, value) in extraHeaders {
                        request.setValue(value, forHTTPHeaderField: field)
                    }
                    (data, response) = try await Net.session.data(for: request)
                }
            } catch {
                await Self.recordActionCompleted(forPath: url.path)
                let ms = Self.formatElapsedMs(since: started)
                let msg = "\(label)请求失败：\(Net.describe(error))\(Net.redirectTrail)"
                Self.recordDiagnostic("\(summary) [\(label)] ERROR wait=\(Self.formatWaitSeconds(waited)) \(ms)ms \(msg)", isError: true)
                if EamsService.isRedirectLoop(error) { throw AppError.sessionExpired }
                throw AppError.network(Net.describe(error))
            }
            await Self.recordActionCompleted(forPath: url.path)
            let ms = Self.formatElapsedMs(since: started)
            let finalURL = response.url ?? url
            let host = finalURL.host ?? ""
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 200
            let html = String(data: data, encoding: .utf8) ?? ""
            if host.contains("authserver") || html.contains("id=\"pwdEncryptSalt\"") {
                Self.recordDiagnostic("\(summary) [\(label)] SESSION_EXPIRED HTTP \(statusCode) -> \(host)\(finalURL.path) wait=\(Self.formatWaitSeconds(waited)) \(ms)ms")
                throw AppError.sessionExpired
            }
            if html.contains("loginExt.action") || html.contains("name=\"password\"") {
                Self.recordDiagnostic("\(summary) [\(label)] SESSION_EXPIRED loginExt.action HTTP \(statusCode) wait=\(Self.formatWaitSeconds(waited)) \(ms)ms", isError: true)
                EamsService.lastError = "\(label)回到了树维登录页"
                throw AppError.sessionExpired
            }
            if !(200..<300).contains(statusCode) {
                Self.recordDiagnostic("\(summary) [\(label)] HTTP \(statusCode) \(html.count)字符 wait=\(Self.formatWaitSeconds(waited)) \(ms)ms", isError: true)
                return (statusCode, html, finalURL)
            }
            if Self.isRateLimited(html) {
                if attempt < Self.rateLimitRetryDelays.count {
                    let delay = Self.rateLimitRetryDelays[attempt]
                    let delaySec = String(format: "%.1fs", Double(delay) / 1_000_000_000)
                    Self.recordDiagnostic("\(summary) [\(label)] RATE_LIMITED attempt=\(attempt + 1)/\(maxAttempts) retryIn=\(delaySec) wait=\(Self.formatWaitSeconds(waited)) \(ms)ms")
                    if delay > 0 { try await Task.sleep(nanoseconds: delay) }
                    continue
                }
                Self.recordDiagnostic("\(summary) [\(label)] RATE_LIMITED attempt=\(attempt + 1)/\(maxAttempts) FAILED wait=\(Self.formatWaitSeconds(waited)) \(ms)ms", isError: true)
                EamsService.lastError = "\(label)触发教务限流（请不要过快点击）"
                throw AppError.network("教务系统提示操作过快，请稍后再试")
            }
            Self.recordDiagnostic("\(summary) [\(label)] OK HTTP \(statusCode) \(html.count)字符 wait=\(Self.formatWaitSeconds(waited)) \(ms)ms")
            return (statusCode, html, finalURL)
        }
        throw AppError.network("教务系统提示操作过快，请稍后再试")
    }

    /// 若页面是「本科 / 微专业」等多项目外层壳页，自动切回首选项目（优先本科）并拉取 `!innerIndex.action` 内页。
    private func resolveMultiProjectIfNeeded(
        html: String,
        finalURL: URL,
        modulePath: String,
        query: [URLQueryItem],
        label: String
    ) async throws -> (html: String, projectID: String?) {
        guard let wrapper = Self.parseMultiProjectWrapper(html, modulePath: modulePath) else {
            return (html, nil)
        }

        var currentURL = finalURL
        var targetInnerPath = wrapper.innerPath
        var resolvedProjectID = wrapper.projectID

        // 若服务端会话当前停留在非首选项目（例如上次看的是微专业），必须先调 !index.action 切回首选项目。
        if let switchHref = wrapper.switchHref,
           let switchURL = resolveURL(switchHref, relativeTo: currentURL) {
            let switched = try await fetchHTML(url: switchURL, label: "\(label)切换项目")
            currentURL = switched.finalURL
            if let updated = Self.parseMultiProjectWrapper(switched.html, modulePath: modulePath) {
                targetInnerPath = updated.innerPath
                resolvedProjectID = updated.projectID ?? resolvedProjectID
            } else {
                return (switched.html, resolvedProjectID)
            }
        }

        guard let rawInnerURL = resolveURL(targetInnerPath, relativeTo: currentURL) else {
            throw AppError.badURL
        }
        var extraQuery = query
        if let resolvedProjectID, !resolvedProjectID.isEmpty,
           !targetInnerPath.contains("projectId="), !targetInnerPath.contains("project.id=") {
            extraQuery.insert(URLQueryItem(name: "projectId", value: resolvedProjectID), at: 0)
        }
        let innerURL = appendingQueryItems(extraQuery, to: rawInnerURL)
        let inner = try await fetchHTML(url: innerURL, label: "\(label)内页")
        return (inner.html, resolvedProjectID)
    }

    static func clearSemesterCookie() {
        for cookie in HTTPCookieStorage.shared.cookies ?? []
        where cookie.domain.contains("jwgl2018.xatu.edu.cn") && cookie.name == "semester.id" {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
    }

    static func setSemesterCookie(_ semesterID: String) {
        let trimmed = semesterID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        clearSemesterCookie()
        if let cookie = HTTPCookie(properties: [
            .domain: "jwgl2018.xatu.edu.cn",
            .path: "/eams",
            .name: "semester.id",
            .value: trimmed
        ]) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    /// 拉课表页外壳，取出学生记录 ID、班级 ID、当前学期 ID、学期控件的 tagId
    func loadShell() async throws -> Shell {
        Self.clearSemesterCookie()
        let modulePath = "/eams/courseTableForStd.action"
        guard let url = URL(string: base + modulePath) else {
            throw AppError.badURL
        }
        let initial = try await fetchHTML(url: url, label: "课表外壳页")
        EamsService.lastShellRaw = initial.html
        EamsService.lastError = ""

        let resolved = try await resolveMultiProjectIfNeeded(
            html: initial.html,
            finalURL: initial.finalURL,
            modulePath: modulePath,
            query: [],
            label: "课表外壳页"
        )
        let html = resolved.html
        EamsService.lastShellRaw = html

        // searchTable() 里两个分支：学生课表传学生记录 ID，班级课表传班级 ID，顺序固定
        let ids = html.regexGroups(#""ids"\s*,\s*"(\d+)""#).compactMap { $0.first }
        guard let studentID = ids.first else { throw AppError.parseFailed }
        let classID = ids.count > 1 ? ids[1] : nil

        guard let semester = html.firstMatch(#"semesterCalendar\(\{[^}]*value:"(\d+)"\}"#) else {
            throw AppError.parseFailed
        }
        let tagID = html.firstMatch(#"id="(semesterBar\d+Semester)""#) ?? "semesterCalendar_target"
        let fetchedProject = await fetchProjectID()
        let project = fetchedProject.isEmpty ? (resolved.projectID ?? "") : fetchedProject

        return Shell(
            studentTableID: studentID,
            classTableID: classID,
            currentSemesterID: semester,
            semesterTagID: tagID,
            projectID: project
        )
    }

    /// 培养方案/项目 ID，外壳页里是 jQuery.post 现取的，我们也照样取一次
    func fetchProjectID() async -> String {
        guard let url = URL(string: base + "/eams/dataQuery.action") else { return "" }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Net.formBody([("dataType", "projectId")]).utf8)
        let started = Date()
        do {
            let (data, response) = try await Net.session.data(for: request)
            let ms = Self.formatElapsedMs(since: started)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 200
            let text = String(data: data, encoding: .utf8) ?? ""
            Self.recordDiagnostic("POST /eams/dataQuery.action?dataType=projectId -> HTTP \(statusCode) (\(text.count)字符, \(ms)ms)")
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        } catch {
            let ms = Self.formatElapsedMs(since: started)
            Self.recordDiagnostic("POST /eams/dataQuery.action?dataType=projectId ERROR \(ms)ms \(Net.describe(error))")
            return ""
        }
    }

    /// 学年学期列表。数据源是 dataQuery.action 的 semesterCalendar。
    func fetchSemesters(tagID: String, current: String) async -> [Semester] {
        guard let url = URL(string: base + "/eams/dataQuery.action") else { return [] }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Net.formBody([
            ("tagId", tagID),
            ("dataType", "semesterCalendar"),
            ("value", current),
            ("empty", "false")
        ]).utf8)

        let started = Date()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Net.session.data(for: request)
        } catch {
            let ms = Self.formatElapsedMs(since: started)
            EamsService.lastSemesterRaw = "(请求失败：\(Net.describe(error)))"
            Self.recordDiagnostic("POST /eams/dataQuery.action?dataType=semesterCalendar ERROR \(ms)ms \(Net.describe(error))", isError: true)
            return []
        }

        let ms = Self.formatElapsedMs(since: started)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 200
        let text = String(data: data, encoding: .utf8) ?? ""
        EamsService.lastSemesterRaw = text

        guard (200..<300).contains(statusCode) else {
            Self.recordDiagnostic("POST /eams/dataQuery.action?dataType=semesterCalendar HTTP \(statusCode) (\(text.count)字符, \(ms)ms)", isError: true)
            return current.isEmpty ? [] : [Semester(id: current, name: "当前学期")]
        }

        guard !text.isEmpty, !text.contains("pwdEncryptSalt") else {
            Self.recordDiagnostic("POST /eams/dataQuery.action?dataType=semesterCalendar SESSION_EXPIRED HTTP \(statusCode) (\(text.count)字符, \(ms)ms)", isError: true)
            return []
        }

        Self.recordDiagnostic("POST /eams/dataQuery.action?dataType=semesterCalendar OK HTTP \(statusCode) (\(text.count)字符, \(ms)ms)")

        let fromJSON = EamsService.parseSemestersJSON(data)
        if !fromJSON.isEmpty { return fromJSON }

        let fromHTML = EamsService.parseSemestersHTML(text)
        if !fromHTML.isEmpty { return fromHTML }

        return current.isEmpty ? [] : [Semester(id: current, name: "当前学期")]
    }

    /// 拉指定学期、指定类型的课表
    func fetchTable(kind: TableKind, ids: String, semesterID: String,
                    projectID: String = "") async throws -> TimetableParser.Parsed {
        Self.setSemesterCookie(semesterID)
        guard let url = URL(string: base + "/eams/courseTableForStd!courseTable.action") else {
            throw AppError.badURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Net.formBody([
            ("ignoreHead", "1"),
            ("setting.kind", kind.rawValue),
            ("startWeek", ""),
            ("project.id", projectID),
            ("semester.id", semesterID),
            ("ids", ids)
        ]).utf8)

        let maxAttempts = Self.rateLimitRetryDelays.count + 1
        let summary = "POST \(url.path) kind=\(kind.rawValue) semester.id=\(semesterID)"
        var table = ""
        for attempt in 0..<maxAttempts {
            let waited = attempt == 0 ? try await Self.waitActionTurn(forPath: url.path) : 0
            let started = Date()
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await Net.session.data(for: request)
            } catch {
                await Self.recordActionCompleted(forPath: url.path)
                let ms = Self.formatElapsedMs(since: started)
                Self.recordDiagnostic("\(summary) ERROR wait=\(Self.formatWaitSeconds(waited)) \(ms)ms \(Net.describe(error))", isError: true)
                throw AppError.network(Net.describe(error))
            }
            await Self.recordActionCompleted(forPath: url.path)
            let ms = Self.formatElapsedMs(since: started)
            let finalHost = response.url?.host ?? ""
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 200
            table = String(data: data, encoding: .utf8) ?? ""
            EamsService.lastTableRaw = table

            if finalHost.contains("authserver") || table.contains("id=\"pwdEncryptSalt\"") {
                Self.recordDiagnostic("\(summary) SESSION_EXPIRED HTTP \(statusCode) -> \(finalHost) wait=\(Self.formatWaitSeconds(waited)) \(ms)ms")
                throw AppError.sessionExpired
            }
            guard (200..<300).contains(statusCode) else {
                let msg = "课表服务器返回异常状态（HTTP \(statusCode)）"
                Self.recordDiagnostic("\(summary) HTTP \(statusCode) \(table.count)字符 wait=\(Self.formatWaitSeconds(waited)) \(ms)ms", isError: true)
                EamsService.lastError = msg
                throw AppError.network(msg)
            }
            if table.contains("loginExt.action") || table.contains("name=\"password\"") {
                Self.recordDiagnostic("\(summary) SESSION_EXPIRED loginExt.action wait=\(Self.formatWaitSeconds(waited)) \(ms)ms", isError: true)
                throw AppError.sessionExpired
            }
            if Self.isRateLimited(table) {
                if attempt < Self.rateLimitRetryDelays.count {
                    let delay = Self.rateLimitRetryDelays[attempt]
                    let delaySec = String(format: "%.1fs", Double(delay) / 1_000_000_000)
                    Self.recordDiagnostic("\(summary) RATE_LIMITED attempt=\(attempt + 1)/\(maxAttempts) retryIn=\(delaySec) wait=\(Self.formatWaitSeconds(waited)) \(ms)ms")
                    if delay > 0 { try await Task.sleep(nanoseconds: delay) }
                    continue
                }
                Self.recordDiagnostic("\(summary) RATE_LIMITED attempt=\(attempt + 1)/\(maxAttempts) FAILED wait=\(Self.formatWaitSeconds(waited)) \(ms)ms", isError: true)
                EamsService.lastError = "课表接口触发教务限流（请不要过快点击）"
                throw AppError.network("教务系统提示操作过快，请稍后再试")
            }
            Self.recordDiagnostic("\(summary) OK HTTP \(statusCode) \(table.count)字符 wait=\(Self.formatWaitSeconds(waited)) \(ms)ms")
            break
        }
        guard table.range(of: #"var\s+unitCount\s*=\s*\d+"#, options: .regularExpression) != nil else {
            Self.recordDiagnostic("\(summary) PARSE_FAILED missing unitCount (\(table.count)字符)", isError: true)
            throw AppError.parseFailed
        }
        // 历史学期可能真的没课，别把"空"当成"掉登录"
        let parsed = TimetableParser.parse(table)
        return parsed
    }

    /// 从教务首页读"现在是第几周"，作为周次校准的第一手依据
    func fetchOfficialWeek() async -> Int? {
        guard let url = URL(string: base + "/eams/homeExt!main.action") else { return nil }
        let started = Date()
        guard let (data, response) = try? await Net.session.data(from: url),
              let html = String(data: data, encoding: .utf8) else {
            let ms = Self.formatElapsedMs(since: started)
            Self.recordDiagnostic("GET /eams/homeExt!main.action ERROR \(ms)ms")
            return nil
        }
        let ms = Self.formatElapsedMs(since: started)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 200
        if (response.url?.host ?? "").contains("authserver") {
            Self.recordDiagnostic("GET /eams/homeExt!main.action SESSION_EXPIRED HTTP \(statusCode) \(ms)ms")
            return nil
        }
        EamsService.lastHomeRaw = html

        let patterns = [
            #"<span>\s*([0-9]{1,2})\s*</span>\s*<i>\s*/\s*[0-9]{1,2}\s*</i>[\s\S]{0,80}?当前教学周"#,
            #"当前教学周[\s\S]{0,80}?<span>\s*([0-9]{1,2})\s*</span>"#,
            #"第\s*([0-9]{1,2})\s*周"#,
            #"currentWeek\s*[:=]\s*['"]?([0-9]{1,2})"#,
            #""week"\s*:\s*([0-9]{1,2})"#,
            #"教学周[^0-9]{0,10}([0-9]{1,2})"#
        ]
        for pattern in patterns {
            if let raw = html.firstMatch(pattern), let value = Int(raw), (1...30).contains(value) {
                Self.recordDiagnostic("GET /eams/homeExt!main.action OK HTTP \(statusCode) (\(html.count)字符, \(ms)ms) week=\(value)")
                return value
            }
        }
        Self.recordDiagnostic("GET /eams/homeExt!main.action OK HTTP \(statusCode) (\(html.count)字符, \(ms)ms) week=nil")
        return nil
    }

    struct ExamFetchResult: Equatable {
        var exams: [ExamRecord]
        var serverErrorBatches: [String]
        var hasAnySuccessfulBatch: Bool

        var hasServerError: Bool { !serverErrorBatches.isEmpty }

        var serverErrorNotice: String? {
            guard !serverErrorBatches.isEmpty else { return nil }
            let names = serverErrorBatches.filter { !$0.isEmpty }
            if names.isEmpty { return "学校服务器内部错误" }
            return "学校服务器内部错误（\(names.joined(separator: "、"))）"
        }
    }

    private enum ExamBatchFetchOutcome {
        case html(String)
        case serverInternalError(String)
    }

    static func isExamTableServerInternalError(statusCode: Int, html: String) -> Bool {
        guard statusCode == 500 else { return false }
        return html.contains("examActivity.startAt")
            || html.contains("examTable.ftl")
            || html.contains("freemarker.core.InvalidReferenceException")
            || (html.contains("出错了") && html.contains("Error happened"))
    }

    /// 拉指定学期的考试安排。
    /// 这页是两层的：stdExamTable.action 只出外壳（批次下拉 + 学期表单 + 空的 contentDiv），
    /// 真正的表格由前端 XHR 请求 stdExamTable!examTable.action?examBatch.id=<id> 填进去。
    func fetchExams(semesterID: String) async throws -> [ExamRecord] {
        try await fetchExamsResult(semesterID: semesterID).exams
    }

    func fetchExamsResult(semesterID: String) async throws -> ExamFetchResult {
        Self.setSemesterCookie(semesterID)
        let semesterQuery = semesterID.isEmpty
            ? []
            : [URLQueryItem(name: "semester.id", value: semesterID)]

        let shell: String
        do {
            shell = try await examText(
                path: "/eams/stdExamTable.action",
                query: semesterQuery,
                label: "考试页外壳"
            )
        } catch AppError.network(let message) where message.contains("HTTP 500") {
            // 冷启动或清空 semester.id Cookie 后，先预热课表会话再补设学期 Cookie 重试一次
            Self.recordDiagnostic("考试页外壳 HTTP 500，尝试预热课表会话后重试 semester.id=\(semesterID)")
            if let warmURL = URL(string: base + "/eams/courseTableForStd.action") {
                _ = try? await fetchHTML(url: warmURL, label: "考试会话预热")
            }
            Self.setSemesterCookie(semesterID)
            if Self.examBatchPaceDelay > 0 {
                try await Task.sleep(nanoseconds: Self.examBatchPaceDelay)
            }
            shell = try await examText(
                path: "/eams/stdExamTable.action",
                query: semesterQuery,
                label: "考试页外壳"
            )
        }
        EamsService.lastExamShellRaw = shell

        let plan = EamsService.examBatchPlan(from: shell)
        var traceLines: [String] = [
            "semester=\(semesterID.isEmpty ? "(空)" : semesterID) all=\(plan.allBatchID ?? "none") concrete=[\(plan.concreteBatchIDs.joined(separator: ","))]"
        ]
        var requestedExamTableCount = 0
        var lastTable = ""
        var bestExamRaw: String? = nil
        var serverErrorBatches: [String] = []
        let ajaxHeaders = [
            "X-Requested-With": "XMLHttpRequest",
            "Referer": "\(base)/eams/stdExamTable.action"
        ]

        func appendServerErrorBatch(_ label: String) {
            let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !normalized.isEmpty && !serverErrorBatches.contains(normalized) {
                serverErrorBatches.append(normalized)
            }
        }

        func fetchBatch(_ batch: String) async throws -> ExamBatchFetchOutcome {
            if requestedExamTableCount > 0 && Self.examBatchPaceDelay > 0 {
                try await Task.sleep(nanoseconds: Self.examBatchPaceDelay)
            }
            requestedExamTableCount += 1
            let query = [URLQueryItem(name: "examBatch.id", value: batch)]
            var components = URLComponents(string: base + "/eams/stdExamTable!examTable.action")
            components?.queryItems = query
            guard let url = components?.url else { throw AppError.badURL }
            let initial = try await fetchHTMLWithStatus(url: url, label: "考试表", extraHeaders: ajaxHeaders)
            if !(200..<300).contains(initial.statusCode) {
                if !initial.html.isEmpty { lastTable = initial.html }
                if Self.isExamTableServerInternalError(statusCode: initial.statusCode, html: initial.html) {
                    return .serverInternalError(initial.html)
                }
                let msg = "考试表返回异常状态（HTTP \(initial.statusCode)）"
                EamsService.lastError = msg
                throw AppError.network("考试表服务器返回异常状态（HTTP \(initial.statusCode)）")
            }
            let resolved = try await resolveMultiProjectIfNeeded(
                html: initial.html,
                finalURL: initial.finalURL,
                modulePath: "/eams/stdExamTable!examTable.action",
                query: query,
                label: "考试表"
            )
            if !resolved.html.isEmpty { lastTable = resolved.html }
            return .html(resolved.html)
        }

        // Phase 1: 明确代表「全部」的 "0" 批次（或无任何具体批次时的兜底 "0"）
        var allBatchError: Error? = nil
        var allBatchServerError = false
        if let allID = plan.allBatchID {
            let allOutcome: ExamBatchFetchOutcome?
            do {
                allOutcome = try await fetchBatch(allID)
            } catch let error as AppError {
                if case .sessionExpired = error {
                    traceLines.append("batch \(allID): sessionExpired")
                    EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
                    throw error
                }
                traceLines.append("batch \(allID): error(\(error))")
                allBatchError = error
                allOutcome = nil
            } catch is CancellationError {
                traceLines.append("batch \(allID): cancelled")
                EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
                throw CancellationError()
            } catch {
                traceLines.append("batch \(allID): error(\(error.localizedDescription))")
                allBatchError = error
                allOutcome = nil
            }
            if let allOutcome {
                switch allOutcome {
                case .serverInternalError(let html):
                    allBatchServerError = true
                    let detail = html.contains("examActivity.startAt") ? ", examActivity.startAt" : ""
                    traceLines.append("batch \(allID): serverInternalError(HTTP 500\(detail))")
                    if plan.concreteBatches.isEmpty {
                        appendServerErrorBatch("全部")
                        EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
                        EamsService.lastExamRaw = lastTable
                        return ExamFetchResult(
                            exams: [],
                            serverErrorBatches: serverErrorBatches,
                            hasAnySuccessfulBatch: false
                        )
                    }
                case .html(let table):
                    switch EamsService.parseExamsStrict(table) {
                    case .table(let parsed):
                        traceLines.append("batch \(allID): table(\(parsed.count)条, \(table.count)字符)")
                        if !parsed.isEmpty {
                            EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
                            EamsService.lastExamRaw = table
                            return ExamFetchResult(exams: parsed, serverErrorBatches: [], hasAnySuccessfulBatch: true)
                        }
                        if plan.concreteBatches.isEmpty {
                            EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
                            EamsService.lastExamRaw = lastTable
                            return ExamFetchResult(exams: [], serverErrorBatches: [], hasAnySuccessfulBatch: true)
                        }
                    case .empty:
                        traceLines.append("batch \(allID): empty(\(table.count)字符)")
                        if plan.concreteBatches.isEmpty {
                            EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
                            EamsService.lastExamRaw = lastTable
                            return ExamFetchResult(exams: [], serverErrorBatches: [], hasAnySuccessfulBatch: true)
                        }
                    case .unrecognized:
                        if let actionMsg = EamsService.extractActionError(table) {
                            traceLines.append("batch \(allID): actionError(\(actionMsg))")
                            EamsService.lastError = "考试表返回提示：\(actionMsg)"
                            allBatchError = AppError.network("教务系统提示：\(actionMsg)")
                        } else {
                            traceLines.append("batch \(allID): unrecognized(\(table.count)字符)")
                            allBatchError = AppError.parseFailed
                        }
                    }
                }
            }
            if plan.concreteBatches.isEmpty && !allBatchServerError {
                EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
                EamsService.lastExamRaw = lastTable
                throw allBatchError ?? AppError.parseFailed
            }
        }

        // Phase 2: 依次拉取全部具体批次并去重合并，避免漏掉考查课或被单个空批次吞错
        var collected: [ExamRecord] = []
        var seenKeys: Set<String> = []
        var succeededBatches = 0
        var concreteError: Error? = nil
        for batch in plan.concreteBatches {
            let outcome: ExamBatchFetchOutcome
            do {
                outcome = try await fetchBatch(batch.id)
            } catch let error as AppError {
                if case .sessionExpired = error {
                    traceLines.append("batch \(batch.id): sessionExpired")
                    EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
                    throw error
                }
                traceLines.append("batch \(batch.id): error(\(error))")
                concreteError = error
                continue
            } catch is CancellationError {
                traceLines.append("batch \(batch.id): cancelled")
                EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
                throw CancellationError()
            } catch {
                traceLines.append("batch \(batch.id): error(\(error.localizedDescription))")
                concreteError = error
                continue
            }
            switch outcome {
            case .serverInternalError(let html):
                let detail = html.contains("examActivity.startAt") ? ", examActivity.startAt" : ""
                let displayName = batch.name.isEmpty ? batch.id : batch.name
                appendServerErrorBatch(displayName)
                traceLines.append("batch \(batch.id)(\(batch.name)): serverInternalError(HTTP 500\(detail))")
            case .html(let table):
                switch EamsService.parseExamsStrict(table) {
                case .table(let parsed):
                    succeededBatches += 1
                    traceLines.append("batch \(batch.id): table(\(parsed.count)条, \(table.count)字符)")
                    if !parsed.isEmpty {
                        bestExamRaw = table
                        for var exam in parsed {
                            let key = "\(exam.code)|\(exam.course)|\(exam.time)|\(exam.room)|\(exam.seat)"
                            if seenKeys.insert(key).inserted {
                                exam.id = "\(collected.count)-\(exam.course)-\(exam.time)-\(exam.room)"
                                collected.append(exam)
                            }
                        }
                    }
                case .empty:
                    succeededBatches += 1
                    traceLines.append("batch \(batch.id): empty(\(table.count)字符)")
                case .unrecognized:
                    if let actionMsg = EamsService.extractActionError(table) {
                        traceLines.append("batch \(batch.id): actionError(\(actionMsg))")
                        EamsService.lastError = "考试表返回提示：\(actionMsg)"
                        concreteError = AppError.network("教务系统提示：\(actionMsg)")
                    } else {
                        traceLines.append("batch \(batch.id): unrecognized(\(table.count)字符)")
                        concreteError = AppError.parseFailed
                    }
                }
            }
        }

        EamsService.lastExamBatchSummary = traceLines.joined(separator: "\n")
        EamsService.lastExamRaw = bestExamRaw ?? lastTable
        if !collected.isEmpty {
            Self.recordDiagnostic("考试刷新完成 collected=\(collected.count) serverErrors=\(serverErrorBatches.count) (\(traceLines.joined(separator: "; ")))")
            return ExamFetchResult(
                exams: collected,
                serverErrorBatches: serverErrorBatches,
                hasAnySuccessfulBatch: true
            )
        }
        if concreteError == nil && (!serverErrorBatches.isEmpty || (succeededBatches == plan.concreteBatches.count && succeededBatches > 0)) {
            Self.recordDiagnostic("考试刷新完成 empty=true serverErrors=\(serverErrorBatches.count) (\(traceLines.joined(separator: "; ")))")
            return ExamFetchResult(
                exams: [],
                serverErrorBatches: serverErrorBatches,
                hasAnySuccessfulBatch: succeededBatches > 0
            )
        }
        Self.recordDiagnostic("考试刷新失败 (\(traceLines.joined(separator: "; ")))")
        throw concreteError ?? allBatchError ?? AppError.parseFailed
    }

    /// 统一的文字请求，顺便判掉登录页与多项目外层切换页
    private func examText(path: String, query: [URLQueryItem], label: String) async throws -> String {
        var components = URLComponents(string: base + path)
        if !query.isEmpty { components?.queryItems = query }
        guard let url = components?.url else { throw AppError.badURL }

        let initial = try await fetchHTML(url: url, label: label)
        let resolved = try await resolveMultiProjectIfNeeded(
            html: initial.html,
            finalURL: initial.finalURL,
            modulePath: path,
            query: query,
            label: label
        )
        return resolved.html
    }

    /// 拉培养计划完成情况：myPlanCompl.action 这张表就是「模块 / 要求学分 / 已修学分」。
    func fetchPlan() async throws -> PlanSnapshot {
        var last: PlanSnapshot = .empty
        for path in ["/eams/myPlanCompl.action", "/eams/myPlan.action"] {
            let html = try await examText(path: path, query: [], label: "培养计划")
            EamsService.lastPlanRaw = html
            let parsed = EamsService.parsePlan(html)
            if !parsed.sections.isEmpty { return parsed }
            last = parsed
        }
        return last
    }

    /// 拉「教学计划」：每门课的开课学期、学时、课程性质都在这张表里。
    /// 表头按关键词认列，认不出来就返回空，不影响计划完成情况页。
    func fetchPlanCatalog() async throws -> [PlanCourseInfo] {
        let html = try await examText(path: "/eams/myPlan.action", query: [], label: "教学计划")
        EamsService.lastPlanCatalogRaw = html
        let courses = EamsService.parsePlanCatalog(html)
        if courses.isEmpty {
            let hasTable = html.contains("planInfoTable")
            let rowCount = html.components(separatedBy: "<tr").count - 1
            let msg = "教学计划解析出 0 门课（页面 \(html.count) 字符，planInfoTable: \(hasTable)，tr: \(rowCount)）"
            Self.recordDiagnostic(msg, isError: true)
        } else {
            Self.recordDiagnostic("教学计划解析到 \(courses.count) 门课")
        }
        return courses
    }

    /// 教学计划表格解析（myPlan.action 的 planInfoTable）。
    /// 真实结构：表头两行，课程行前面会带若干 `class="group"` 的合并分类格（只有每组第一行才有），
    /// 所以不能按表头下标取列，只能先找到 `class="course"` 的课程名格，再按相对偏移取值：
    /// 课程名 +1 学分、+2 总学时、+8 开课学期、+10 是否必修；课程名前一格是课程代码。
    static func parsePlanCatalog(_ html: String) -> [PlanCourseInfo] {
        var result: [PlanCourseInfo] = []
        var seen = Set<String>()

        for rowMatch in html.regexGroups(#"(<tr[^>]*>)([\s\S]*?)</tr>"#) {
            guard rowMatch.count >= 2 else { continue }
            let cellMatches = rowMatch[1].regexGroups(#"(<td\b[^>]*>)([\s\S]*?)</td>"#)
            guard !cellMatches.isEmpty else { continue }

            var attrs: [String] = []
            var texts: [String] = []
            for cell in cellMatches {
                guard cell.count >= 2 else { attrs.append(""); texts.append(""); continue }
                attrs.append(cell[0].lowercased())
                let raw = cell[1].strippingTags
                    .replacingOccurrences(of: "&nbsp;", with: " ")
                    .replacingOccurrences(of: "&amp;", with: "&")
                texts.append(raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines))
            }

            guard let nameIndex = attrs.firstIndex(where: { $0.contains("course") && $0.contains("class") }) else { continue }

            func text(_ offset: Int) -> String {
                let i = nameIndex + offset
                guard i >= 0, i < texts.count else { return "" }
                return texts[i]
            }

            var name = text(0)
            // 课程名格子里带「序号 + 名称」，去掉前面的序号。
            if let stripped = name.firstMatch(#"^(?:\d+)\s+(.+)$"#), !stripped.isEmpty {
                name = stripped
            }
            name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name != "课程名称", !name.contains("学分小计") else { continue }

            let credit = text(1)
            let hours = text(2)
            guard credit.range(of: #"^[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil else { continue }

            var code = nameIndex > 0 ? texts[nameIndex - 1] : ""
            if code.range(of: #"^[0-9A-Za-z]+$"#, options: .regularExpression) == nil {
                code = ""
            }

            let required = text(10)
            let nature = required.contains("是") ? "必修" : (required.contains("否") ? "选修" : "")

            let key = code.isEmpty ? name : code
            guard !seen.contains(key) else { continue }
            seen.insert(key)

            result.append(PlanCourseInfo(
                code: code,
                name: name,
                nature: nature,
                credit: credit,
                hours: hours,
                term: text(8)
            ))
        }
        return result
    }

    /// 培养计划表格解析。
    /// 真实结构：上面一张 infoTable 放「要求学分/实修学分」「GPA」，下面一张 formTable：
    ///   - 模块行：<tr class="darkColumn">，第一个 td colspan=3 是标题，后面依次是要求学分、实修学分、空、缺额说明
    ///   - 课程行：8 个 td —— 序号/课程序号/课程名称/要求学分/实修学分/成绩/是否通过/备注
    /// 模块分两级：一级「一 通识教育」，二级「(一) 通识必修」；有的模块没有二级、课程直接挂在下面。
    static func parsePlan(_ html: String) -> PlanSnapshot {
        var snapshot = PlanSnapshot()

        let plain = html.strippingTags.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)

        if let name = plain.firstMatch(#"姓名:\s*(\S+)"#) { snapshot.studentName = name }
        if let major = plain.firstMatch(#"专业/专业方向:\s*([^ ]+)"#) { snapshot.major = major }
        if let gpa = plain.firstMatch(#"GPA:\s*([0-9.]+)"#) { snapshot.gpa = gpa }
        if let pair = plain.regexGroups(#"要求学分/实修学分:\s*([0-9.]+)\s*/\s*([0-9.]+)"#).first, pair.count == 2 {
            snapshot.totalRequired = Double(pair[0]) ?? 0
            snapshot.totalEarned = Double(pair[1]) ?? 0
        }

        var top: [PlanSection] = []
        var currentTop: Int?
        var currentChild: Int?
        var currentGrandchild: Int?
        var sequence = 0

        for rowMatch in html.regexGroups(#"(<tr[^>]*>)([\s\S]*?)</tr>"#) {
            guard rowMatch.count >= 2 else { continue }
            let rowTag = rowMatch[0]
            let rowHTML = rowMatch[1]
            let cells = rowHTML.regexGroups(#"<td[^>]*>([\s\S]*?)</td>"#)
                .compactMap { $0.first }
                .map { $0.strippingTags.replacingOccurrences(of: "&nbsp;", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
            guard !cells.isEmpty else { continue }

            if rowTag.contains("darkColumn") {
                var title = cells[0]
                    .replacingOccurrences(of: "&nbsp;", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                // 标题后面常跟一句「(所有子项均应满足要求)」，去掉免得挤
                if let bracket = title.firstIndex(where: { $0 == "(" || $0 == "（" }) {
                    let prefix = String(title[title.startIndex..<bracket]).trimmingCharacters(in: .whitespaces)
                    // 只有前面还有正经标题才截；像「(一) 通识必修」这种括号在开头的不动
                    if !prefix.isEmpty { title = prefix }
                }
                title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }

                let numbers = cells.dropFirst().compactMap { value -> Double? in
                    let trimmed = value.trimmingCharacters(in: .whitespaces)
                    guard trimmed.range(of: #"^[0-9]+(\.[0-9]+)?$"#, options: .regularExpression) != nil else { return nil }
                    return Double(trimmed)
                }
                let required = numbers.first ?? 0
                let earned = numbers.count > 1 ? numbers[1] : 0
                let shortfall = max(required - earned, 0)
                sequence += 1
                let section = PlanSection(
                    id: "s\(sequence)",
                    title: title,
                    required: required,
                    earned: earned,
                    shortfall: shortfall
                )

                // 三级标题各有各的写法：一级「一 通识教育」、二级「(一) 通识必修」、三级「1 英语分组」
                let isLevel2 = title.range(of: #"^[（(][一二三四五六七八九十]+[)）]"#, options: .regularExpression) != nil
                let isLevel3 = title.range(of: #"^[0-9]+[ 　]"#, options: .regularExpression) != nil

                if let index = currentTop, index < top.count,
                   let child = currentChild, child < top[index].children.count,
                   isLevel3 {
                    top[index].children[child].children.append(section)
                    currentGrandchild = top[index].children[child].children.count - 1
                } else if let index = currentTop, index < top.count, isLevel2 {
                    top[index].children.append(section)
                    currentChild = top[index].children.count - 1
                    currentGrandchild = nil
                } else {
                    top.append(section)
                    currentTop = top.count - 1
                    currentChild = nil
                    currentGrandchild = nil
                }
                continue
            }

            guard cells.count >= 7,
                  cells[0].range(of: #"^[0-9]+$"#, options: .regularExpression) != nil else { continue }

            let course = PlanCourse(
                id: "c\(sequence)-\(cells[0])",
                code: cells[1],
                name: cells[2],
                required: Double(cells[3]) ?? 0,
                earned: Double(cells[4]) ?? 0,
                score: cells[5],
                passed: cells[6].contains("是")
            )
            guard let index = currentTop, index < top.count else { continue }
            if let child = currentChild, child < top[index].children.count,
               let grandchild = currentGrandchild,
               grandchild < top[index].children[child].children.count {
                top[index].children[child].children[grandchild].courses.append(course)
            } else if let child = currentChild, child < top[index].children.count {
                top[index].children[child].courses.append(course)
            } else {
                top[index].courses.append(course)
            }
        }

        snapshot.sections = top
        if snapshot.totalRequired == 0 {
            snapshot.totalRequired = top.reduce(0) { $0 + $1.required }
            snapshot.totalEarned = top.reduce(0) { $0 + $1.earned }
        }
        return snapshot
    }

    /// 外壳页里的考试批次下拉
    static func parseExamBatches(_ html: String) -> [(id: String, name: String)] {
        guard let block = html.firstMatch(#"(?is)<select[^>]*name\s*=\s*["']examBatch\.id["'][^>]*>([\s\S]*?)</select>"#) else {
            return []
        }
        return block.regexGroups(#"(?is)<option[^>]*value\s*=\s*["']([0-9]+)["'][^>]*>([^<]*)</option>"#)
            .compactMap { groups in
                guard let id = groups.first, !id.isEmpty else { return nil }
                let name = groups.count > 1 ? groups[1].strippingTags : ""
                return (id: id, name: name)
            }
    }

    struct ExamBatchOption: Equatable {
        var id: String
        var name: String
    }

    struct ExamBatchPlan: Equatable {
        var allBatchID: String?
        var concreteBatches: [ExamBatchOption]
        var concreteBatchIDs: [String] { concreteBatches.map(\.id) }
    }

    /// 区分「全部」与占位 "..." 的 value="0" 选项：
    /// 存在具体批次（期末考试课/期末考查课/期中考试）且 "0" 文案并非「全部」时直接跳过 "0"，避免无谓 HTTP 500。
    static func examBatchPlan(from shell: String) -> ExamBatchPlan {
        guard let block = shell.firstMatch(#"(?is)<select[^>]*name\s*=\s*["']examBatch\.id["'][^>]*>([\s\S]*?)</select>"#) else {
            return ExamBatchPlan(allBatchID: "0", concreteBatches: [])
        }
        let parsed: [(id: String, name: String, selected: Bool)] = block
            .regexGroups(#"(?is)<option\b([^>]*)>([\s\S]*?)</option>"#)
            .compactMap { groups in
                guard groups.count >= 2,
                      let id = groups[0].firstMatch(#"(?i)\bvalue\s*=\s*["']([0-9]+)["']"#),
                      !id.isEmpty else {
                    return nil
                }
                let name = groups[1].strippingTags.trimmingCharacters(in: .whitespacesAndNewlines)
                let selected = groups[0].range(of: #"(?i)\bselected\b"#, options: .regularExpression) != nil
                return (id: id, name: name, selected: selected)
            }
        guard !parsed.isEmpty else {
            return ExamBatchPlan(allBatchID: "0", concreteBatches: [])
        }

        var concrete: [ExamBatchOption] = []
        func appendUnique(id: String, name: String) {
            if !concrete.contains(where: { $0.id == id }) {
                concrete.append(ExamBatchOption(id: id, name: name))
            }
        }
        for item in parsed where item.id != "0" && item.selected {
            appendUnique(id: item.id, name: item.name)
        }
        for item in parsed where item.id != "0" {
            appendUnique(id: item.id, name: item.name)
        }

        let zeroOptions = parsed.filter { $0.id == "0" }
        let zeroMeansAll = zeroOptions.contains { item in
            let lower = item.name.lowercased()
            return item.name.contains("全部") || item.name.contains("所有") || lower.contains("all")
        }
        let allBatchID: String?
        if concrete.isEmpty || zeroMeansAll {
            allBatchID = zeroOptions.isEmpty && !concrete.isEmpty ? nil : "0"
        } else {
            allBatchID = nil
        }
        return ExamBatchPlan(allBatchID: allBatchID, concreteBatches: concrete)
    }

    /// 计算请求批次顺序：仅当 "0" 明确代表「全部」或不存在具体批次时放在首位，否则只按具体批次顺序请求。
    static func orderedExamBatchIDs(from shell: String) -> [String] {
        let plan = examBatchPlan(from: shell)
        return (plan.allBatchID.map { [$0] } ?? []) + plan.concreteBatchIDs
    }

    enum ExamParseResult: Equatable {
        case table([ExamRecord])
        case empty
        case unrecognized
    }

    private static let knownEmptyExamMarkers = [
        "没有考试安排", "暂无考试", "没有查询到", "未查询到",
        "没有符合条件", "无符合条件", "暂无数据", "没有数据", "无数据"
    ]

    /// 严格解析考试表：区分「确认无考试」与「非预期异常页」，避免异常响应覆盖本地缓存
    static func parseExamsStrict(_ html: String) -> ExamParseResult {
        let rows = html.regexGroups(#"<tr[^>]*>([\s\S]*?)</tr>"#).compactMap { $0.first }
        let table = rows.map { row -> [String] in
            row.regexGroups(#"<t[dh][^>]*>([\s\S]*?)</t[dh]>"#)
                .compactMap { $0.first }
                .map { $0.strippingTags }
        }

        if let headerIndex = table.firstIndex(where: { row in
            row.contains {
                $0.contains("时间") || $0.contains("考场")
                    || $0.contains("考试日期") || $0.contains("考试地点") || $0.contains("考试安排")
            }
        }) {
            let header = table[headerIndex]
            func column(_ keywords: [String]) -> Int? {
                header.firstIndex { head in keywords.contains { head.contains($0) } }
            }

            // 表头里「课程名称」和「课程序号」都带"课程"，得分开认
            let codeColumn = header.firstIndex { $0.contains("课程序号") || $0.contains("课程号") }
            let courseColumn = header.firstIndex { $0.contains("课程名称") }
                ?? header.firstIndex { $0.contains("科目") || ($0.contains("课程") && !$0.contains("序号")) }
            let dateColumn = header.firstIndex { $0.contains("考试日期") || $0.contains("日期") }
            let clockColumn = header.firstIndex { head in
                head.contains("考试安排") || head.contains("考试时间") || (head.contains("时间") && !head.contains("日期"))
            }
            let roomColumn = header.firstIndex { head in
                !head.contains("座位") && ["考场", "教室", "地点"].contains { head.contains($0) }
            } ?? column(["考场", "教室", "地点"])
            let seatColumn = column(["座位"])
            let statusColumn = header.firstIndex { $0.contains("考试情况") || $0.contains("状态") }
            let noteColumn = column(["备注", "说明"])
            let nameColumn = header.firstIndex { $0.contains("考试名称") }
                ?? header.firstIndex { $0.contains("考试类别") || $0.contains("考试类型") }
                ?? header.indices.first { idx in
                    guard idx != courseColumn && idx != codeColumn else { return false }
                    let head = header[idx]
                    return head.contains("名称") || head == "考试"
                }

            if dateColumn != nil || clockColumn != nil || roomColumn != nil {
                var result: [ExamRecord] = []
                for (offset, row) in table[(headerIndex + 1)...].enumerated() {
                    guard row.count > 1 else { continue }
                    func cell(_ index: Int?) -> String {
                        guard let index, index < row.count else { return "" }
                        let value = row[index]
                        return (value == "-" || value == "—" || value == "--") ? "" : value
                    }

                    let datePart = cell(dateColumn)
                    let clockPart = (clockColumn != dateColumn) ? cell(clockColumn) : ""
                    var time: String
                    if !datePart.isEmpty && !clockPart.isEmpty {
                        if !ExamRecord.dateKey(in: clockPart).isEmpty {
                            time = clockPart
                        } else if datePart.contains(":") || datePart.contains("：") {
                            time = datePart
                        } else {
                            time = "\(datePart) \(clockPart)"
                        }
                    } else {
                        time = datePart.isEmpty ? clockPart : datePart
                    }
                    // 有的版本时间不单独成列，整行只有一处带日期，就在整行里找
                    if ExamRecord.dateKey(in: time).isEmpty {
                        if let located = row.first(where: { !ExamRecord.dateKey(in: $0).isEmpty }) {
                            time = located
                        }
                    }
                    // 日期和时间分两列且未命中 clockColumn 时，把钟点补上
                    if !time.isEmpty && !time.contains(":") && !time.contains("："),
                       let clock = row.first(where: { $0.range(of: #"\d{1,2}\s*[:：]\s*\d{2}"#, options: .regularExpression) != nil }),
                       clock != time {
                        time += " " + clock
                    }
                    let room = cell(roomColumn)
                    if time.isEmpty && room.isEmpty { continue }

                    let course = cell(courseColumn)
                    let name = cell(nameColumn)
                    let status = cell(statusColumn)
                    var note = cell(noteColumn)
                    if !status.isEmpty && status != "正常" && !note.contains(status) {
                        note = note.isEmpty ? status : "\(status) · \(note)"
                    }

                    result.append(
                        ExamRecord(
                            id: "\(offset)-\(course)-\(time)-\(room)",
                            course: course,
                            code: cell(codeColumn),
                            name: name == course ? "" : name,
                            time: time,
                            room: room,
                            seat: cell(seatColumn),
                            note: note
                        )
                    )
                }
                return .table(result)
            }
        }

        let plain = html.strippingTags
        if knownEmptyExamMarkers.contains(where: { plain.contains($0) })
            || (plain.contains("没有") && plain.contains("考试")) {
            return .empty
        }
        return .unrecognized
    }

    /// 「我的考试」是服务端直出的表格，按表头找列，认不出来就当没数据
    static func parseExams(_ html: String) -> [ExamRecord] {
        switch parseExamsStrict(html) {
        case .table(let records): return records
        case .empty, .unrecognized: return []
        }
    }

    /// 拉指定学期的成绩。
    /// 成绩页和考试页一样是两层：外壳 person.action 只给学期控件，
    /// 真正的表格由 bg.Go('person!search.action?semesterId=…&looked=yes') 拉进来。
    /// 外壳里的 semesterId 是教务自己的编号，可能和我们学期列表里的 id 不是一个体系，
    /// 所以先用外壳给的默认值，换学期时再用调用方传进来的 id。
    func fetchGrades(semesterID: String) async throws -> [GradeRecord] {
        Self.setSemesterCookie(semesterID)
        // 把学期带给外壳，外壳会把它的选择回显在 value:"…" 里，
        // 顺便完成一次"我们的学期编号 → 教务内部编号"的翻译
        let query = semesterID.isEmpty
            ? []
            : [URLQueryItem(name: "semester.id", value: semesterID)]
        let shell = try await examText(
            path: "/eams/teach/grade/course/person.action",
            query: query,
            label: "成绩外壳"
        )
        EamsService.lastGradeShellRaw = shell

        let resolved = shell.firstMatch(#"semesterCalendar\(\{[^}]*value:"([0-9]+)""#)
            ?? semesterID

        let html = try await examText(
            path: "/eams/teach/grade/course/person!search.action",
            query: [
                URLQueryItem(name: "semesterId", value: resolved),
                URLQueryItem(name: "projectType", value: ""),
                URLQueryItem(name: "looked", value: "yes"),
            ],
            label: "成绩表"
        )

        EamsService.lastGradeRaw = html
        EamsService.lastGradeSummary = EamsService.parseGradeSummary(html)
        return EamsService.parseGrades(html)
    }

    /// 「所有学期成绩」，对应成绩页工具栏上那个 historyCourseGrade
    func fetchAllGrades() async throws -> [GradeRecord] {
        let html = try await examText(
            path: "/eams/teach/grade/course/person!historyCourseGrade.action",
            query: [URLQueryItem(name: "projectType", value: "MAJOR")],
            label: "所有学期成绩"
        )
        EamsService.lastGradeRaw = html
        EamsService.lastGradeSummary = EamsService.parseGradeSummary(html)
        return EamsService.parseGrades(html)
    }

    /// 从成绩页抠学校自己算好的汇总数字。
    /// 优先按表格单元格找（标签格 + 数字格），找不到再退回纯文本邻近匹配。
    static func parseGradeSummary(_ html: String) -> GradeSummary {
        var summary = GradeSummary()

        func plausible(_ value: Double, in range: ClosedRange<Double>) -> Double? {
            // 4 位数基本是学年（2024-2025），不是我们要的统计值
            guard value < 1900, range.contains(value) else { return nil }
            return value
        }

        func trailingNumber(_ text: String) -> Double? {
            guard let raw = text.firstMatch(#"([0-9]+(?:\.[0-9]+)?)"#) else { return nil }
            return Double(raw)
        }

        // 1. 表格：标签格自己带数字，或者紧挨着的下一格是数字
        let rows = html.regexGroups(#"<tr[^>]*>([\s\S]*?)</tr>"#).compactMap { $0.first }
        let table = rows.map { row -> [String] in
            row.regexGroups(#"<t[dh][^>]*>([\s\S]*?)</t[dh]>"#)
                .compactMap { $0.first }
                .map { $0.strippingTags }
        }

        func cellValue(_ keywords: [String]) -> Double? {
            for row in table {
                for (index, cell) in row.enumerated() {
                    guard keywords.contains(where: { cell.contains($0) }) else { continue }
                    // 标签后面直接跟数字
                    if let value = trailingNumber(cell) { return value }
                    // 数字在下一格 / 再下一格
                    for offset in 1...2 where index + offset < row.count {
                        if let value = trailingNumber(row[index + offset]) { return value }
                    }
                }
            }
            return nil
        }

        // 2. 纯文本：标签 + 冒号/空格 + 数字
        let plain = html
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)

        func textValue(_ keywords: [String]) -> Double? {
            for keyword in keywords {
                let pattern = NSRegularExpression.escapedPattern(for: keyword)
                    + #"[:：\s]{0,4}([0-9]+(?:\.[0-9]+)?)"#
                if let raw = plain.firstMatch(pattern), let value = Double(raw) {
                    return value
                }
            }
            return nil
        }

        func lookup(_ keywords: [String], range: ClosedRange<Double>) -> Double? {
            if let value = cellValue(keywords), let ok = plausible(value, in: range) { return ok }
            if let value = textValue(keywords), let ok = plausible(value, in: range) { return ok }
            return nil
        }

        if let value = lookup(["课程门数", "门数", "课程数"], range: 1...200) {
            summary.count = Int(value)
        }
        summary.credits = lookup(["总学分", "合计学分", "学分合计", "已修学分", "已获学分", "获得学分"],
                                range: 0...500)
        summary.gpa = lookup(["平均学分绩点", "平均绩点", "平均GPA"], range: 0...6)

        EamsService.lastGradeSummaryRaw = plain.firstMatch(#".{0,40}(?:总学分|平均[学分]*绩点|门数).{0,60}"#) ?? ""

        return summary
    }

    static func parseGrades(_ html: String) -> [GradeRecord] {
        let rows = html.regexGroups(#"<tr[^>]*>([\s\S]*?)</tr>"#).compactMap { $0.first }
        guard !rows.isEmpty else { return [] }

        let table = rows.map { row -> [String] in
            row.regexGroups(#"<t[dh][^>]*>([\s\S]*?)</t[dh]>"#)
                .compactMap { $0.first }
                .map { $0.strippingTags }
        }

        // 成绩页里可能有好几张表，认那种同时有课程列和成绩列的表头
        guard let headerIndex = table.firstIndex(where: { row in
            let joined = row.joined(separator: "|")
            let hasCourse = row.contains { $0.contains("课程") || $0.contains("科目") }
            let hasScore = joined.contains("成绩") || joined.contains("绩点")
            return hasCourse && hasScore
        }) else { return [] }

        let header = table[headerIndex]
        func column(_ keywords: [String]) -> Int? {
            header.firstIndex { head in keywords.contains { head.contains($0) } }
        }

        let courseColumn = header.firstIndex { $0.contains("课程名称") } ?? column(["科目", "课程"])
        let codeColumn = header.firstIndex { $0.contains("课程序号") || $0.contains("课程号") || $0.contains("课程代码") }
        let termColumn = header.firstIndex { $0.contains("学期") || $0.contains("学年") }
        let creditColumn = column(["学分"])
        let gpaColumn = column(["绩点"])
        // 成绩列就一个「总评成绩」，其余「xx成绩」都是分项
        let scoreColumn = header.firstIndex { $0.contains("总评") }
            ?? header.firstIndex { $0.contains("最终") }

        // 分项：除总评外的「xx成绩」列，外加单独一列叫「其他」的分数
        let componentColumns: [(index: Int, name: String)] = header.enumerated().compactMap { index, head in
            guard index != scoreColumn, !head.contains("总评") else { return nil }
            guard head.contains("成绩") || head == "其他" else { return nil }
            return (index, head)
        }

        guard courseColumn != nil || scoreColumn != nil else { return [] }

        var result: [GradeRecord] = []
        var seenIDs: Set<String> = []
        for row in table[(headerIndex + 1)...] {
            guard row.count > 1 else { continue }
            func cell(_ index: Int?) -> String {
                guard let index, index < row.count else { return "" }
                let value = row[index]
                return (value == "-" || value == "—" || value == "--") ? "" : value
            }

            let course = cell(courseColumn)
            let score = cell(scoreColumn)
            if course.isEmpty && score.isEmpty { continue }

            let components = componentColumns.compactMap { item -> GradeComponent? in
                let value = cell(item.index)
                guard !value.isEmpty else { return nil }
                return GradeComponent(id: item.name, name: item.name, score: value)
            }

            let baseID = "\(cell(codeColumn))|\(cell(termColumn))|\(course)"
            var uniqueID = baseID
            var index = 2
            while seenIDs.contains(uniqueID) {
                uniqueID = "\(baseID)-\(index)"
                index += 1
            }
            seenIDs.insert(uniqueID)

            result.append(
                GradeRecord(
                    id: uniqueID,
                    course: course,
                    code: cell(codeColumn),
                    credit: cell(creditColumn),
                    score: score,
                    gpa: cell(gpaColumn),
                    term: cell(termColumn),
                    components: components
                )
            )
        }
        return result
    }

    // MARK: - 学期列表解析

    /// 响应是 JavaScript 对象字面量：{semesters:{y0:[{id,schoolYear,name},...],y1:[...]}, yearIndex:0}
    /// 有的版本还会套一层 <script> 或者前后带杂字，所以先截出花括号，再层层降级解析。
    private static func parseSemestersJSON(_ data: Data) -> [Semester] {
        var text = String(data: data, encoding: .utf8) ?? ""
        text = text.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }

        var result: [Semester] = []

        if let object = jsonObject(from: text),
           let groups = object["semesters"] as? [String: Any] {
            result = semesters(fromGroups: groups)
        }

        if result.isEmpty {
            result = semestersFromBlocks(text)
        }

        return sortedSemesters(result)
    }

    private static func semesters(fromGroups groups: [String: Any]) -> [Semester] {
        var result: [Semester] = []
        for key in groups.keys.sorted() {
            guard let items = groups[key] as? [[String: Any]] else { continue }
            for (offset, item) in items.enumerated() {
                guard let rawID = item["id"] else { continue }
                let id = "\(rawID)"
                guard !id.isEmpty, !result.contains(where: { $0.id == id }) else { continue }
                result.append(makeSemester(id: id,
                                           schoolYear: stringValue(item, keys: ["schoolYear", "school_year", "academicYear", "year"]),
                                           rawName: stringValue(item, keys: ["name", "termName", "term", "title"]),
                                           startDate: stringValue(item, keys: ["startDate", "start_date", "beginDate", "start"]),
                                           endDate: stringValue(item, keys: ["endDate", "end_date", "finishDate", "end"]),
                                           fallbackIndex: offset))
            }
        }
        return result
    }

    /// JSON 走不通时，直接扫文本里每个扁平的 {id:...,schoolYear:"...",name:"..."}
    private static func semestersFromBlocks(_ text: String) -> [Semester] {
        var result: [Semester] = []
        for groups in text.regexGroups(#"(\{[^{}]*\})"#) {
            guard let block = groups.first else { continue }
            guard let id = block.firstMatch(#"id\s*:\s*"?([0-9]+)"?"#), !id.isEmpty else { continue }
            let schoolYear = block.firstMatch(#"schoolYear\s*:\s*"([^"]*)""#) ?? ""
            let rawName = block.firstMatch(#"name\s*:\s*"([^"]*)""#) ?? ""
            guard !schoolYear.isEmpty || !rawName.isEmpty else { continue }
            guard !result.contains(where: { $0.id == id }) else { continue }
            result.append(makeSemester(id: id,
                                       schoolYear: schoolYear,
                                       rawName: rawName,
                                       startDate: block.firstMatch(#"startDate\s*:\s*"([^"]*)""#) ?? "",
                                       endDate: block.firstMatch(#"endDate\s*:\s*"([^"]*)""#) ?? "",
                                       fallbackIndex: result.count))
        }
        return result
    }

    private static func makeSemester(id: String, schoolYear: String, rawName: String,
                                     startDate: String, endDate: String, fallbackIndex: Int) -> Semester {
        let termName = normalizedTerm(rawName, fallbackIndex: fallbackIndex)
        let display = schoolYear.isEmpty ? termName : "\(schoolYear)学年\(termName)"
        return Semester(
            id: id,
            name: display,
            schoolYear: schoolYear.isEmpty ? nil : schoolYear,
            termName: termName,
            startDate: startDate.isEmpty ? nil : startDate,
            endDate: endDate.isEmpty ? nil : endDate
        )
    }

    private static func sortedSemesters(_ list: [Semester]) -> [Semester] {
        list.sorted {
            let y0 = $0.schoolYear ?? ""
            let y1 = $1.schoolYear ?? ""
            if y0 != y1 { return y0 > y1 }
            return (Int($0.id) ?? 0) > (Int($1.id) ?? 0)
        }
    }

    /// dataQuery 回来的是 JS 对象字面量，键名不带引号，还可能有尾逗号，先补成合法 JSON
    private static func jsonObject(from text: String) -> [String: Any]? {
        var body = text
        if let first = body.firstIndex(of: "{"), let last = body.lastIndex(of: "}"), first < last {
            body = String(body[first...last])
        }

        if let data = body.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }

        var normalized = body.replacingOccurrences(of: "'", with: "\"")
        normalized = normalized.replacingOccurrences(
            of: #"([{,])\s*([A-Za-z_][A-Za-z0-9_]*)\s*:"#,
            with: #"$1"$2":"#,
            options: .regularExpression
        )
        normalized = normalized.replacingOccurrences(
            of: #",\s*([}\]])"#,
            with: #"$1"#,
            options: .regularExpression
        )

        guard let data = normalized.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    private static func stringValue(_ item: [String: Any], keys: [String]) -> String {
        for key in keys {
            if let value = item[key] as? String {
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { return trimmed }
            }
            if let value = item[key] as? NSNumber {
                return value.stringValue
            }
        }
        return ""
    }

    /// 学期名字段各校不一样，可能是 "1"、""、"1学期"、"第一学期"
    private static func normalizedTerm(_ raw: String, fallbackIndex: Int) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return "\(fallbackIndex + 1)学期" }
        if trimmed.contains("学期") { return trimmed }
        return "\(trimmed)学期"
    }

    /// 最后的兜底：直接从 HTML 里抠。学期格子常写成「学期<span>1</span>」，要把 span 一起拼上
    private static func parseSemestersHTML(_ text: String) -> [Semester] {
        var result: [Semester] = []
        let pattern = #"val=['"]?([0-9]+)['"]?[^>]*>([^<]{0,20})(?:<span>\s*([^<]{1,20})\s*</span>)?"#
        for groups in text.regexGroups(pattern) {
            guard groups.count >= 2 else { continue }
            let id = groups[0]
            let head = groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let tail = groups.count >= 3 ? groups[2].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let name = normalizedTerm(head + tail, fallbackIndex: result.count)
            guard !result.contains(where: { $0.id == id }) else { continue }
            result.append(Semester(id: id, name: name))
        }
        return result
    }
}
