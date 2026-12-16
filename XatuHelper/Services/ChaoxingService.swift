import Foundation

/// 学习通接口与认证相关错误。
enum ChaoxingError: LocalizedError, Equatable {
    case notLoggedIn
    case authExpired
    case httpStatus(Int)
    case invalidCourseTriple
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notLoggedIn:
            return "尚未登录学习通"
        case .authExpired:
            return "学习通登录态已失效，请重新登录"
        case .httpStatus(let code):
            return "学习通接口返回状态码 \(code)"
        case .invalidCourseTriple:
            return "课程标识不完整，无法读取任务点"
        case .network(let message):
            return message.isEmpty ? "学习通网络请求失败" : message
        }
    }
}

/// 学习通 Cookie 提取、粘贴解析与 WebView 注入辅助工具。
enum ChaoxingCookieHelper {
    private static let domainPriority: [String: Int] = [
        "mooc1-api.chaoxing.com": 6,
        "mooc1-2.chaoxing.com": 5,
        "mooc1.chaoxing.com": 4,
        ".chaoxing.com": 3,
        "chaoxing.com": 3,
        "i.chaoxing.com": 2,
        "passport2.chaoxing.com": 1
    ]

    static func isChaoxingDomain(_ domain: String) -> Bool {
        let normalized = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let bare = normalized.hasPrefix(".") ? String(normalized.dropFirst()) : normalized
        return bare == "chaoxing.com" || bare.hasSuffix(".chaoxing.com")
    }

    /// 从一组 HTTPCookie 中按域名优先级去重提取学习通 Cookie 头与 `_uid`。
    static func extractSession(from cookies: [HTTPCookie]) -> (cookieHeader: String, uid: String)? {
        var bestByName: [String: (cookie: HTTPCookie, priority: Int)] = [:]
        for cookie in cookies where isChaoxingDomain(cookie.domain) {
            if let expires = cookie.expiresDate, expires <= Date() {
                continue
            }
            let domain = cookie.domain.lowercased()
            let priority = domainPriority[domain] ?? (domain.hasPrefix(".") ? 2 : 1)
            if let existing = bestByName[cookie.name] {
                if priority > existing.priority {
                    bestByName[cookie.name] = (cookie, priority)
                }
            } else {
                bestByName[cookie.name] = (cookie, priority)
            }
        }

        guard let uidCookie = bestByName["_uid"],
              !uidCookie.cookie.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let header = bestByName.keys
            .sorted()
            .compactMap { name -> String? in
                guard let value = bestByName[name]?.cookie.value else { return nil }
                return "\(name)=\(value)"
            }
            .joined(separator: "; ")
        guard !header.isEmpty else { return nil }
        return (header, uidCookie.cookie.value)
    }

