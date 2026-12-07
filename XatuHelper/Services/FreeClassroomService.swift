import Foundation

/// 树维教务（jwgl2018）空闲教室实时查询服务。
struct FreeClassroomService {
    static var lastRawHTML = ""

    private let base = "http://jwgl2018.xatu.edu.cn"

    func fetchOptions() async throws -> FreeClassroomOptions {
        guard let url = URL(string: base + "/eams/classroom/apply/free.action") else {
            throw AppError.badURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let html = try await execute(request, label: "空闲教室筛选选项")
        let options = FreeClassroomParser.parseOptions(html: html)
        return options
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

        let formPairs: [(String, String)] = [
            ("classroom.type.id", query.typeID),
            ("classroom.campus.id", query.campusID),
            ("classroom.building.id", query.buildingID),
            ("seats", query.minSeats.map { "\($0)" } ?? ""),
            ("classroom.name", query.keyword.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("cycleTime.cycleCount", "1"),
            ("cycleTime.cycleType", "1"),
            ("cycleTime.dateBegin", dateString),
            ("cycleTime.dateEnd", dateString),
            ("roomApplyTimeType", query.mode.rawValue),
            ("timeBegin", timeBegin),
            ("timeEnd", timeEnd),
            ("pageNo", "\(max(1, query.pageNo))"),
            ("pageSize", "\(max(1, query.pageSize))"),
            ("orderBy", query.orderBy)
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue(base + "/eams/classroom/apply/free.action", forHTTPHeaderField: "Referer")
        request.httpBody = Data(Net.formBody(formPairs).utf8)

        let html = try await execute(request, label: "空闲教室查询")
        FreeClassroomService.lastRawHTML = html
        return FreeClassroomParser.parseSearchResult(html: html)
    }

    private func execute(_ request: URLRequest, label: String) async throws -> String {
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
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AppError.network("HTTP \(http.statusCode)")
        }
        return html
    }
}
