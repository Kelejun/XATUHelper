import Foundation
import os

/// 树维教务（jwgl2018）空闲教室实时查询服务。
struct FreeClassroomService {
    static var lastRawHTML = ""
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
            try await warmCourseTableSession()
            _ = try? await fetchFreeActionPage(label: "空闲教室会话预热", allowWarmRetry: false)
            try await Task.sleep(nanoseconds: 350_000_000)
            let retried = try await performRequest(request, label: "空闲教室查询重试")
            html = retried.html
            statusCode = retried.statusCode
        }

        if statusCode == 200, html.contains("请不要过快点击") {
            try await Task.sleep(nanoseconds: 800_000_000)
            let retried = try await performRequest(request, label: "空闲教室限流重试")
            html = retried.html
            statusCode = retried.statusCode
        }

        guard (200...299).contains(statusCode) else {
            throw AppError.network("HTTP \(statusCode)")
        }
        if html.contains("请不要过快点击") {
            throw AppError.network("请求过于频繁，请稍后再试")
        }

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
            try await warmCourseTableSession()
            response = try await performRequest(request, label: "\(label)重试")
        }
        guard (200...299).contains(response.statusCode) else {
            throw AppError.network("HTTP \(response.statusCode)")
        }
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
        guard !trimmed.isEmpty,
              let eamsURL = URL(string: base + "/eams/") else {
            return
        }
        let existing = HTTPCookieStorage.shared.cookies(for: eamsURL) ?? []
        if existing.contains(where: { $0.name == "semester.id" && $0.value == trimmed }) {
            return
        }
        if let cookie = HTTPCookie(properties: [
            .domain: "jwgl2018.xatu.edu.cn",
            .path: "/eams",
            .name: "semester.id",
            .value: trimmed
        ]) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    private func performRequest(_ request: URLRequest, label: String) async throws -> (html: String, statusCode: Int) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await Net.session.data(for: request)
        } catch {
            EamsService.lastError = "\(label)请求失败：\(Net.describe(error))\(Net.redirectTrail)"
            if EamsService.isRedirectLoop(error) { throw AppError.sessionExpired }
            throw AppError.network(Net.describe(error))
        }

        let finalURL = response.url ?? request.url
        let host = finalURL?.host ?? ""
        let html = String(data: data, encoding: .utf8) ?? ""

        if host.contains("authserver") || html.contains("id=\"pwdEncryptSalt\"") {
            throw AppError.sessionExpired
        }
        if html.contains("loginExt.action") || html.contains("name=\"password\"") {
            EamsService.lastError = "\(label)回到了树维登录页"
            throw AppError.sessionExpired
        }

        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 200
        if !(200...299).contains(statusCode) {
            FreeClassroomService.lastRawHTML = html
            let body = request.httpBody.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let summary = Self.extractErrorSummary(html)
            Self.logger.error(
                "[\(label, privacy: .public)] HTTP \(statusCode) \(request.httpMethod ?? "GET", privacy: .public) url=\(finalURL?.absoluteString ?? "", privacy: .public) body=\(body, privacy: .public) summary=\(summary, privacy: .public)"
            )
        }
        return (html, statusCode)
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
