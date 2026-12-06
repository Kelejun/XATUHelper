import Foundation

enum LibraryConstants {
    static let homeURL = "https://space.xatu.edu.cn/mspace/#/index"
    static let baseAPIURL = "https://space.xatu.edu.cn/meta-local"
    static let casEntryURL = "https://authserver.xatu.edu.cn/authserver/login?service=https%3A%2F%2Fspace.xatu.edu.cn%2Fmeta-local%2Fopac%2Fcas%2Frosetta"
    static let spaceHost = "space.xatu.edu.cn"

    static func webURL(hashPath: String) -> String {
        let normalized = hashPath.hasPrefix("/") ? hashPath : "/\(hashPath)"
        return "https://space.xatu.edu.cn/mspace/#\(normalized)"
    }
}

struct LibraryEnvelope<T: Decodable>: Decodable {
    let code: Int
    let msg: String?
    let data: T?
}

struct LibraryUserInfo: Codable, Equatable {
    let uid: String
    let userId: String
    let displayName: String
    let userGroupDesc: String
    let dept: String
    let credit: String
    let idStatus: String
    let idStatusDesc: String
    let email: String
    let mobile: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.uid = c.flexString("uid") ?? ""
        self.userId = c.flexString("userId") ?? ""
        self.displayName = c.firstFlexString(["displayName", "name", "userName"]) ?? ""
        self.userGroupDesc = c.flexString("userGroupDesc") ?? ""
        self.dept = c.firstFlexString(["dept", "deptDesc"]) ?? ""
        self.credit = c.flexString("credit") ?? ""
        self.idStatus = c.flexString("idStatus") ?? ""
        self.idStatusDesc = c.flexString("idStatusDesc") ?? ""
        self.email = c.flexString("email") ?? ""
        self.mobile = c.flexString("mobile") ?? ""
    }
}

struct LibraryUserStats: Decodable, Equatable {
    let loanCount: Int
    let unprocessedCount: Int
    let requestCount: Int
    let expireCount: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.loanCount = c.flexInt("loanCount") ?? 0
        self.unprocessedCount = c.flexInt("unprocessedCount") ?? 0
        self.requestCount = c.flexInt("requestCount") ?? 0
        self.expireCount = c.flexInt("expireCount") ?? 0
    }
}

enum LibrarySearchField: String, CaseIterable, Identifiable {
    case all
    case titles
    case authors
    case subjects
    case isbn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "关键词"
        case .titles: return "题名"
        case .authors: return "责任者"
        case .subjects: return "主题"
        case .isbn: return "ISBN"
        }
    }
}

struct LibrarySearchResponse: Decodable {
    let total: Int
    let actualTotal: Int
    let dataList: [LibrarySearchItem]

    init(total: Int, actualTotal: Int, dataList: [LibrarySearchItem]) {
        self.total = total
        self.actualTotal = actualTotal
        self.dataList = dataList
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.total = c.flexInt("total") ?? 0
        self.actualTotal = c.flexInt("actualTotal") ?? self.total
        self.dataList = (try? c.decodeIfPresent([LibrarySearchItem].self, forKey: AnyCodingKey("dataList"))) ?? []
    }
}

struct LibrarySearchItem: Decodable, Identifiable, Hashable {
    let bibId: String
    let title: String
    let author: String
    let publisher: String
    let pubYear: String
    let isbn: String
    let callNo: String
    let docTypeDesc: String
    let abstractText: String
    let itemCount: Int
    let circCount: Int

    var id: String { bibId }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.bibId = c.flexString("bibId") ?? UUID().uuidString
        self.title = LibraryFormat.stripHTML(c.flexString("title") ?? "未命名书目")
        self.author = LibraryFormat.stripHTML(c.flexString("author") ?? "")
        self.publisher = LibraryFormat.stripHTML(c.flexString("publisher") ?? "")
        self.pubYear = c.firstFlexString(["pub_year", "pubYear"]) ?? ""
        self.isbn = c.flexString("isbn") ?? ""
        if let callArr = try? c.decodeIfPresent([String].self, forKey: AnyCodingKey("callno")), let first = callArr.first {
            self.callNo = first
        } else {
            self.callNo = c.firstFlexString(["callno", "callNo"]) ?? ""
        }
        self.docTypeDesc = c.flexString("docTypeDesc") ?? ""
        self.abstractText = LibraryFormat.stripHTML(c.flexString("abstract") ?? "")
        self.itemCount = c.flexInt("itemCount") ?? 0
        self.circCount = c.flexInt("circCount") ?? 0
    }
}

