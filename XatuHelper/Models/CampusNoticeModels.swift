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
}

struct CampusNoticeSourceFailure: Identifiable, Equatable {
    let id: String
    let sourceName: String
    let message: String
}
