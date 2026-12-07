import Foundation

/// 树维教务（jwgl2018）空闲教室实时查询服务。
struct FreeClassroomService {
    static var lastRawHTML = ""

    private let base = "http://jwgl2018.xatu.edu.cn"

    func fetchOptions() async throws -> FreeClassroomOptions {
        let html = try await fetchFreeActionPage(label: "空闲教室筛选选项")
        return FreeClassroomParser.parseOptions(html: html)
    }

    func search(_ query: FreeClassroomQuery) async throws -> FreeClassroomSearchResult {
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

        // 树维 JSESSIONID 失效时，POST 经 CAS 302 换票后会被 URLSession 转为无 Body 的 GET，
        // 导致 FreeAction.search 因缺少必填日期/周期参数返回 HTTP 500。先 GET free.action 预热会话再重发 POST。
        if statusCode == 500 {
            _ = try await fetchFreeActionPage(label: "空闲教室会话预热")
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

    private func fetchFreeActionPage(label: String) async throws -> String {
        guard let url = URL(string: base + "/eams/classroom/apply/free.action") else {
            throw AppError.badURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let response = try await performRequest(request, label: label)
        guard (200...299).contains(response.statusCode) else {
            throw AppError.network("HTTP \(response.statusCode)")
        }
        return response.html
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
        return (html, statusCode)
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
