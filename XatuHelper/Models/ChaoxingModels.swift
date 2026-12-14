import Foundation

/// 学习通（超星）相关站点地址集中管理。
enum ChaoxingURLs {
    static let loginURL = URL(string: "https://passport2.chaoxing.com/login?loginType=4&newversion=true&refer=https://i.chaoxing.com")!
    static let homeworkListURL = URL(string: "https://mooc1-api.chaoxing.com/work/stu-work")!
    static let examListURL = URL(string: "https://mooc1-api.chaoxing.com/exam-ans/exam/phone/examcode")!
    static let courseListURL = URL(string: "https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&rss=1")!

    /// 课程首页地址：courseID / clazzID / personID 三元组缺一不可。
    static func coursePage(courseID: Int64, clazzID: Int64, personID: Int64) -> String? {
        guard courseID > 0, clazzID > 0, personID > 0 else { return nil }
        return "https://mooc1-2.chaoxing.com/visit/stucoursemiddle?courseid=\(courseID)&clazzid=\(clazzID)&vc=1&cpi=\(personID)"
    }
}

/// 学习通作业/考试页面状态映射。
enum ChaoxingTaskStatus: String, Codable, Hashable {
    case notStarted
    case inProgress
    case completed
    case unknown

    static func parse(_ raw: String) -> ChaoxingTaskStatus {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "未提交", "未交":
            return .notStarted
        case "待批阅":
            return .inProgress
        case "已批阅", "已完成", "已结束":
            return .completed
        default:
            return .unknown
        }
    }

    /// 学生侧动作是否已完成（“待批阅”表示已提交等待批改，避免继续触发逾期警报）。
    var isStudentActionDone: Bool {
        self == .completed || self == .inProgress
    }
}

/// 学习通列表页抓取到的原始作业或考试条目。
struct ChaoxingRawTask: Codable, Hashable {
    var taskRefID: Int64
    var courseID: Int64
    var title: String
    var courseName: String
    var rawStatus: String
    var status: ChaoxingTaskStatus
    var remainingSeconds: TimeInterval?
    var sourceURL: String
    var isExam: Bool
}

/// 课程下某个叶子章节的未完成任务点明细。
struct ChaoxingTaskPointLeaf: Codable, Hashable, Identifiable {
    var chapterNumber: String
    var name: String
    var pendingCount: Int

    var id: String { "\(chapterNumber)|\(name)" }
}

/// 来自 backclazzdata 的学习通课程三元组信息。
struct ChaoxingCourseInfo: Codable, Hashable, Identifiable {
    var courseID: Int64
    var clazzID: Int64
    var personID: Int64
    var clazzName: String
    var courseName: String
    var isRetired: Bool

    var id: String { "\(courseID)-\(clazzID)" }

    var coursePageURL: String? {
        ChaoxingURLs.coursePage(courseID: courseID, clazzID: clazzID, personID: personID)
    }
}

/// 一门课程的未完成任务点汇总及其叶子章节明细。
struct ChaoxingCourseProgress: Codable, Hashable, Identifiable {
    var courseID: Int64
    var clazzID: Int64
    var personID: Int64
    var courseName: String
    var clazzName: String
    var isRetired: Bool
    var pendingTaskPoints: Int
    var leaves: [ChaoxingTaskPointLeaf]

    var id: String { "\(courseID)-\(clazzID)" }

    var coursePageURL: String? {
        ChaoxingURLs.coursePage(courseID: courseID, clazzID: clazzID, personID: personID)
    }
}

/// 按账号归档的学习通课程进度与最近同步快照。
struct ChaoxingAccountSnapshot: Codable, Hashable {
    var syncedAt: Date? = nil
    var courses: [ChaoxingCourseProgress] = []
    var warnings: [String] = []
    var accountHint: String? = nil
}
