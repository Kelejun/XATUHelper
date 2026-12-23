import Foundation
import os

/// 树维教务（jwgl2018）空闲教室实时查询服务。
struct FreeClassroomService {
    static var lastRawHTML = ""
    static var lastError = ""
    private static let logger = Logger(subsystem: "com.xatuhelper.diagnostics", category: "FreeClassroom")

    private let base = "http://jwgl2018.xatu.edu.cn"

    func fetchOptions(semesterID: String = "") async throws -> FreeClassroomOptions {
        ensureSemesterCookie(semesterID)
        let html = try await fetchFreeActionPage(label: "空闲教室筛选选项", allowWarmRetry: true)
        return FreeClassroomParser.parseOptions(html: html)
    }

    func search(_ query: FreeClassroomQuery, semesterID: String = "") async throws -> FreeClassroomSearchResult {
        ensureSemesterCookie(semesterID)

        guard let url = URL(string: base + "/eams/classroom/apply/free!search.action") else {
            throw AppError.badURL
        }

        let dateString = query.formattedDate()
        let timeBegin: String
        let timeEnd: String
        switch query.mode {
        case .period:
            timeBegin = "\(query.clampedStartPeriod)"
            timeEnd = "\(query.clampedEndPeriod)"
        case .time:
            timeBegin = query.startTime
            timeEnd = query.endTime
        }

        var formPairs: [(String, String)] = []
        if !query.typeID.isEmpty { formPairs.append(("classroom.type.id", query.typeID)) }
        formPairs.append(("classroom.campus.id", query.campusID))
        if !query.buildingID.isEmpty { formPairs.append(("classroom.building.id", query.buildingID)) }
        if let seats = query.minSeats { formPairs.append(("seats", "\(seats)")) }
        let keyword = query.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !keyword.isEmpty { formPairs.append(("classroom.name", keyword)) }
        formPairs.append(contentsOf: [
            ("cycleTime.cycleCount", "1"),
            ("cycleTime.cycleType", "1"),
            ("cycleTime.dateBegin", dateString),
            ("cycleTime.dateEnd", dateString),
            ("roomApplyTimeType", query.mode.rawValue),
            ("timeBegin", timeBegin),
            ("timeEnd", timeEnd),
            ("pageNo", "\(max(1, query.pageNo))"),
            ("pageSize", "\(max(1, query.pageSize))")
        ])
        if !query.orderBy.isEmpty { formPairs.append(("orderBy", query.orderBy)) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue(base + "/eams/classroom/apply/free.action", forHTTPHeaderField: "Referer")
        request.httpBody = Data(Self.encodeFormBody(formPairs).utf8)

        let first = try await performRequest(request, label: "空闲教室查询")
        var html = first.html
        var statusCode = first.statusCode

        // 冷启动或重登 CAS 后尚未访问课表页时，会话缺少 semester.id Cookie（或 JSESSIONID 失效）会导致
        // free.action / free!search.action 返回 HTTP 500。先初始化课表页与空闲教室页会话再重发 POST。
        if statusCode == 500 {
            EamsService.recordDiagnostic("空闲教室查询 HTTP 500，尝试预热课表与空闲教室会话")
            try await warmCourseTableSession()
            _ = try? await fetchFreeActionPage(label: "空闲教室会话预热", allowWarmRetry: false)
            let retried = try await performRequest(request, label: "空闲教室查询重试")
            html = retried.html
            statusCode = retried.statusCode
        }

        if statusCode == 200, EamsService.isRateLimited(html) {
            FreeClassroomService.lastRawHTML = html
            let msg = "空闲教室查询触发教务限流（请不要过快点击）"
            FreeClassroomService.lastError = msg
            EamsService.recordDiagnostic(msg, isError: true)
            throw AppError.network("教务系统提示操作过快，请稍后再试")
        }

        guard (200...299).contains(statusCode) else {
            let msg = "空闲教室查询返回异常状态（HTTP \(statusCode)）"
            FreeClassroomService.lastError = msg
            throw AppError.network("HTTP \(statusCode)")
        }

        FreeClassroomService.lastError = ""
        FreeClassroomService.lastRawHTML = html
        return FreeClassroomParser.parseSearchResult(html: html)
    }

    private func fetchFreeActionPage(label: String, allowWarmRetry: Bool) async throws -> String {
        guard let url = URL(string: base + "/eams/classroom/apply/free.action") else {
            throw AppError.badURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        var response = try await performRequest(request, label: label)
        if response.statusCode == 500, allowWarmRetry {
            EamsService.recordDiagnostic("\(label) HTTP 500，尝试预热课表会话后重试")
            try await warmCourseTableSession()
            response = try await performRequest(request, label: "\(label)重试")
        }
        if response.statusCode == 200, EamsService.isRateLimited(response.html) {
            FreeClassroomService.lastRawHTML = response.html
            let msg = "\(label)触发教务限流（请不要过快点击）"
            FreeClassroomService.lastError = msg
            EamsService.recordDiagnostic(msg, isError: true)
            throw AppError.network("教务系统提示操作过快，请稍后再试")
        }
        guard (200...299).contains(response.statusCode) else {
            let msg = "\(label)返回异常状态（HTTP \(response.statusCode)）"
            FreeClassroomService.lastError = msg
            throw AppError.network("HTTP \(response.statusCode)")
        }
        FreeClassroomService.lastRawHTML = response.html
        return response.html
    }

    private func warmCourseTableSession() async throws {
        guard let url = URL(string: base + "/eams/courseTableForStd.action") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        _ = try await performRequest(request, label: "课表会话初始化")
    }

    private func ensureSemesterCookie(_ semesterID: String) {
        let trimmed = semesterID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        EamsService.setSemesterCookie(trimmed)
    }

    private func performRequest(_ request: URLRequest, label: String) async throws -> (html: String, statusCode: Int) {
        guard let requestURL = request.url else { throw AppError.badURL }
        let method = request.httpMethod ?? "GET"
        let summary = EamsService.requestSummary(method: method, url: requestURL)
        let maxAttempts = EamsService.rateLimitRetryDelays.count + 1

        for attempt in 0..<maxAttempts {
            let waited = attempt == 0 ? try await EamsService.waitActionTurn(forPath: requestURL.path) : 0
            let started = Date()
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await Net.session.data(for: request)
            } catch {
                await EamsService.recordActionCompleted(forPath: requestURL.path)
                let ms = max(0, Int((Date().timeIntervalSince(started) * 1000).rounded()))
                let msg = "\(label)请求失败：\(Net.describe(error))\(Net.redirectTrail)"
                FreeClassroomService.lastError = msg
                EamsService.recordDiagnostic("\(summary) [\(label)] ERROR wait=\(EamsService.formatWaitSeconds(waited)) \(ms)ms \(msg)", isError: true)
                if EamsService.isRedirectLoop(error) { throw AppError.sessionExpired }
                throw AppError.network(Net.describe(error))
            }
            await EamsService.recordActionCompleted(forPath: requestURL.path)
            let ms = max(0, Int((Date().timeIntervalSince(started) * 1000).rounded()))

            let finalURL = response.url ?? requestURL
            let host = finalURL.host ?? ""
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 200
            let html = String(data: data, encoding: .utf8) ?? ""

            if host.contains("authserver") || html.contains("id=\"pwdEncryptSalt\"") {
                EamsService.recordDiagnostic("\(summary) [\(label)] SESSION_EXPIRED HTTP \(statusCode) -> \(host)\(finalURL.path) wait=\(EamsService.formatWaitSeconds(waited)) \(ms)ms")
                throw AppError.sessionExpired
            }
            if html.contains("loginExt.action") || html.contains("name=\"password\"") {
                let msg = "\(label)回到了树维登录页"
                FreeClassroomService.lastError = msg
                EamsService.recordDiagnostic("\(summary) [\(label)] SESSION_EXPIRED loginExt.action HTTP \(statusCode) wait=\(EamsService.formatWaitSeconds(waited)) \(ms)ms", isError: true)
                throw AppError.sessionExpired
            }

            if !(200...299).contains(statusCode) {
                FreeClassroomService.lastRawHTML = html
                let body = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let errorSummary = Self.extractErrorSummary(html)
                let msg = "\(label)返回异常状态（HTTP \(statusCode)）"
                FreeClassroomService.lastError = msg
                EamsService.recordDiagnostic("\(summary) [\(label)] HTTP \(statusCode) \(html.count)字符 wait=\(EamsService.formatWaitSeconds(waited)) \(ms)ms", isError: true)
                Self.logger.error(
                    "[\(label, privacy: .public)] HTTP \(statusCode) \(method, privacy: .public) url=\(finalURL.absoluteString, privacy: .public) body=\(body, privacy: .public) summary=\(errorSummary, privacy: .public)"
                )
                return (html, statusCode)
            }

            if EamsService.isRateLimited(html) {
                FreeClassroomService.lastRawHTML = html
                if attempt < EamsService.rateLimitRetryDelays.count {
                    let delay = EamsService.rateLimitRetryDelays[attempt]
                    let delaySec = String(format: "%.1fs", Double(delay) / 1_000_000_000)
                    EamsService.recordDiagnostic("\(summary) [\(label)] RATE_LIMITED attempt=\(attempt + 1)/\(maxAttempts) retryIn=\(delaySec) wait=\(EamsService.formatWaitSeconds(waited)) \(ms)ms")
                    if delay > 0 { try await Task.sleep(nanoseconds: delay) }
                    continue
                }
                let msg = "\(label)触发教务限流（请不要过快点击）"
                FreeClassroomService.lastError = msg
                EamsService.recordDiagnostic("\(summary) [\(label)] RATE_LIMITED attempt=\(attempt + 1)/\(maxAttempts) FAILED wait=\(EamsService.formatWaitSeconds(waited)) \(ms)ms", isError: true)
                return (html, statusCode)
            }

            EamsService.recordDiagnostic("\(summary) [\(label)] OK HTTP \(statusCode) \(html.count)字符 wait=\(EamsService.formatWaitSeconds(waited)) \(ms)ms")
            return (html, statusCode)
        }
        return ("", 200)
    }

    private static func extractErrorSummary(_ html: String) -> String {
        if let stack = html.firstMatch(#"(?is)id\s*=\s*["']exceptionStack["'][^>]*>([\s\S]*?)</"#) {
            let clean = stack.strippingTags.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            if !clean.isEmpty { return String(clean.prefix(600)) }
        }
        if let javaEx = html.firstMatch(#"java\.lang\.[A-Za-z0-9_]+(?:Exception|Error)[^\n<]{0,200}"#) {
            return javaEx
        }
        let plain = html.strippingTags.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return String(plain.prefix(600))
    }

    /// 保持与浏览器 jQuery/beangle-ui 一致的表单编码（保留 `-`、`.`、`_`，空格编码为 `+`）。
    private static let formAllowedCharacters: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._*")
        return set
    }()

    private static func encodeFormComponent(_ value: String) -> String {
        value
            .replacingOccurrences(of: " ", with: "__XATUNE_SPACE__")
            .addingPercentEncoding(withAllowedCharacters: formAllowedCharacters)?
            .replacingOccurrences(of: "__XATUNE_SPACE__", with: "+") ?? ""
    }

    private static func encodeFormBody(_ pairs: [(String, String)]) -> String {
        pairs.map { pair in
            "\(encodeFormComponent(pair.0))=\(encodeFormComponent(pair.1))"
        }.joined(separator: "&")
    }
}