struct LibraryBookDetail {
    let bibId: String
    let title: String
    let author: String
    let publisher: String
    let pubYear: String
    let isbn: String
    let callNo: String
    let detailEntries: [(key: String, value: String)]

    static func parse(bibId: String, data: Data) throws -> LibraryBookDetail {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataDict = root["data"] as? [String: Any],
              let mapDict = dataDict["map"] as? [String: Any] else {
            throw LibraryError.invalidResponse
        }

        let baseMap = (mapDict["baseInfo"] as? [String: Any])?["map"] as? [String: Any] ?? [:]
        let detailMap = (mapDict["detailInfo"] as? [String: Any])?["map"] as? [String: Any] ?? [:]

        let title = LibraryFormat.stripHTML(baseMap["title"] as? String ?? "")
        let author = LibraryFormat.stripHTML(baseMap["author"] as? String ?? "")
        let publisher = LibraryFormat.stripHTML(baseMap["publisher"] as? String ?? "")
        let pubYear = "\(baseMap["pubYear"] ?? "")"
        let isbn = "\(baseMap["isbn"] ?? "")"
        let callNo: String
        if let arr = baseMap["callno"] as? [String], let first = arr.first {
            callNo = first
        } else {
            callNo = "\(baseMap["callno"] ?? "")"
        }

        let preferredOrder = [
            "题名/责任者", "其它题名", "版本说明", "出版发行项",
            "ISBN及定价", "载体形态项", "丛编项", "个人责任者",
            "学科主题", "中图法分类号", "提要文摘附注", "一般附注"
        ]
        var entries: [(key: String, value: String)] = []
        var visited = Set<String>()
        for key in preferredOrder {
            if let raw = detailMap[key] as? String {
                let clean = LibraryFormat.stripHTML(raw)
                if !clean.isEmpty {
                    entries.append((key, clean))
                    visited.insert(key)
                }
            }
        }
        for (key, rawVal) in detailMap.sorted(by: { $0.key < $1.key }) where !visited.contains(key) {
            if let raw = rawVal as? String {
                let clean = LibraryFormat.stripHTML(raw)
                if !clean.isEmpty {
                    entries.append((key, clean))
                }
            }
        }

        return LibraryBookDetail(
            bibId: bibId,
            title: title.isEmpty ? "书目详情" : title,
            author: author,
            publisher: publisher,
            pubYear: pubYear == "<null>" ? "" : pubYear,
            isbn: isbn == "<null>" ? "" : isbn,
            callNo: callNo == "<null>" ? "" : callNo,
            detailEntries: entries
        )
    }
}

struct LibraryHoldingItem: Decodable, Identifiable, Hashable {
    let itemId: String
    let barCode: String
    let callNo: String
    let library: String
    let locationName: String
    let status: String
    let itemsAvailable: Int
    let vol: String

    var id: String { itemId.isEmpty ? barCode : itemId }
    var isAvailable: Bool { itemsAvailable > 0 }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.itemId = c.flexString("itemId") ?? UUID().uuidString
        self.barCode = c.flexString("barCode") ?? ""
        self.callNo = c.flexString("callNo") ?? ""
        self.library = c.flexString("library") ?? ""
        self.locationName = c.firstFlexString(["locationName", "location", "tempLocation"]) ?? ""
        self.status = c.flexString("status") ?? ""
        self.itemsAvailable = c.flexInt("itemsAvailable") ?? 0
        self.vol = (c.flexString("vol") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct LibraryHoldingsPayload: Decodable {
    let items: [LibraryHoldingItem]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        if let rawJson = c.flexString("holdings"),
           let data = rawJson.data(using: .utf8),
           let parsed = try? JSONDecoder().decode([LibraryHoldingItem].self, from: data) {
            self.items = parsed
        } else if let direct = try? c.decodeIfPresent([LibraryHoldingItem].self, forKey: AnyCodingKey("holdings")) {
            self.items = direct
        } else {
            self.items = []
        }
    }
}

struct LibraryPageData<T: Decodable>: Decodable {
    let total: Int
    let items: [T]

    init(total: Int, items: [T]) {
        self.total = total
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.total = c.flexInt("total") ?? 0
        self.items = (try? c.decodeIfPresent([T].self, forKey: AnyCodingKey("items"))) ?? []
    }
}

struct LibraryLoanItem: Decodable, Identifiable, Hashable {
    let loanId: String
    let bibId: String
    let title: String
    let author: String
    let barCode: String
    let location: String
    let loanDate: String
    let dueDate: String
    let renewTimes: Int
    var canRenewTimes: Int

