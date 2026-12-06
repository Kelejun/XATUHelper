import Foundation

// MARK: - 通用响应与容错解码

struct XgYjEnvelope<T: Decodable>: Decodable {
    let code: Int
    let msg: String?
    let data: T?
}

struct XgYjTokenPayload: Decodable {
    let accessToken: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
    }
}

struct XgYjPageData<T: Decodable>: Decodable {
    let list: [T]
    let total: Int

    enum CodingKeys: String, CodingKey {
        case list, records, rows, total
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let v = try? c.decode([T].self, forKey: .list) {
            list = v
        } else if let v = try? c.decode([T].self, forKey: .records) {
            list = v
        } else if let v = try? c.decode([T].self, forKey: .rows) {
            list = v
        } else {
            list = []
        }
        total = c.flexInt(forKey: .total) ?? list.count
    }
}

// MARK: - 用户信息

struct XgYjUserInfo: Codable, Equatable {
    let id: String
    let name: String
    let code: String
    let avatar: String
    let schoolId: String
    let schoolName: String
    let schoolShortName: String
    let collegeName: String
    let grade: String
    let majorName: String
    let identity: String
    let status: String
    let hourUnit: String
    let waysConvert: String
    let organizationName: String
    var rawJSON: String

    var scoreUnit: String {
        waysConvert == "3" ? "分数" : "学分"
    }

    var effectiveHourUnit: String {
        hourUnit.isEmpty ? "学时" : hourUnit
    }

    /// 生成注入 WebView localStorage 的键值对，使网页免登进入西工大主页。
    func localStorageSeed(token: String) -> [String: String] {
        var seed: [String: String] = [
            "Token": token,
            "schoolId": schoolId.isEmpty ? XgYjConstants.schoolId : schoolId,
            "schoolName": schoolName.isEmpty ? XgYjConstants.schoolName : schoolName,
            "schoolShortName": schoolShortName,
            "schoologo": XgYjConstants.schoolLogo,
            "appWebsiteNavTitle": "第二课堂",
            "systemName": "",
            "userId": id,
            "name": name,
            "avatar": avatar,
            "stuCode": code,
            "collegeName": collegeName,
            "grade": grade,
            "majorName": majorName,
            "identity": identity,
            "isRegister": status,
            "schoolHourunit": hourUnit,
            "scoreUnit": scoreUnit,
            "organizationName": organizationName
        ]
        if !rawJSON.isEmpty {
            seed["resv"] = rawJSON
        }
        return seed
    }

    init(from decoder: Decoder) throws {
        try self.init(from: decoder, rawJSON: "")
    }

    init(from decoder: Decoder, rawJSON: String) throws {
        let c = try decoder.container(keyedBy: DynamicCodingKey.self)
        self.id = c.flexString("id") ?? ""
        self.name = c.flexString("name") ?? ""
        self.code = c.flexString("code") ?? ""
        self.avatar = c.flexString("avatar") ?? ""
        self.schoolId = c.flexString("schoolId") ?? XgYjConstants.schoolId
        self.schoolName = c.flexString("schoolName") ?? XgYjConstants.schoolName
        self.schoolShortName = c.flexString("schoolShortName") ?? ""
        self.collegeName = c.flexString("collegeName") ?? ""
        self.grade = c.flexString("grade") ?? ""
        self.majorName = c.flexString("majorName") ?? ""
        self.identity = c.flexString("identity") ?? ""
        self.status = c.flexString("status") ?? ""
        self.hourUnit = c.flexString("hourUnit") ?? ""
        self.waysConvert = c.flexString("waysConvert") ?? ""
        self.organizationName = c.flexString("organizationName") ?? ""
        self.rawJSON = rawJSON
    }
}

enum XgYjConstants {
    static let schoolId = "10699"
    static let schoolName = "西安工业大学"
    static let schoolLogo = "https://gytx-2ketang.oss-cn-hangzhou.aliyuncs.com/logo/xatu_logo.png"
    static let baseURL = "https://win.9xueqi.com/api/app/client/v1"
    static let webOrigin = "https://win.9xueqi.com"
    static let homeURL = "https://win.9xueqi.com/#/home"
}

// MARK: - 二课成绩与学分

struct XgYjAchievementSummary: Decodable {
    let totalScore: String
    let totalHours: String
    let requiredScore: String
    let modules: [XgYjAchievementModule]

