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

    /// 课程作业列表网页地址：无需超星 App JSBridge，可直接在浏览器/WKWebView 中查看与作答。
    static func homeworkListPage(courseID: Int64, clazzID: Int64, personID: Int64) -> String? {
        guard courseID > 0, clazzID > 0, personID > 0 else { return nil }
        return "https://mooc1.chaoxing.com/mooc2/work/list?courseId=\(courseID)&classId=\(clazzID)&cpi=\(personID)"
    }

    /// 将依赖超星 App JSBridge 的 `android/mtaskmsgspecial` 链接转换为对应课程的网页端作业列表地址。
    static func resolveWebURL(for rawURLString: String, courses: [ChaoxingCourseProgress]) -> String {
        guard rawURLString.contains("/mooc-ans/android/mtaskmsgspecial"),
              let components = URLComponents(string: rawURLString),
              let items = components.queryItems else {
            return rawURLString
        }
        let courseID = items.first { $0.name.caseInsensitiveCompare("courseId") == .orderedSame }?.value.flatMap(Int64.init) ?? 0
        let clazzID = items.first {
            $0.name.caseInsensitiveCompare("clazzId") == .orderedSame || $0.name.caseInsensitiveCompare("classId") == .orderedSame
        }?.value.flatMap(Int64.init) ?? 0
        guard courseID > 0 else { return rawURLString }

        let matched = courses.first { $0.courseID == courseID && clazzID > 0 && $0.clazzID == clazzID }
            ?? courses.first { $0.courseID == courseID }
        guard let course = matched,
              let webURL = homeworkListPage(courseID: course.courseID, clazzID: course.clazzID, personID: course.personID) else {
            return rawURLString
        }
        return webURL
    }

    static func activeList(courseID: Int64, clazzID: Int64, fid: String) -> URL? {
        guard courseID > 0, clazzID > 0 else { return nil }
        let ts = Int(Date().timeIntervalSince1970 * 1000)
        return URL(string: "https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist?fid=\(fid)&courseId=\(courseID)&classId=\(clazzID)&showNotStartedActive=0&_=\(ts)")
    }

    static func groupTaskDetail(activeID: Int64, courseID: Int64, clazzID: Int64, fid: String) -> String {
        "https://mobilelearn.chaoxing.com/page/renwuNew/stu/taskDetailStuForAnswer_new?activeId=\(activeID)&courseId=\(courseID)&classId=\(clazzID)&fid=\(fid)&timetable=0"
    }

    static func groupTaskMyInfo(activeID: Int64, puid: String) -> URL? {
        guard activeID > 0, !puid.isEmpty else { return nil }
        return URL(string: "https://mobilelearn.chaoxing.com/v2/apis/taskStu/getMyGroupInfo?activeId=\(activeID)&puid=\(puid)")
    }

    static func topicDiscussInfo(activeID: Int64) -> URL? {
        guard activeID > 0 else { return nil }
        return URL(string: "https://mobilelearn.chaoxing.com/v2/apis/discuss/getTopicDiscussInfo?activeId=\(activeID)")
    }

    static func activeListPage(courseID: Int64, clazzID: Int64, personID: Int64) -> String {
        "https://mobilelearn.chaoxing.com/page/active/stuActiveList?courseid=\(courseID)&clazzid=\(clazzID)&cpi=\(personID)&ut=s"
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

/// 课程任务页（activelist）中的互动待办类型（仅处理分组任务与主题讨论）。
enum ChaoxingActivityKind: String, Codable, Hashable {
    case groupTask     // activeType == 35
    case topicDiscuss  // activeType == 5

    var label: String {
        switch self {
        case .groupTask: return "分组任务"
        case .topicDiscuss: return "主题讨论"
        }
    }

    var externalIDPrefix: String {
        switch self {
        case .groupTask: return "group"
        case .topicDiscuss: return "discuss"
        }
    }
}

/// 课程任务页抓取到的分组任务或主题讨论条目。
struct ChaoxingRawActivity: Codable, Hashable {
    var activeID: Int64
    var courseID: Int64
    var clazzID: Int64
    var courseName: String
    var kind: ChaoxingActivityKind
    var title: String
    var rawStatus: String
    var status: ChaoxingTaskStatus
    var startDate: Date?
    var endDate: Date?
    var remainingSeconds: TimeInterval?
    var sourceURL: String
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
    var endDate: Date? = nil

    var id: String { "\(courseID)-\(clazzID)" }

    var coursePageURL: String? {
        ChaoxingURLs.coursePage(courseID: courseID, clazzID: clazzID, personID: personID)
    }
}

/// 课程被纳入或跳过自动任务点同步的判定原因。
enum ChaoxingCourseSyncReason: String, Codable, Hashable {
    case pinned
    case excluded
    case activeTask
    case currentTimetable
    case fallbackRecent
    case retired
    case inactiveHistory

    var shouldFetch: Bool {
        switch self {
        case .pinned, .activeTask, .currentTimetable, .fallbackRecent:
            return true
        case .excluded, .retired, .inactiveHistory:
            return false
        }
    }

    var label: String {
        switch self {
        case .pinned: return "已手动开启"
        case .excluded: return "已手动关闭"
        case .activeTask: return "有进行中作业/考试"
        case .currentTimetable: return "本学期课表"
        case .fallbackRecent: return "近期未结课课程"
        case .retired: return "已结课"
        case .inactiveHistory: return "非本学期课程"
        }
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
    var lastCheckedAt: Date? = nil

    var id: String { "\(courseID)-\(clazzID)" }

    var coursePageURL: String? {
        ChaoxingURLs.coursePage(courseID: courseID, clazzID: clazzID, personID: personID)
    }

    enum CodingKeys: String, CodingKey {
        case courseID, clazzID, personID, courseName, clazzName, isRetired, pendingTaskPoints, leaves, lastCheckedAt
    }

    init(
        courseID: Int64,
        clazzID: Int64,
        personID: Int64,
        courseName: String,
        clazzName: String,
        isRetired: Bool,
        pendingTaskPoints: Int,
        leaves: [ChaoxingTaskPointLeaf],
        lastCheckedAt: Date? = nil
    ) {
        self.courseID = courseID
        self.clazzID = clazzID
        self.personID = personID
        self.courseName = courseName
        self.clazzName = clazzName
        self.isRetired = isRetired
        self.pendingTaskPoints = pendingTaskPoints
        self.leaves = leaves
        self.lastCheckedAt = lastCheckedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        courseID = try container.decode(Int64.self, forKey: .courseID)
        clazzID = try container.decode(Int64.self, forKey: .clazzID)
        personID = try container.decode(Int64.self, forKey: .personID)
        courseName = try container.decode(String.self, forKey: .courseName)
        clazzName = try container.decode(String.self, forKey: .clazzName)
        isRetired = try container.decodeIfPresent(Bool.self, forKey: .isRetired) ?? false
        pendingTaskPoints = try container.decodeIfPresent(Int.self, forKey: .pendingTaskPoints) ?? 0
        leaves = try container.decodeIfPresent([ChaoxingTaskPointLeaf].self, forKey: .leaves) ?? []
        lastCheckedAt = try container.decodeIfPresent(Date.self, forKey: .lastCheckedAt)
    }
}

/// 按账号归档的学习通课程进度与最近同步快照。
struct ChaoxingAccountSnapshot: Codable, Hashable {
    var syncedAt: Date? = nil
    var courses: [ChaoxingCourseProgress] = []
    var warnings: [String] = []
    var accountHint: String? = nil
    var trackedCourseIDs: [String] = []
    var excludedCourseIDs: [String] = []
    var activeTaskCourseIDs: [Int64] = []

    enum CodingKeys: String, CodingKey {
        case syncedAt, courses, warnings, accountHint, trackedCourseIDs, excludedCourseIDs, activeTaskCourseIDs
    }

    init(
        syncedAt: Date? = nil,
        courses: [ChaoxingCourseProgress] = [],
        warnings: [String] = [],
        accountHint: String? = nil,
        trackedCourseIDs: [String] = [],
        excludedCourseIDs: [String] = [],
        activeTaskCourseIDs: [Int64] = []
    ) {
        self.syncedAt = syncedAt
        self.courses = courses
        self.warnings = warnings
        self.accountHint = accountHint
        self.trackedCourseIDs = trackedCourseIDs
        self.excludedCourseIDs = excludedCourseIDs
        self.activeTaskCourseIDs = activeTaskCourseIDs
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        syncedAt = try container.decodeIfPresent(Date.self, forKey: .syncedAt)
        courses = try container.decodeIfPresent([ChaoxingCourseProgress].self, forKey: .courses) ?? []
        warnings = try container.decodeIfPresent([String].self, forKey: .warnings) ?? []
        accountHint = try container.decodeIfPresent(String.self, forKey: .accountHint)
        trackedCourseIDs = try container.decodeIfPresent([String].self, forKey: .trackedCourseIDs) ?? []
        excludedCourseIDs = try container.decodeIfPresent([String].self, forKey: .excludedCourseIDs) ?? []
        activeTaskCourseIDs = try container.decodeIfPresent([Int64].self, forKey: .activeTaskCourseIDs) ?? []
    }
}