    /// 解析用户手工粘贴的 Cookie 字符串（支持 `;` / 换行分隔、`Cookie:` 前缀、引号包裹）。
    static func parsePastedCookieHeader(_ raw: String) -> (cookieHeader: String, uid: String)? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("cookie:") {
            text = String(text.dropFirst("cookie:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))

        let parts = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: CharacterSet(charactersIn: ";\n"))
        var pairs: [String: String] = [:]
        var orderedNames: [String] = []
        for rawPart in parts {
            let part = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eqIndex = part.firstIndex(of: "=") else { continue }
            let name = String(part[..<eqIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            var value = String(part[part.index(after: eqIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            guard !name.isEmpty, !value.isEmpty else { continue }
            if pairs[name] == nil {
                orderedNames.append(name)
            }
            pairs[name] = value
        }

        guard let uid = pairs["_uid"], !uid.isEmpty else { return nil }
        let normalized = orderedNames.compactMap { name in
            pairs[name].map { "\(name)=\($0)" }
        }.joined(separator: "; ")
        guard !normalized.isEmpty else { return nil }
        return (normalized, uid)
    }

    /// 从持久化的 Cookie 头中按名称提取指定键值（例如 `_uid`、`fid`）。
    static func cookieValue(named name: String, in cookieHeader: String) -> String? {
        for rawPart in cookieHeader.components(separatedBy: ";") {
            let part = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eqIndex = part.firstIndex(of: "=") else { continue }
            let key = String(part[..<eqIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard key == name else { continue }
            let val = String(part[part.index(after: eqIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !val.isEmpty { return val }
        }
        return nil
    }

    /// 把持久化 Cookie 头还原为 `.chaoxing.com` 作用域的 `HTTPCookie`，供内嵌 WebView 注入。
    static func makeHTTPCookies(from cookieHeader: String) -> [HTTPCookie] {
        let parts = cookieHeader.components(separatedBy: ";")
        var cookies: [HTTPCookie] = []
        for rawPart in parts {
            let part = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eqIndex = part.firstIndex(of: "=") else { continue }
            let name = String(part[..<eqIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(part[part.index(after: eqIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if let cookie = HTTPCookie(properties: [
                .domain: ".chaoxing.com",
                .path: "/",
                .name: name,
                .value: value
            ]) {
                cookies.append(cookie)
            }
        }
        return cookies
    }
}

/// 超星学习通接口客户端及离线 HTML/JSON 解析器。
final class ChaoxingClient: @unchecked Sendable {
    private static let desktopUserAgent =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private let cookieHeader: String
    private let session: URLSession

    init(cookieHeader: String, session: URLSession? = nil) {
        self.cookieHeader = cookieHeader
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieStorage = nil
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 30
            self.session = URLSession(configuration: config)
        }
    }

    // MARK: - 网络接口（串行调用）

    func fetchHomework() async throws -> [ChaoxingRawTask] {
        let html = try await getString(url: ChaoxingURLs.homeworkListURL, referer: "https://mooc1-api.chaoxing.com/")
        return Self.parseHomework(html: html)
    }

    func fetchExams() async throws -> [ChaoxingRawTask] {
        let html = try await getString(url: ChaoxingURLs.examListURL, referer: "https://mooc1-api.chaoxing.com/")
        return Self.parseExams(html: html)
    }

    func fetchCourses() async throws -> [ChaoxingCourseInfo] {
        let data = try await getData(url: ChaoxingURLs.courseListURL, referer: "https://mooc1-api.chaoxing.com/")
        return Self.parseCourses(jsonData: data)
    }

    func fetchPendingTaskPoints(
        courseID: Int64,
        clazzID: Int64,
        personID: Int64
    ) async throws -> (pendingTotal: Int, leaves: [ChaoxingTaskPointLeaf]) {
        guard let urlString = ChaoxingURLs.coursePage(courseID: courseID, clazzID: clazzID, personID: personID),
              let url = URL(string: urlString) else {
            throw ChaoxingError.invalidCourseTriple
        }
        let html = try await getString(url: url, referer: "https://mooc1-2.chaoxing.com/")
        return Self.parseTaskPoints(html: html)
    }

    /// 抓取单门课程「任务」页内的分组任务（activeType=35）与主题讨论（activeType=5），并按需核对真实提交状态与跳转链接。
    func fetchCourseActivities(
        courseID: Int64,
        clazzID: Int64,
        personID: Int64,
        courseName: String,
        fid: String,
        uid: String?
    ) async throws -> [ChaoxingRawActivity] {
        guard let listURL = ChaoxingURLs.activeList(courseID: courseID, clazzID: clazzID, fid: fid) else {
            return []
        }
        let data = try await getData(url: listURL, referer: "https://mobilelearn.chaoxing.com/")
        var activities = Self.parseCourseActivities(
            jsonData: data,
            courseID: courseID,
            clazzID: clazzID,
            courseName: courseName,
            fid: fid,
            personID: personID
        )

        for idx in activities.indices where activities[idx].status == .notStarted {
            try Task.checkCancellation()
            switch activities[idx].kind {
            case .groupTask:
                guard let uid, !uid.isEmpty,
                      let infoURL = ChaoxingURLs.groupTaskMyInfo(activeID: activities[idx].activeID, puid: uid) else {
                    continue
                }
                do {
                    let infoData = try await getData(url: infoURL, referer: "https://mobilelearn.chaoxing.com/")
                    let check = Self.parseGroupTaskSubmissionStatus(jsonData: infoData)
                    if check.submitted {
                        activities[idx].status = .completed
                        activities[idx].rawStatus = check.isMarked ? "分组任务 · 已批阅" : "分组任务 · 已提交"
                    }
                } catch ChaoxingError.authExpired {
                    throw ChaoxingError.authExpired
                } catch {
                    // 单条分组详情失败时保留“未提交”兜底，不中断课程同步
                }

            case .topicDiscuss:
                guard let topicURL = ChaoxingURLs.topicDiscussInfo(activeID: activities[idx].activeID) else {
                    continue
                }
                do {
                    let topicData = try await getData(url: topicURL, referer: "https://mobilelearn.chaoxing.com/")
                    if let resolvedURL = Self.parseTopicDiscussURL(jsonData: topicData, personID: personID) {
                        activities[idx].sourceURL = resolvedURL
                    }
                } catch ChaoxingError.authExpired {
                    throw ChaoxingError.authExpired
                } catch {
                    // 主题讨论跳转信息失败时保留课程任务列表兜底链接
                }
            }
        }

        return activities
    }

    /// 探测当前 Cookie 是否真实有效（请求课程列表 JSON 并检查 `channelList`）。
    func verifySession() async throws -> Bool {
        let data = try await getData(url: ChaoxingURLs.courseListURL, referer: "https://mooc1-api.chaoxing.com/")
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["channelList"] is [Any] else {
            return false
        }
        return true
    }

    private func getString(url: URL, referer: String) async throws -> String {
        let data = try await getData(url: url, referer: referer)
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        return String(decoding: data, as: UTF8.self)
    }

    private func getData(url: URL, referer: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw ChaoxingError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw ChaoxingError.network("无效的服务器响应")
        }

        if let finalURL = http.url?.absoluteString,
           finalURL.contains("passport2.chaoxing.com/login") {
            throw ChaoxingError.authExpired
        }

        let previewText = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        if previewText.contains("<title>登录</title>") || previewText.contains("passport2.chaoxing.com/login") {
            throw ChaoxingError.authExpired
        }

        guard (200..<300).contains(http.statusCode) else {
            throw ChaoxingError.httpStatus(http.statusCode)
        }

        return data
    }

    // MARK: - 离线 HTML / JSON 解析

    private static let homeworkLiRegex = try! NSRegularExpression(
        pattern: #"<li[^>]*data="(https://mooc1-api\.chaoxing\.com/mooc-ans/android/mtaskmsgspecial[^"]*)"[^>]*>"#
    )
    private static let homeworkAriaRegex = try! NSRegularExpression(
        pattern: #"aria-label="作业名称(.+?)作业状态(.+?)所属课程(.+?)(?:剩余时间(.+?))?""#
    )
    private static let examBlockRegex = try! NSRegularExpression(
        pattern: #"<li[^>]*data="(/exam-ans/exam/phone/task-exam\?[^"]*)"[\s\S]{0,800}?aria-label='考试名称：(.+?);\s*考试状态：(.+?);\s*(?:剩余时间：(.+?))?\s*'"#
    )
    private static let levelFirstRegex = try! NSRegularExpression(pattern: #"class="levelfirst[^"]*""#)
    private static let levelTwoRegex = try! NSRegularExpression(pattern: #"class="leveltwo[^"]*""#)
    private static let levelThreeRegex = try! NSRegularExpression(pattern: #"class="levelthree[^"]*""#)
    private static let articleNameRegex = try! NSRegularExpression(pattern: #"<span class="articlename"[^>]*title="([^"]*)""#)
    private static let chapterNumberRegex = try! NSRegularExpression(pattern: #"<span class="chapterNumber">\s*([^<]*?)\s*</span>"#)
    private static let jobCountRegex = try! NSRegularExpression(pattern: #"<input type="hidden" value="(\d+)" class="knowledgeJobCount""#)
    private static let daysRegex = try! NSRegularExpression(pattern: #"(\d+)天"#)
    private static let hoursRegex = try! NSRegularExpression(pattern: #"(\d+)小时"#)
    private static let minutesRegex = try! NSRegularExpression(pattern: #"(\d+)分钟"#)

    /// 解析 `/work/stu-work` 返回的服务端渲染 HTML。
    static func parseHomework(html: String) -> [ChaoxingRawTask] {
        let nsHTML = html as NSString
        let fullRange = NSRange(location: 0, length: nsHTML.length)
        let matches = homeworkLiRegex.matches(in: html, range: fullRange)
        var results: [ChaoxingRawTask] = []

        for match in matches {
            let rawURL = decodeHTMLEntities(nsHTML.substring(with: match.range(at: 1)))
            let taskRefID = queryInt64(url: rawURL, key: "taskrefId")
            let courseID = queryInt64(url: rawURL, key: "courseId")
            guard taskRefID > 0 else { continue }

            let start = match.range.location
            let remainingLength = nsHTML.length - start
            let searchRange = NSRange(location: start, length: min(remainingLength, 2500))
            let endLiRange = nsHTML.range(of: "</li>", options: [], range: searchRange)
            let sliceLength = endLiRange.location != NSNotFound
                ? min(2500, (endLiRange.location - start) + endLiRange.length)
                : min(2500, remainingLength)
            let slice = nsHTML.substring(with: NSRange(location: start, length: sliceLength))
            let sliceNS = slice as NSString

            guard let ariaMatch = homeworkAriaRegex.firstMatch(
                in: slice,
                range: NSRange(location: 0, length: sliceNS.length)
            ) else { continue }

            let title = decodeHTMLEntities(sliceNS.substring(with: ariaMatch.range(at: 1)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rawStatus = decodeHTMLEntities(sliceNS.substring(with: ariaMatch.range(at: 2)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rawCourse = decodeHTMLEntities(sliceNS.substring(with: ariaMatch.range(at: 3)))
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "《》")))
            let remainingText: String? = ariaMatch.range(at: 4).location != NSNotFound
                ? decodeHTMLEntities(sliceNS.substring(with: ariaMatch.range(at: 4)))
                : nil

            results.append(ChaoxingRawTask(
                taskRefID: taskRefID,
                courseID: courseID,
                title: title,
                courseName: rawCourse,
                rawStatus: rawStatus,
                status: ChaoxingTaskStatus.parse(rawStatus),
                remainingSeconds: parseRemaining(remainingText),
                sourceURL: rawURL,
                isExam: false
            ))
        }
        return results
    }

    /// 解析 `/exam-ans/exam/phone/examcode` 返回的服务端渲染 HTML。
    static func parseExams(html: String) -> [ChaoxingRawTask] {
        let nsHTML = html as NSString
        let matches = examBlockRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        var results: [ChaoxingRawTask] = []

        for match in matches {
            let path = decodeHTMLEntities(nsHTML.substring(with: match.range(at: 1)))
            let taskRefID = queryInt64(url: path, key: "taskrefId")
            let courseID = queryInt64(url: path, key: "courseId")
            guard taskRefID > 0 else { continue }

            let title = decodeHTMLEntities(nsHTML.substring(with: match.range(at: 2)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rawStatus = decodeHTMLEntities(nsHTML.substring(with: match.range(at: 3)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let remainingText: String? = match.range(at: 4).location != NSNotFound
                ? decodeHTMLEntities(nsHTML.substring(with: match.range(at: 4)))
                : nil

            results.append(ChaoxingRawTask(
                taskRefID: taskRefID,
                courseID: courseID,
                title: title,
                courseName: title,
                rawStatus: rawStatus,
                status: ChaoxingTaskStatus.parse(rawStatus),
                remainingSeconds: parseRemaining(remainingText),
                sourceURL: "https://mooc1-api.chaoxing.com" + path,
                isExam: true
            ))
        }
        return results
    }

    /// 将“剩余 X 天 X 小时 X 分钟”解析为秒数；缺失或全 0 返回 `nil`。
    static func parseRemaining(_ text: String?) -> TimeInterval? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let days = matchInt(daysRegex, in: text)
        let hours = matchInt(hoursRegex, in: text)
        let minutes = matchInt(minutesRegex, in: text)
        guard days > 0 || hours > 0 || minutes > 0 else { return nil }
        return TimeInterval(days * 86_400 + hours * 3_600 + minutes * 60)
    }

    /// 解析 `backclazzdata?view=json&rss=1` 课程列表 JSON；以 `content.state == 1` 判定已结课（`isretire` 为退课相关字段而非结课标记），且不做预过滤。
    static func parseCourses(jsonData: Data) -> [ChaoxingCourseInfo] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let channels = root["channelList"] as? [[String: Any]] else {
            return []
        }

        var list: [ChaoxingCourseInfo] = []
        var seen = Set<String>()

        for channel in channels {
            guard let content = channel["content"] as? [String: Any] else { continue }
            let clazzID = readInt64(content["id"])
            let contentCPI = readInt64(content["cpi"])
            let personID = contentCPI > 0 ? contentCPI : readInt64(channel["cpi"])
            let clazzName = (content["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // 超星 backclazzdata 中 content.state == 1 表示已结课，0 表示开课中；
            // content.isretire 并非结课标记（未结课课程常为 1），不可用于判断结课。
            let isRetired = readInt64(content["state"]) == 1

            var courseID: Int64 = 0
            var courseName = ""
            if let course = content["course"] as? [String: Any],
               let data = course["data"] as? [[String: Any]],
               let first = data.first {
                courseID = readInt64(first["id"])
                courseName = (first["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            }

            guard clazzID > 0, courseID > 0, personID > 0 else { continue }
            let key = "\(courseID)-\(clazzID)"
            guard seen.insert(key).inserted else { continue }

            let endDate = parseOptionalEpochDate(content["enddate"])
            let resolvedName = courseName.isEmpty ? clazzName : courseName
            list.append(ChaoxingCourseInfo(
                courseID: courseID,
                clazzID: clazzID,
                personID: personID,
                clazzName: clazzName,
                courseName: resolvedName,
                isRetired: isRetired,
                endDate: endDate
            ))
        }
        return list
    }

    /// 解析课程首页“待完成任务点”章节树，严格按文档位置排序并只统计叶子章节。
    static func parseTaskPoints(html: String) -> (pendingTotal: Int, leaves: [ChaoxingTaskPointLeaf]) {
        guard let startRange = html.range(of: "待完成任务点") else {
            return (0, [])
        }

        let block = String(html[startRange.lowerBound...])
        let unitParts = block.components(separatedBy: "<div class=\"units\">")
        guard unitParts.count > 1 else {
            return (0, [])
        }

        var leaves: [ChaoxingTaskPointLeaf] = []

        for unit in unitParts.dropFirst() {
            let nsUnit = unit as NSString
            let unitRange = NSRange(location: 0, length: nsUnit.length)

            var rawNodes: [(pos: Int, depth: Int)] = []
            for (regex, depth) in [(levelFirstRegex, 1), (levelTwoRegex, 2), (levelThreeRegex, 3)] {
                for m in regex.matches(in: unit, range: unitRange) {
                    rawNodes.append((m.range.location, depth))
                }
            }
            // 按 HTML 文档出现顺序排序，确保下一节点边界准确且父子关系不倒置。
            rawNodes.sort { $0.pos < $1.pos }

            var marks: [(pos: Int, depth: Int, number: String, name: String, count: Int)] = []
            for idx in rawNodes.indices {
                let node = rawNodes[idx]
                let nextPos = idx + 1 < rawNodes.count ? rawNodes[idx + 1].pos : nsUnit.length
                let sliceLength = max(0, min(4000, nextPos - node.pos))
                guard sliceLength > 0 else { continue }
                let slice = nsUnit.substring(with: NSRange(location: node.pos, length: sliceLength))
                let sliceNS = slice as NSString
                let sliceRange = NSRange(location: 0, length: sliceNS.length)

                guard let countMatch = jobCountRegex.firstMatch(in: slice, range: sliceRange),
                      let count = Int(sliceNS.substring(with: countMatch.range(at: 1))) else {
                    continue
                }

                let number: String
                if let numMatch = chapterNumberRegex.firstMatch(in: slice, range: sliceRange) {
                    number = decodeHTMLEntities(sliceNS.substring(with: numMatch.range(at: 1)))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    number = ""
                }

                let name: String
                if let nameMatch = articleNameRegex.firstMatch(in: slice, range: sliceRange) {
                    name = decodeHTMLEntities(sliceNS.substring(with: nameMatch.range(at: 1)))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    name = ""
                }

                marks.append((node.pos, node.depth, number, name, count))
            }

            for idx in marks.indices {
                let mark = marks[idx]
                let hasDeeperChild = (idx + 1 < marks.count) && (marks[idx + 1].depth > mark.depth)
                if hasDeeperChild || mark.count <= 0 {
                    continue
                }
                leaves.append(ChaoxingTaskPointLeaf(
                    chapterNumber: mark.number,
                    name: mark.name,
                    pendingCount: mark.count
                ))
            }
        }

        let total = leaves.reduce(0) { $0 + $1.pendingCount }
        return (total, leaves)
    }

    /// 解析课程任务流 JSON（`mobilelearn.chaoxing.com/v2/apis/active/student/activelist`），提取分组任务（35）与主题讨论（5）。
    static func parseCourseActivities(
        jsonData: Data,
        courseID: Int64,
        clazzID: Int64,
        courseName: String,
        fid: String,
        personID: Int64
    ) -> [ChaoxingRawActivity] {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let activeList = dataObj["activeList"] as? [[String: Any]] else {
            return []
        }

        var results: [ChaoxingRawActivity] = []
        var seen = Set<Int64>()

        for item in activeList {
            let activeID = readInt64(item["id"])
            guard activeID > 0, seen.insert(activeID).inserted else { continue }

            let activeType = readInt64(item["activeType"])
            let resolvedType = activeType > 0 ? activeType : readInt64(item["type"])
            let kind: ChaoxingActivityKind
            switch resolvedType {
            case 35: kind = .groupTask
            case 5: kind = .topicDiscuss
            default: continue
            }

            let rawTitle = (item["nameOne"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = decodeHTMLEntities(rawTitle.isEmpty ? kind.label : rawTitle)
            let rawRemaining = (item["nameFour"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let statusNum = readInt64(item["status"])
            let startDate = parseOptionalEpochDate(item["startTime"])
            let endDate = parseOptionalEpochDate(item["endTime"])

            let status: ChaoxingTaskStatus
            let rawStatus: String
            if statusNum == 2 {
                status = .completed
                rawStatus = "\(kind.label) · 已结束"
            } else {
                status = .notStarted
                rawStatus = kind == .groupTask ? "分组任务 · 未提交" : "主题讨论 · 进行中"
            }

            let fallbackURL: String = {
                switch kind {
                case .groupTask:
                    return ChaoxingURLs.groupTaskDetail(activeID: activeID, courseID: courseID, clazzID: clazzID, fid: fid)
                case .topicDiscuss:
                    return ChaoxingURLs.activeListPage(courseID: courseID, clazzID: clazzID, personID: personID)
                }
            }()

            results.append(ChaoxingRawActivity(
                activeID: activeID,
                courseID: courseID,
                clazzID: clazzID,
                courseName: courseName,
                kind: kind,
                title: title,
                rawStatus: rawStatus,
                status: status,
                startDate: startDate,
                endDate: endDate,
                remainingSeconds: parseRemaining(rawRemaining),
                sourceURL: fallbackURL
            ))
        }

        return results
    }

    /// 解析分组任务详情（`getMyGroupInfo`）中的小组或个人真实提交状态。
    static func parseGroupTaskSubmissionStatus(jsonData: Data) -> (submitted: Bool, isMarked: Bool) {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let dataObj = root["data"] as? [String: Any] else {
            return (false, false)
        }

        let groupInfo = dataObj["taskGroupInfo"] as? [String: Any]
        let userAttend = dataObj["pptUserAttend"] as? [String: Any]

        let hasGroupSubmitTime = hasNonEmptyValue(groupInfo?["submitTime"])
        let groupSubmitted = readInt64(groupInfo?["submitStatus"]) > 0
            || readInt64(groupInfo?["stusubnum"]) > 0
            || hasGroupSubmitTime

        let hasUserSubmitTime = hasNonEmptyValue(userAttend?["submittime"])
        let userSubmitted = readInt64(userAttend?["status"]) > 0 || hasUserSubmitTime

        let isMarked = readInt64(groupInfo?["ifMark"]) > 0 || readInt64(groupInfo?["ifMarkGroup"]) > 0
        return (groupSubmitted || userSubmitted, isMarked)
    }

    /// 解析主题讨论详情（`getTopicDiscussInfo`）的跳转 URL，并补全 `cpi`。
    static func parseTopicDiscussURL(jsonData: Data, personID: Int64) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              var rawURL = (dataObj["topicV3Url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawURL.isEmpty else {
            return nil
        }
        if personID > 0 {
            if rawURL.contains("cpi=&") {
                rawURL = rawURL.replacingOccurrences(of: "cpi=&", with: "cpi=\(personID)&")
            } else if rawURL.hasSuffix("cpi=") {
                rawURL += "\(personID)"
            }
        }
        return rawURL
    }

    private static func hasNonEmptyValue(_ raw: Any?) -> Bool {
        guard let raw, !(raw is NSNull) else { return false }
        if let str = raw as? String {
            return !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if let num = raw as? NSNumber {
            return num.int64Value > 0
        }
        return true
    }

    // MARK: - 私有辅助

    private static func matchInt(_ regex: NSRegularExpression, in text: String) -> Int {
        let nsText = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: nsText.length)) else {
            return 0
        }
        return Int(nsText.substring(with: match.range(at: 1))) ?? 0
    }

    private static func queryInt64(url: String, key: String) -> Int64 {
        guard let regex = try? NSRegularExpression(pattern: "[?&]\(NSRegularExpression.escapedPattern(for: key))=(\\d+)") else {
            return 0
        }
        let nsURL = url as NSString
        guard let match = regex.firstMatch(in: url, range: NSRange(location: 0, length: nsURL.length)) else {
            return 0
        }
        return Int64(nsURL.substring(with: match.range(at: 1))) ?? 0
    }

    private static func readInt64(_ raw: Any?) -> Int64 {
        if let n = raw as? NSNumber {
            return n.int64Value
        }
        if let s = raw as? String, let parsed = Int64(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return parsed
        }
        return 0
    }

    private static func parseOptionalEpochDate(_ raw: Any?) -> Date? {
        let value = readInt64(raw)
        if value > 1_000_000_000_000 {
            return Date(timeIntervalSince1970: Double(value) / 1000.0)
        }
        if value > 1_000_000_000 {
            return Date(timeIntervalSince1970: Double(value))
        }
        return nil
    }

    static func decodeHTMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}