    var id: String { loanId.isEmpty ? barCode : loanId }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.loanId = c.flexString("loanId") ?? ""
        var resolvedBibId = c.flexString("bibId") ?? ""

        if let bibAttrs = try? c.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("bibAttrs")) {
            self.title = LibraryFormat.stripHTML(bibAttrs.flexString("title") ?? "")
            self.author = LibraryFormat.stripHTML(bibAttrs.flexString("author") ?? "")
            if resolvedBibId.isEmpty {
                resolvedBibId = bibAttrs.flexString("bibId") ?? ""
            }
        } else {
            self.title = LibraryFormat.stripHTML(c.flexString("title") ?? "")
            self.author = LibraryFormat.stripHTML(c.flexString("author") ?? "")
        }
        self.bibId = resolvedBibId

        if let item = try? c.nestedContainer(keyedBy: AnyCodingKey.self, forKey: AnyCodingKey("item")) {
            self.barCode = item.flexString("barCode") ?? ""
            self.location = item.firstFlexString(["locationName", "location", "tempLocation"]) ?? ""
        } else {
            self.barCode = c.flexString("barCode") ?? ""
            self.location = c.firstFlexString(["locationName", "location"]) ?? ""
        }

        let rawLoan = c.flexString("loanDate") ?? ""
        let rawDue = c.flexString("dueDate") ?? ""
        self.loanDate = String(rawLoan.prefix(10))
        self.dueDate = String(rawDue.prefix(10))
        self.renewTimes = c.flexInt("renewTimes") ?? 0
        self.canRenewTimes = c.flexInt("canRenewTimes") ?? 0
    }
}

struct LibraryMaxRenewItem: Decodable {
    let barCode: String
    let maxRenewTimes: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.barCode = c.flexString("barCode") ?? ""
        self.maxRenewTimes = c.flexInt("maxRenewTimes") ?? 0
    }
}

struct LibraryRenewResult: Decodable {
    let dueDate: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.dueDate = String((c.flexString("dueDate") ?? "").prefix(10))
    }
}

struct LibraryRenewAllResult: Decodable {
    let successCount: Int
    let failureCount: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.successCount = c.flexInt("successCount") ?? 0
        self.failureCount = c.flexInt("failureCount") ?? 0
    }
}

struct LibraryHistoryItem: Decodable, Identifiable, Hashable {
    let bibId: String
    let title: String
    let barCode: String
    let location: String
    let loanDate: String
    let returnDate: String
    let attachment: String

    var id: String { "\(bibId)_\(barCode)_\(loanDate)" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        self.bibId = c.flexString("bibId") ?? ""
        self.title = LibraryFormat.stripHTML(c.flexString("title") ?? "")
        self.barCode = c.flexString("barCode") ?? ""
        self.location = c.flexString("location") ?? ""
        self.loanDate = String((c.flexString("loanDate") ?? "").prefix(10))
        self.returnDate = String((c.flexString("returnDate") ?? "").prefix(10))
        self.attachment = c.flexString("attachment") ?? ""
    }
}

enum LibraryFormat {
    static func stripHTML(_ html: String) -> String {
        guard !html.isEmpty else { return "" }
        var text = html.replacingOccurrences(of: "<br[^>]*>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct AnyCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(_ string: String) {
        self.stringValue = string
        self.intValue = nil
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

private extension KeyedDecodingContainer where Key == AnyCodingKey {
    func flexString(_ key: String) -> String? {
        let k = AnyCodingKey(key)
        if let v = try? decodeIfPresent(String.self, forKey: k) { return v }
        if let v = try? decodeIfPresent(Int.self, forKey: k) { return String(v) }
        if let v = try? decodeIfPresent(Double.self, forKey: k) { return String(v) }
        if let v = try? decodeIfPresent(Bool.self, forKey: k) { return v ? "1" : "0" }
        return nil
    }

    func firstFlexString(_ keys: [String]) -> String? {
        for key in keys {
            if let v = flexString(key), !v.isEmpty { return v }
        }
        return nil
    }

    func flexInt(_ key: String) -> Int? {
        let k = AnyCodingKey(key)
        if let v = try? decodeIfPresent(Int.self, forKey: k) { return v }
        if let s = try? decodeIfPresent(String.self, forKey: k) { return Int(s) }
        if let d = try? decodeIfPresent(Double.self, forKey: k) { return Int(d) }
        return nil
    }
}