    private struct UserNode: Decodable {
        let hours: Double?
        let score: Double?
        let hoursText: String?
        let scoreText: String?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: DynamicCodingKey.self)
            hours = c.firstFlexDouble(["hours", "totalHours", "credit"])
            score = c.firstFlexDouble(["score", "totalScore"])
            hoursText = c.firstFlexString(["hours", "totalHours", "credit"])
            scoreText = c.firstFlexString(["score", "totalScore"])
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicCodingKey.self)

        var parsed: [XgYjAchievementModule] = []
        for key in ["tags", "classifyList", "classifys", "modules", "list", "detailList", "itemList", "items"] {
            if let k = DynamicCodingKey(stringValue: key),
               let items = try? c.decodeIfPresent([XgYjAchievementModule].self, forKey: k),
               !items.isEmpty {
                parsed = items
                break
            }
        }
        self.modules = parsed

        let userNode: UserNode? = {
            guard let k = DynamicCodingKey(stringValue: "user") else { return nil }
            return try? c.decodeIfPresent(UserNode.self, forKey: k)
        }()

        let tagEarnedSum = parsed.reduce(0.0) { $0 + $1.earned }
        let tagTargetSum = parsed.reduce(0.0) { $0 + $1.target }

        let resolvedHours = userNode?.hoursText
            ?? c.firstFlexString(["totalHours", "hours", "allHours", "sumHours", "hour"])
            ?? (tagEarnedSum > 0 ? XgYjFormat.number(tagEarnedSum) : "0")
        let resolvedScore = userNode?.hoursText
            ?? userNode?.scoreText
            ?? c.firstFlexString(["totalScore", "score", "credit", "allScore", "sumScore"])
            ?? resolvedHours

        self.totalHours = resolvedHours
        self.totalScore = resolvedScore
        self.requiredScore = c.firstFlexString(["needScore", "requiredScore", "targetScore", "minScore", "standardScore"])
            ?? (tagTargetSum > 0 ? XgYjFormat.number(tagTargetSum) : "")
    }
}

struct XgYjAchievementModule: Decodable, Identifiable {
    let id: String
    let name: String
    let earned: Double
    let target: Double
    let earnedText: String
    let targetText: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicCodingKey.self)
        let rawName = c.firstFlexString(["name", "classifyName", "title", "moduleName"]) ?? "未分类"
        let rawID = c.firstFlexString(["id", "classifyId"]) ?? rawName
        self.id = rawID
        self.name = rawName
        let e = c.firstFlexDouble(["userValue", "score", "hours", "credit", "hasScore", "getScore", "alreadyScore", "completeScore"]) ?? 0
        let t = c.firstFlexDouble(["minHours", "needScore", "targetScore", "standardScore", "minScore", "requireScore", "limitScore"]) ?? 0
        self.earned = e
        self.target = t
        self.earnedText = c.firstFlexString(["userValue", "score", "hours", "credit", "hasScore", "getScore"]) ?? XgYjFormat.number(e)
        self.targetText = t > 0 ? XgYjFormat.number(t) : ""
    }
}

struct XgYjTranscriptItem: Decodable, Identifiable {
    let id: String
    let classifyName: String
    let earned: Double
    let target: Double
    let earnedText: String
    let targetText: String
    let isQualified: Bool

    var statusText: String {
        if isQualified || (target > 0 && earned >= target) {
            return "已修满"
        }
        if target > 0 {
            return "还差 \(XgYjFormat.number(max(0, target - earned)))"
        }
        return ""
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicCodingKey.self)
        let name = c.firstFlexString(["classifyName", "classify", "typeName", "moduleName", "name"]) ?? "未分类"
        let rawID = c.firstFlexString(["id", "classifyId"]) ?? name
        self.id = rawID
        self.classifyName = name
        let e = c.firstFlexDouble(["rtHours", "hours", "score", "credit", "getScore", "grantScore"]) ?? 0
        let t = c.firstFlexDouble(["minHours", "needScore", "targetScore", "standardScore"]) ?? 0
        self.earned = e
        self.target = t
        self.earnedText = c.firstFlexString(["rtHours", "hours", "score", "credit"]) ?? XgYjFormat.number(e)
        self.targetText = t > 0 ? XgYjFormat.number(t) : ""
        let qualInt = c.firstFlexInt(["isQualified"]) ?? 0
        self.isQualified = qualInt == 1 || (t > 0 && e >= t)
    }
}

