import Foundation

enum CampusNoticeCategory: String, Codable, CaseIterable, Identifiable {
    case department
    case college

    var id: String { rawValue }

    var title: String {
        switch self {
        case .department: return "校级部门"
        case .college: return "二级学院与研究院"
        }
    }
}

struct CampusNoticeSource: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let shortName: String
    let category: CampusNoticeCategory
    let listURL: String
    let defaultSubscribed: Bool
    let sortPriority: Int
}

struct CampusNoticeItem: Identifiable, Codable, Hashable {
    let id: String
    let sourceID: String
    let sourceName: String
    let sourceShortName: String
    let sourcePriority: Int
    let originalOrder: Int
    let title: String
    let publishedDate: String
    let publishedTimestamp: TimeInterval
    let urlString: String
}

enum CampusNoticeBlock: Identifiable, Codable, Equatable {
    case paragraph(String)
    case image(urlString: String, alt: String?)
    case table(rows: [[String]])
    case attachment(title: String, urlString: String, fileExtension: String?)

    var id: String {
        switch self {
        case .paragraph(let text):
            return "p:\(text.hashValue)"
        case .image(let url, _):
            return "img:\(url)"
        case .table(let rows):
            return "tbl:\(rows.count):\(rows.first?.joined(separator: "|").hashValue ?? 0)"
        case .attachment(let title, let url, _):
            return "att:\(url):\(title)"
        }
    }
}

struct CampusNoticeDetail: Identifiable, Codable, Equatable {
    let id: String
    let title: String
    let sourceName: String
    let publishedDate: String
    let originalURLString: String
    let blocks: [CampusNoticeBlock]
    let fetchedAt: Date
    let isAccessRestricted: Bool

    init(
        id: String,
        title: String,
        sourceName: String,
        publishedDate: String,
        originalURLString: String,
        blocks: [CampusNoticeBlock],
        fetchedAt: Date,
        isAccessRestricted: Bool = false
    ) {
        self.id = id
        self.title = title
        self.sourceName = sourceName
        self.publishedDate = publishedDate
        self.originalURLString = originalURLString
        self.blocks = blocks
        self.fetchedAt = fetchedAt
        self.isAccessRestricted = isAccessRestricted
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, sourceName, publishedDate, originalURLString, blocks, fetchedAt, isAccessRestricted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        sourceName = try c.decode(String.self, forKey: .sourceName)
        publishedDate = try c.decode(String.self, forKey: .publishedDate)
        originalURLString = try c.decode(String.self, forKey: .originalURLString)
        blocks = try c.decode([CampusNoticeBlock].self, forKey: .blocks)
        fetchedAt = try c.decode(Date.self, forKey: .fetchedAt)
        isAccessRestricted = try c.decodeIfPresent(Bool.self, forKey: .isAccessRestricted) ?? false
    }
}

struct CampusNoticeSourceFailure: Identifiable, Equatable {
    let id: String
    let sourceName: String
    let message: String
}