// MARK: - 活动与详情

struct XgYjActivityItem: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let logo: String
    let classifyName: String
    let organizerName: String
    let address: String
    let startTime: String
    let endTime: String
    let enrollStartTime: String
    let enrollEndTime: String
    let hoursText: String
    let statusCode: Int?
    let applyStatusCode: Int?
    let enrollCount: Int?
    let limitCount: Int?

    var statusLabel: String {
        switch statusCode {
        case 4: return "报名中"
        case 5: return "待开始"
        case 6: return "进行中"
        case 7: return "已结束"
        default: return ""
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicCodingKey.self)
        self.id = c.firstFlexString(["id", "activityId"]) ?? UUID().uuidString
        self.name = c.firstFlexString(["name", "activityName", "title"]) ?? "未命名活动"
        self.logo = c.firstFlexString(["logo", "cover", "img"]) ?? ""
        self.classifyName = c.firstFlexString(["classifyName", "classify", "typeName"]) ?? ""
        self.organizerName = c.firstFlexString(["organizationName", "organizerName", "sponsorName"]) ?? ""
        self.address = c.firstFlexString(["address", "place", "location", "activityAddress"]) ?? ""
        self.startTime = XgYjFormat.dateText(c.firstFlexString(["startTime", "activityStartTime", "beginTime"]) ?? "")
        self.endTime = XgYjFormat.dateText(c.firstFlexString(["endTime", "activityEndTime"]) ?? "")
        self.enrollStartTime = XgYjFormat.dateText(c.firstFlexString(["enrollStartTime"]) ?? "")
        self.enrollEndTime = XgYjFormat.dateText(c.firstFlexString(["enrollEndTime"]) ?? "")
        self.hoursText = c.firstFlexString(["hours", "hour", "score", "credit", "giveHours"]) ?? ""
        self.statusCode = c.firstFlexInt(["status", "activityStatus"])
        self.applyStatusCode = c.firstFlexInt(["applyStatus"])
        self.enrollCount = c.firstFlexInt(["enrollCount", "applyCount", "joinCount", "peopleCount"])
        self.limitCount = c.firstFlexInt(["peopleLimit", "limitCount", "maxCount", "quota", "allowUserCount"])
    }
}

struct XgYjActivityDetail: Decodable {
    let id: String
    let name: String
    let logo: String
    let introduceHTML: String
    let address: String
    let startTime: String
    let endTime: String
    let enrollStartTime: String
    let enrollEndTime: String
    let classifyName: String
    let hoursText: String
    let contact: String
    let manager: String
    let organizerRaw: String
    let activityStatus: Int?
    let applyStatus: Int?
    let enrollMaterial: Int
    let enrollCount: Int?
    let limitCount: Int?
    let isSigner: Int?

    var plainIntroduce: String {
        XgYjFormat.stripHTML(introduceHTML)
    }

    var webRoute: String {
        if applyStatus != nil {
            return "https://win.9xueqi.com/#/activityShowNormal/\(id)"
        }
        return "https://win.9xueqi.com/#/ActivityShow/\(id)"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicCodingKey.self)
        self.id = c.firstFlexString(["id", "activityId"]) ?? ""
        self.name = c.firstFlexString(["name", "activityName", "title"]) ?? "活动详情"
        self.logo = c.firstFlexString(["logo", "cover", "img"]) ?? ""
        self.introduceHTML = c.firstFlexString(["introduce", "content", "description", "detail"]) ?? ""
        self.address = c.firstFlexString(["address", "place", "location", "activityAddress"]) ?? ""
        self.startTime = XgYjFormat.dateText(c.firstFlexString(["startTime", "activityStartTime", "beginTime"]) ?? "")
        self.endTime = XgYjFormat.dateText(c.firstFlexString(["endTime", "activityEndTime"]) ?? "")
        self.enrollStartTime = XgYjFormat.dateText(c.firstFlexString(["enrollStartTime"]) ?? "")
        self.enrollEndTime = XgYjFormat.dateText(c.firstFlexString(["enrollEndTime"]) ?? "")
        self.classifyName = c.firstFlexString(["classifyName", "classify", "typeName"]) ?? ""
        self.hoursText = c.firstFlexString(["hours", "hour", "score", "credit", "giveHours"]) ?? ""
        self.contact = c.firstFlexString(["contact", "phone", "tel"]) ?? ""
        self.manager = c.firstFlexString(["manager", "managerName", "leader"]) ?? ""
        self.organizerRaw = c.firstFlexString(["organizationName", "organizerName", "organizer"]) ?? ""
        self.activityStatus = c.firstFlexInt(["activityStatus", "status"])
        self.applyStatus = c.firstFlexInt(["applyStatus"])
        self.enrollMaterial = c.firstFlexInt(["enrollMaterial"]) ?? 0
        self.enrollCount = c.firstFlexInt(["enrollCount", "applyCount", "joinCount", "peopleCount"])
        self.limitCount = c.firstFlexInt(["peopleLimit", "limitCount", "maxCount", "quota", "allowUserCount"])
        self.isSigner = c.firstFlexInt(["isSigner"])
    }
}

struct XgYjSignItem: Decodable, Identifiable, Hashable {
    let id: String
    let activityId: String
    let name: String
    let address: String
    let startTime: String
    let endTime: String
    let signStatusText: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DynamicCodingKey.self)
        let aid = c.firstFlexString(["activityId", "id"]) ?? ""
        self.activityId = aid
        self.id = c.firstFlexString(["id", "activityId"]) ?? UUID().uuidString
        self.name = c.firstFlexString(["name", "activityName", "title"]) ?? "待签到活动"
        self.address = c.firstFlexString(["address", "place", "location"]) ?? ""
        self.startTime = XgYjFormat.dateText(c.firstFlexString(["startTime", "activityStartTime", "signStartTime"]) ?? "")
        self.endTime = XgYjFormat.dateText(c.firstFlexString(["endTime", "activityEndTime", "signEndTime"]) ?? "")
        self.signStatusText = c.firstFlexString(["signStatusName", "statusName", "typeName"]) ?? "待签到"
    }
}

// MARK: - 格式化与解码辅助

enum XgYjFormat {
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy.MM.dd HH:mm"
        return f
    }()

    static func dateText(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let value = Double(trimmed), value > 0 {
            let seconds = value >= 1_000_000_000_000 ? value / 1000.0 : value
            if seconds >= 1_000_000_000 {
                return dateFormatter.string(from: Date(timeIntervalSince1970: seconds))
            }
        }
        return trimmed
    }

    static func number(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.2f", value)
            .replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
    }

    static func stripHTML(_ html: String) -> String {
        guard !html.isEmpty else { return "" }
        var text = html
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"</p>|</div>|</li>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        text = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
        return text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

private struct DynamicCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = "\(intValue)"
        self.intValue = intValue
    }
}

private extension KeyedDecodingContainer {
    func flexString(_ keyName: String) -> String? {
        guard let key = DynamicCodingKey(stringValue: keyName) as? Key else { return nil }
        return flexString(forKey: key)
    }

    func flexString(forKey key: Key) -> String? {
        if let v = try? decodeIfPresent(String.self, forKey: key) { return v }
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return String(v) }
        if let v = try? decodeIfPresent(Double.self, forKey: key) { return XgYjFormat.number(v) }
        if let v = try? decodeIfPresent(Bool.self, forKey: key) { return v ? "1" : "0" }
        return nil
    }

    func flexInt(forKey key: Key) -> Int? {
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return v }
        if let v = try? decodeIfPresent(Double.self, forKey: key) { return Int(v) }
        if let s = try? decodeIfPresent(String.self, forKey: key), let v = Int(s) { return v }
        return nil
    }

    func flexDouble(forKey key: Key) -> Double? {
        if let v = try? decodeIfPresent(Double.self, forKey: key) { return v }
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return Double(v) }
        if let s = try? decodeIfPresent(String.self, forKey: key), let v = Double(s) { return v }
        return nil
    }

    func firstFlexString(_ keys: [String]) -> String? {
        for key in keys {
            if let v = flexString(key), !v.isEmpty { return v }
        }
        return nil
    }

    func firstFlexInt(_ keys: [String]) -> Int? {
        for key in keys {
            if let k = DynamicCodingKey(stringValue: key) as? Key, let v = flexInt(forKey: k) { return v }
        }
        return nil
    }

    func firstFlexDouble(_ keys: [String]) -> Double? {
        for key in keys {
            if let k = DynamicCodingKey(stringValue: key) as? Key, let v = flexDouble(forKey: k) { return v }
        }
        return nil
    }
}
