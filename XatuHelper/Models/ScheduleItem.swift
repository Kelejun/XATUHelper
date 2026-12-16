import Foundation

/// 日程与考试展示开关设置。
enum ScheduleDisplaySettings {
    static let includeOnlineExamInNextExamKey = "scheduleIncludeOnlineExamInNextExam"

    static var includeOnlineExamInNextExam: Bool {
        UserDefaults.standard.bool(forKey: includeOnlineExamInNextExamKey)
    }
}

/// 日程与待办条目的类型。
enum ScheduleItemKind: String, Codable, CaseIterable, Hashable, Identifiable {
    case event
    case homework
    case customExam
    case onlineExam
    case onlineStudy

    var id: String { rawValue }

    var label: String {
        switch self {
        case .event: return "日程"
        case .homework: return "作业"
        case .customExam: return "自定义考试"
        case .onlineExam: return "线上考试"
        case .onlineStudy: return "线上学习"
        }
    }

    var shortLabel: String {
        switch self {
        case .event: return "日程"
        case .homework: return "作业"
        case .customExam: return "考试"
        case .onlineExam: return "线上考"
        case .onlineStudy: return "线上课"
        }
    }

    var systemImage: String {
        switch self {
        case .event: return "calendar"
        case .homework: return "checklist"
        case .customExam: return "calendar.badge.clock"
        case .onlineExam: return "laptopcomputer"
        case .onlineStudy: return "play.rectangle"
        }
    }

    /// 是否属于以截止时间（DDL）为核心的待办类条目
    var isDeadlineBased: Bool {
        switch self {
        case .homework, .onlineExam, .onlineStudy:
            return true
        case .event, .customExam:
            return false
        }
    }

    /// 是否会在「考试安排」与首页「下一场考试」中展示
    var isExamKind: Bool {
        switch self {
        case .customExam, .onlineExam:
            return true
        case .event, .homework, .onlineStudy:
            return false
        }
    }

    /// 是否支持勾选完成
    var supportsCompletion: Bool {
        isDeadlineBased
    }
}

/// 日程来源：一期仅 manual，二期学习通同步使用 chaoxing。
enum ScheduleItemSource: String, Codable, Hashable {
    case manual
    case chaoxing
}

/// 用户自建或外部平台导入的日程 / 作业 / 考试 / 线上学习条目。
struct ScheduleItem: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var kind: ScheduleItemKind
    var title: String
    var courseName: String = ""
    var startDate: Date? = nil
    var endDate: Date? = nil
    var deadline: Date? = nil
    var deadlineAnchor: Date? = nil
    var remainingSecondsAtSync: TimeInterval? = nil
    var remoteStatusText: String? = nil
    var isAllDay: Bool = false
    var location: String = ""
    var seat: String = ""
    var durationMinutes: Int? = nil
    var remainingTaskCount: Int? = nil
    var note: String = ""
    var isCompleted: Bool = false
    var completedAt: Date? = nil
    var manualCompleted: Bool = false
    var manualDeadline: Bool = false
    var source: ScheduleItemSource = .manual
    var externalID: String? = nil
    var sourceURL: String? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    enum CodingKeys: String, CodingKey {
        case id
        case kind
        case title
        case courseName
        case startDate
        case endDate
        case deadline
        case deadlineAnchor
        case remainingSecondsAtSync
        case remoteStatusText
        case isAllDay
        case location
        case seat
        case durationMinutes
        case remainingTaskCount
        case note
        case isCompleted
        case completedAt
        case manualCompleted
        case manualDeadline
        case source
        case externalID
        case sourceURL
        case createdAt
        case updatedAt
    }

    init(
        id: String = UUID().uuidString,
        kind: ScheduleItemKind,
        title: String,
        courseName: String = "",
        startDate: Date? = nil,
        endDate: Date? = nil,
        deadline: Date? = nil,
        deadlineAnchor: Date? = nil,
        remainingSecondsAtSync: TimeInterval? = nil,
        remoteStatusText: String? = nil,
        isAllDay: Bool = false,
        location: String = "",
        seat: String = "",
        durationMinutes: Int? = nil,
        remainingTaskCount: Int? = nil,
        note: String = "",
        isCompleted: Bool = false,
        completedAt: Date? = nil,
        manualCompleted: Bool = false,
        manualDeadline: Bool = false,
        source: ScheduleItemSource = .manual,
        externalID: String? = nil,
        sourceURL: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.courseName = courseName
        self.startDate = startDate
        self.endDate = endDate
        self.deadline = deadline
        self.deadlineAnchor = deadlineAnchor
        self.remainingSecondsAtSync = remainingSecondsAtSync
        self.remoteStatusText = remoteStatusText
        self.isAllDay = isAllDay
        self.location = location
        self.seat = seat
        self.durationMinutes = durationMinutes
        self.remainingTaskCount = remainingTaskCount
        self.note = note
        self.isCompleted = isCompleted
        self.completedAt = completedAt
        self.manualCompleted = manualCompleted
        self.manualDeadline = manualDeadline
        self.source = source
        self.externalID = externalID
        self.sourceURL = sourceURL
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        kind = try container.decode(ScheduleItemKind.self, forKey: .kind)
        title = try container.decode(String.self, forKey: .title)
        courseName = try container.decodeIfPresent(String.self, forKey: .courseName) ?? ""
        startDate = try container.decodeIfPresent(Date.self, forKey: .startDate)
        endDate = try container.decodeIfPresent(Date.self, forKey: .endDate)
        deadline = try container.decodeIfPresent(Date.self, forKey: .deadline)
        deadlineAnchor = try container.decodeIfPresent(Date.self, forKey: .deadlineAnchor)
        remainingSecondsAtSync = try container.decodeIfPresent(TimeInterval.self, forKey: .remainingSecondsAtSync)
        remoteStatusText = try container.decodeIfPresent(String.self, forKey: .remoteStatusText)
        isAllDay = try container.decodeIfPresent(Bool.self, forKey: .isAllDay) ?? false
        location = try container.decodeIfPresent(String.self, forKey: .location) ?? ""
        seat = try container.decodeIfPresent(String.self, forKey: .seat) ?? ""
        durationMinutes = try container.decodeIfPresent(Int.self, forKey: .durationMinutes)
        remainingTaskCount = try container.decodeIfPresent(Int.self, forKey: .remainingTaskCount)
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        manualCompleted = try container.decodeIfPresent(Bool.self, forKey: .manualCompleted) ?? false
        manualDeadline = try container.decodeIfPresent(Bool.self, forKey: .manualDeadline) ?? false
        source = try container.decodeIfPresent(ScheduleItemSource.self, forKey: .source) ?? .manual
        externalID = try container.decodeIfPresent(String.self, forKey: .externalID)
        sourceURL = try container.decodeIfPresent(String.self, forKey: .sourceURL)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    /// 用于展示的细分类别标签（区分学习通分组任务、主题讨论与普通作业）。
    var displayTypeLabel: String {
        if let extID = externalID {
            if extID.hasPrefix("group:") { return "分组任务" }
            if extID.hasPrefix("discuss:") { return "主题讨论" }
        }
        return kind.shortLabel
    }

    /// 实际生效的截止时间：手动覆盖时严格采用显式截止时间（含清空为 nil）；否则优先显式截止时间，其次由“基准时刻 + 同步时相对剩余时间”推算。
    var resolvedDeadline: Date? {
        if manualDeadline {
            return deadline
        }
        if let deadline { return deadline }
        if let anchor = deadlineAnchor, let remaining = remainingSecondsAtSync {
            return anchor.addingTimeInterval(remaining)
        }
        return nil
    }

    /// 学习通最近一次同步记录的远端截止时间（即使用户手动覆盖了截止时间也会保留）。
    var syncedChaoxingDeadline: Date? {
        guard source == .chaoxing,
              let anchor = deadlineAnchor,
              let remaining = remainingSecondsAtSync else {
            return nil
        }
        return anchor.addingTimeInterval(remaining)
    }

    /// 统一提取用于倒计时或归档的截止时间。
    var effectiveDeadline: Date? {
        resolvedDeadline ?? endDate ?? startDate
    }

    /// 当前条目是否已结束（已完成或超过结束/截止时间）。
    func isEnded(at now: Date, in calendar: Calendar = ExamRecord.campusCalendar) -> Bool {
        if kind.supportsCompletion && isCompleted {
            return true
        }
        if isAllDay, let start = startDate {
            let dayStart = calendar.startOfDay(for: start)
            if let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) {
                return now >= nextDay
            }
        }
        if let end = endDate ?? resolvedDeadline ?? startDate {
            return now >= end
        }
        return false
    }

    /// 判断某条日程是否应当出现在指定日期的日视图中。
    func occurs(on day: Date, in calendar: Calendar = ExamRecord.campusCalendar) -> Bool {
        let dayStart = calendar.startOfDay(for: day)
        guard let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return false
        }

        if kind.isDeadlineBased {
            if let ddl = resolvedDeadline, dayStart <= ddl && ddl < nextDayStart {
                return true
            }
            if kind == .onlineExam, let startDate, dayStart <= startDate && startDate < nextDayStart {
                return true
            }
            return false
        }

        guard let start = startDate else {
            if let end = endDate {
                return dayStart <= end && end < nextDayStart
            }
            return false
        }
        if isAllDay {
            let startDay = calendar.startOfDay(for: start)
            let endDay = calendar.startOfDay(for: max(start, endDate ?? start))
            return startDay <= dayStart && dayStart <= endDay
        }
        let end = max(start, endDate ?? start)
        if end == start {
            return dayStart <= start && start < nextDayStart
        }
        return start < nextDayStart && end > dayStart
    }

    /// 计算在指定日期上的时间线起止时刻（全天或无时间基准的条目返回 `nil`，归入置顶区）。
    func timelineMoment(
        on dayStart: Date,
        in calendar: Calendar = ExamRecord.campusCalendar
    ) -> (sortDate: Date, endDate: Date?, secondaryLabel: String?)? {
        guard let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return nil
        }

        if kind.isDeadlineBased {
            if kind == .onlineExam,
               let start = startDate,
               let ddl = resolvedDeadline,
               dayStart <= start && start < nextDayStart,
               dayStart <= ddl && ddl < nextDayStart,
               ddl > start {
                return (sortDate: start, endDate: ddl, secondaryLabel: nil)
            }
            if let ddl = resolvedDeadline, dayStart <= ddl && ddl < nextDayStart {
                return (sortDate: ddl, endDate: ddl, secondaryLabel: "截止")
            }
            if kind == .onlineExam, let start = startDate, dayStart <= start && start < nextDayStart {
                return (sortDate: start, endDate: start, secondaryLabel: "开放")
            }
            return nil
        }

        if isAllDay {
            return nil
        }
        guard let start = startDate else {
            return nil
        }
        let end = endDate.map { max(start, $0) }
        return (sortDate: start, endDate: end, secondaryLabel: nil)
    }

    /// 线上学习任务点提示文案。
    var remainingTaskLabel: String? {
        guard kind == .onlineStudy, let count = remainingTaskCount, count >= 0 else {
            return nil
        }
        return "剩余 \(count) 个任务点"
    }

    /// 投影为 ExamRecord，用于「考试安排」与首页「下一场考试」。
    func toExamRecord(in calendar: Calendar = ExamRecord.campusCalendar) -> ExamRecord? {
        guard kind.isExamKind else { return nil }
        let formattedTime = formattedExamTime(in: calendar)
        var noteParts: [String] = []
        if let durationMinutes, durationMinutes > 0 {
            noteParts.append("限时 \(durationMinutes) 分钟")
        }
        if kind == .onlineExam, let ddl = resolvedDeadline {
            let formatter = Self.deadlineNoteFormatter(for: calendar)
            noteParts.append("\(formatter.string(from: ddl)) 截止")
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty {
            noteParts.append(trimmedNote)
        }

        let trimmedCourse = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let subName = (!trimmedCourse.isEmpty && trimmedCourse != title) ? trimmedCourse : ""

        return ExamRecord(
            id: "schedule-\(id)",
            course: title,
            code: kind == .onlineExam ? "线上考试" : "自定义",
            name: subName,
            time: formattedTime,
            room: location,
            seat: kind == .customExam ? seat : "",
            note: noteParts.joined(separator: " · ")
        )
    }

    private func formattedExamTime(in calendar: Calendar) -> String {
        let dayFormatter = Self.examDayFormatter(for: calendar)
        let hmFormatter = Self.examHMFormatter(for: calendar)

        if kind == .customExam, let start = startDate {
            let dayText = dayFormatter.string(from: start)
            if isAllDay {
                return dayText
            }
            let startText = hmFormatter.string(from: start)
            if let end = endDate, end > start, calendar.isDate(start, inSameDayAs: end) {
                return "\(dayText) \(startText)-\(hmFormatter.string(from: end))"
            }
            return "\(dayText) \(startText)"
        }

        if let ddl = resolvedDeadline {
            if let start = startDate,
               calendar.isDate(start, inSameDayAs: ddl),
               ddl > start {
                return "\(dayFormatter.string(from: start)) \(hmFormatter.string(from: start))-\(hmFormatter.string(from: ddl))"
            }
            return "\(dayFormatter.string(from: ddl)) \(hmFormatter.string(from: ddl)) 截止"
        }

        if let start = startDate {
            return "\(dayFormatter.string(from: start)) \(hmFormatter.string(from: start))"
        }
        return ""
    }

    private static let cachedDeadlineNoteFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private static let cachedExamDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let cachedExamHMFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func deadlineNoteFormatter(for calendar: Calendar) -> DateFormatter {
        if calendar == ExamRecord.campusCalendar {
            return cachedDeadlineNoteFormatter
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }

    private static func examDayFormatter(for calendar: Calendar) -> DateFormatter {
        if calendar == ExamRecord.campusCalendar {
            return cachedExamDayFormatter
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    private static func examHMFormatter(for calendar: Calendar) -> DateFormatter {
        if calendar == ExamRecord.campusCalendar {
            return cachedExamHMFormatter
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }
}

/// 日程页面展示模式。
enum ScheduleDisplayMode: String, CaseIterable, Hashable, Identifiable {
    case day
    case deadlines

    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "日程"
        case .deadlines: return "待办"
        }
    }
}

/// 「考试安排」页面与首页「下一场考试」的统一投影条目。
struct ExamDisplayItem: Identifiable, Hashable {
    var exam: ExamRecord
    var scheduleItem: ScheduleItem?
    var startDate: Date?
    var endDate: Date?
    var isCompleted: Bool

    var id: String { exam.id }
    var isCustom: Bool { scheduleItem != nil }
    var isOnline: Bool { scheduleItem?.kind == .onlineExam }

    func isEnded(at now: Date, in calendar: Calendar = ExamRecord.campusCalendar) -> Bool {
        if isCompleted { return true }
        if let scheduleItem {
            return scheduleItem.isEnded(at: now, in: calendar)
        }
        return exam.isEnded(at: now, in: calendar)
    }

    func daysUntil(from now: Date, in calendar: Calendar = ExamRecord.campusCalendar) -> Int? {
        guard let target = startDate ?? exam.dayDate(in: calendar) else { return nil }
        let today = calendar.startOfDay(for: now)
        return calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: target)).day
    }
}

/// 纯函数日程与 DDL 聚合引擎（无 UI 依赖，便于单元测试与多端复用逻辑对齐）。
enum ScheduleAggregator {
    enum DeadlineUrgency: Int, CaseIterable, Hashable, Identifiable {
        case overdue
        case today
        case withinThreeDays
        case withinSevenDays
        case later
        case noDeadline

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .overdue: return "已逾期"
            case .today: return "今天截止"
            case .withinThreeDays: return "3 天内"
            case .withinSevenDays: return "7 天内"
            case .later: return "更晚"
            case .noDeadline: return "未设截止时间"
            }
        }
    }

    enum DayEntry: Identifiable, Hashable {
        case course(CourseBlock, start: Date, end: Date)
        case officialExam(ExamRecord, start: Date, end: Date?)
        case item(ScheduleItem)

        var id: String {
            switch self {
            case .course(let block, let start, _):
                return "course-\(block.id)-\(Int(start.timeIntervalSince1970))"
            case .officialExam(let exam, _, _):
                return "exam-\(exam.id)"
            case .item(let item):
                return "item-\(item.id)"
            }
        }

        var sortDate: Date {
            switch self {
            case .course(_, let start, _): return start
            case .officialExam(_, let start, _): return start
            case .item(let item): return item.startDate ?? item.resolvedDeadline ?? .distantFuture
            }
        }

        var endDate: Date? {
            switch self {
            case .course(_, _, let end): return end
            case .officialExam(_, _, let end): return end
            case .item(let item): return item.endDate ?? item.resolvedDeadline
            }
        }

        func sortDate(on dayStart: Date, in calendar: Calendar = ExamRecord.campusCalendar) -> Date {
            switch self {
            case .course(_, let start, _): return start
            case .officialExam(_, let start, _): return start
            case .item(let item):
                return item.timelineMoment(on: dayStart, in: calendar)?.sortDate ?? sortDate
            }
        }

        func endDate(on dayStart: Date, in calendar: Calendar = ExamRecord.campusCalendar) -> Date? {
            switch self {
            case .course(_, _, let end): return end
            case .officialExam(_, _, let end): return end
            case .item(let item):
                return item.timelineMoment(on: dayStart, in: calendar)?.endDate ?? endDate
            }
        }
    }

    struct DaySchedule: Equatable {
        var date: Date
        var pinnedItems: [ScheduleItem]
        var timelineEntries: [DayEntry]

        var isEmpty: Bool {
            pinnedItems.isEmpty && timelineEntries.isEmpty
        }
    }

    /// 1...7（周一 = 1 ... 周日 = 7）
    static func isoWeekday(of date: Date, in calendar: Calendar = ExamRecord.campusCalendar) -> Int {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 ? 7 : weekday - 1
    }

    static func weekIndex(of date: Date, monday: Date, in calendar: Calendar = ExamRecord.campusCalendar) -> Int {
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: monday),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        return Int(floor(Double(days) / 7.0)) + 1
    }

    /// 根据传入作息配置计算某天课程块的具体起止 Date。
    static func courseInterval(
        for block: CourseBlock,
        on day: Date,
        periodSchedule: PeriodScheduleConfig,
        in calendar: Calendar = ExamRecord.campusCalendar
    ) -> (start: Date, end: Date) {
        let dayStart = calendar.startOfDay(for: day)
        let isJiaoSanEarly = periodSchedule.allowsJiaoSanEarly
            && block.startPeriod == 3
            && block.endPeriod == 4
            && block.room.contains("教3")
        let startText: String
        let endText: String
        if isJiaoSanEarly {
            startText = PeriodSchedule.jiaoSanStart
            endText = PeriodSchedule.jiaoSanEnd
        } else {
            let slots = periodSchedule.slots
            let startIdx = max(0, min(slots.count - 1, block.startPeriod - 1))
            let endIdx = max(startIdx, min(slots.count - 1, block.endPeriod - 1))
            startText = slots.isEmpty ? PeriodSchedule.startTime(block.startPeriod) : slots[startIdx].start
            endText = slots.isEmpty ? PeriodSchedule.endTime(block.endPeriod) : slots[endIdx].end
        }
        let startMinutes = PeriodScheduleConfig.parseMinutes(startText) ?? 8 * 60
        let endMinutes = max(startMinutes + 1, PeriodScheduleConfig.parseMinutes(endText) ?? (startMinutes + 45))
        let start = calendar.date(byAdding: .minute, value: startMinutes, to: dayStart) ?? dayStart
        let end = calendar.date(byAdding: .minute, value: endMinutes, to: dayStart) ?? start
        return (start, end)
    }

    /// 聚合某一天的完整日程（课程 + 教务考试 + 自建/导入日程与当天截止 DDL）。
    static func daySchedule(
        for date: Date,
        occurrences: [CourseOccurrence],
        weekOneMonday: Date,
        periodSchedule: PeriodScheduleConfig,
        hideRemoteCourses: Bool,
        officialExams: [ExamRecord],
        items: [ScheduleItem],
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> DaySchedule {
        let dayStart = calendar.startOfDay(for: date)
        let weekday = isoWeekday(of: dayStart, in: calendar)
        let week = weekIndex(of: dayStart, monday: weekOneMonday, in: calendar)

        var timeline: [DayEntry] = []

        if TimetableDates.weeks.contains(week) {
            let dayBlocks = occurrences
                .filter {
                    $0.day == weekday
                        && $0.weeks.contains(week)
                        && TimetableDisplaySettings.shouldDisplay($0, hideRemoteCourses: hideRemoteCourses)
                }
                .courseBlocks()
            for block in dayBlocks {
                let interval = courseInterval(for: block, on: dayStart, periodSchedule: periodSchedule, in: calendar)
                timeline.append(.course(block, start: interval.start, end: interval.end))
            }
        }

        for exam in officialExams {
            guard let examDay = exam.dayDate(in: calendar),
                  calendar.isDate(examDay, inSameDayAs: dayStart),
                  let start = exam.startDate(in: calendar) else {
                continue
            }
            let end = exam.endDate(in: calendar)
            timeline.append(.officialExam(exam, start: start, end: end))
        }

        var pinned: [ScheduleItem] = []
        for item in items where item.occurs(on: dayStart, in: calendar) {
            if item.timelineMoment(on: dayStart, in: calendar) != nil {
                timeline.append(.item(item))
            } else {
                pinned.append(item)
            }
        }

        pinned.sort { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted
            }
            let leftTime = lhs.effectiveDeadline ?? .distantFuture
            let rightTime = rhs.effectiveDeadline ?? .distantFuture
            if leftTime != rightTime { return leftTime < rightTime }
            return lhs.title < rhs.title
        }

        timeline.sort { lhs, rhs in
            let leftDate = lhs.sortDate(on: dayStart, in: calendar)
            let rightDate = rhs.sortDate(on: dayStart, in: calendar)
            if leftDate != rightDate {
                return leftDate < rightDate
            }
            return lhs.id < rhs.id
        }

        return DaySchedule(date: dayStart, pinnedItems: pinned, timelineEntries: timeline)
    }

    static func hasActivity(
        on date: Date,
        occurrences: [CourseOccurrence],
        weekOneMonday: Date,
        periodSchedule: PeriodScheduleConfig,
        hideRemoteCourses: Bool,
        officialExams: [ExamRecord],
        items: [ScheduleItem],
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> Bool {
        let dayStart = calendar.startOfDay(for: date)
        let weekday = isoWeekday(of: dayStart, in: calendar)
        let week = weekIndex(of: dayStart, monday: weekOneMonday, in: calendar)

        if TimetableDates.weeks.contains(week),
           occurrences.contains(where: {
               $0.day == weekday
                   && $0.weeks.contains(week)
                   && TimetableDisplaySettings.shouldDisplay($0, hideRemoteCourses: hideRemoteCourses)
           }) {
            return true
        }

        if officialExams.contains(where: { exam in
            guard let examDay = exam.dayDate(in: calendar),
                  calendar.isDate(examDay, inSameDayAs: dayStart) else {
                return false
            }
            return exam.startDate(in: calendar) != nil
        }) {
            return true
        }

        return items.contains { $0.occurs(on: dayStart, in: calendar) }
    }

    /// 跨天 DDL 分组：已逾期 → 今天截止 → 3 天内 → 7 天内 → 更晚 → 未设截止时间。
    static func deadlineBuckets(
        from items: [ScheduleItem],
        filter: ScheduleItemKind? = nil,
        includeCompleted: Bool = false,
        now: Date = Date(),
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> [(urgency: DeadlineUrgency, items: [ScheduleItem])] {
        let filtered = items.filter { item in
            guard item.kind.isDeadlineBased else { return false }
            if let filter, item.kind != filter { return false }
            if !includeCompleted && item.isCompleted { return false }
            return !item.isCompleted
        }

        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        let threeDayEnd = calendar.date(byAdding: .day, value: 4, to: todayStart) ?? todayStart
        let sevenDayEnd = calendar.date(byAdding: .day, value: 8, to: todayStart) ?? todayStart

        var grouped: [DeadlineUrgency: [ScheduleItem]] = [:]
        for item in filtered {
            guard let ddl = item.resolvedDeadline else {
                grouped[.noDeadline, default: []].append(item)
                continue
            }
            let bucket: DeadlineUrgency
            if ddl < now {
                bucket = .overdue
            } else if ddl < tomorrowStart {
                bucket = .today
            } else if ddl < threeDayEnd {
                bucket = .withinThreeDays
            } else if ddl < sevenDayEnd {
                bucket = .withinSevenDays
            } else {
                bucket = .later
            }
            grouped[bucket, default: []].append(item)
        }

        return DeadlineUrgency.allCases.compactMap { urgency in
            guard let list = grouped[urgency], !list.isEmpty else { return nil }
            let sorted: [ScheduleItem]
            if urgency == .noDeadline {
                sorted = list.sorted { lhs, rhs in
                    let lTasks = lhs.remainingTaskCount ?? -1
                    let rTasks = rhs.remainingTaskCount ?? -1
                    if lTasks != rTasks { return lTasks > rTasks }
                    if lhs.courseName != rhs.courseName { return lhs.courseName < rhs.courseName }
                    return lhs.title < rhs.title
                }
            } else {
                sorted = list.sorted {
                    let l = $0.resolvedDeadline ?? .distantFuture
                    let r = $1.resolvedDeadline ?? .distantFuture
                    return l == r ? $0.title < $1.title : l < r
                }
            }
            return (urgency: urgency, items: sorted)
        }
    }

    /// 近期未完成 DDL（供首页紧凑卡片使用，包含已逾期未完成项）。
    static func upcomingDeadlines(
        from items: [ScheduleItem],
        limit: Int = 4,
        now: Date = Date(),
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> [ScheduleItem] {
        let candidates = items
            .filter { $0.kind.isDeadlineBased && !$0.isCompleted && $0.resolvedDeadline != nil }
            .sorted {
                let l = $0.resolvedDeadline ?? .distantFuture
                let r = $1.resolvedDeadline ?? .distantFuture
                return l == r ? $0.title < $1.title : l < r
            }
        return Array(candidates.prefix(max(0, limit)))
    }

    /// 汇总近期（如 7 天内或已逾期）未完成 DDL 数量，供首页顶部状态行提示。
    static func urgentDeadlineCount(
        from items: [ScheduleItem],
        withinDays: Int = 7,
        now: Date = Date(),
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> (overdue: Int, urgent: Int) {
        let todayStart = calendar.startOfDay(for: now)
        let cutoff = calendar.date(byAdding: .day, value: withinDays + 1, to: todayStart) ?? now
        var overdue = 0
        var urgent = 0
        for item in items where item.kind.isDeadlineBased && !item.isCompleted {
            guard let ddl = item.resolvedDeadline else { continue }
            if ddl < now {
                overdue += 1
            } else if ddl < cutoff {
                urgent += 1
            }
        }
        return (overdue, urgent)
    }

    /// 合并教务考试（只读）与自建自定义考试 / 线上考试。
    static func mergedExamItems(
        officialExams: [ExamRecord],
        scheduleItems: [ScheduleItem],
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> [ExamDisplayItem] {
        var result: [ExamDisplayItem] = officialExams.map { exam in
            ExamDisplayItem(
                exam: exam,
                scheduleItem: nil,
                startDate: exam.startDate(in: calendar),
                endDate: exam.endDate(in: calendar),
                isCompleted: false
            )
        }

        for item in scheduleItems where item.kind.isExamKind {
            guard let projected = item.toExamRecord(in: calendar) else { continue }
            let start = item.startDate ?? item.resolvedDeadline
            let end = item.endDate ?? item.resolvedDeadline ?? start
            result.append(
                ExamDisplayItem(
                    exam: projected,
                    scheduleItem: item,
                    startDate: start,
                    endDate: end,
                    isCompleted: item.isCompleted
                )
            )
        }
        return result
    }

    /// 快捷截止时间预设：今晚 23:59、明晚 23:59、3天后、本周日、下周。
    static func deadlinePresets(
        now: Date = Date(),
        in calendar: Calendar = ExamRecord.campusCalendar
    ) -> [(title: String, date: Date)] {
        let todayStart = calendar.startOfDay(for: now)
        let weekday = isoWeekday(of: todayStart, in: calendar)
        let thisSundayOffset = 7 - weekday
        let specs: [(String, Int)] = [
            ("今晚 23:59", 0),
            ("明晚 23:59", 1),
            ("3天后", 3),
            ("本周日", thisSundayOffset),
            ("下周", 7)
        ]
        return specs.compactMap { title, dayOffset in
            guard let targetDay = calendar.date(byAdding: .day, value: dayOffset, to: todayStart),
                  let date = calendar.date(byAdding: DateComponents(hour: 23, minute: 59), to: targetDay) else {
                return nil
            }
            return (title, date)
        }
    }

    /// 获取最近一场未结束、未完成的考试（教务考试 + 自建/可选线上考试）。
    static func nextUpcomingExam(
        officialExams: [ExamRecord],
        scheduleItems: [ScheduleItem],
        includeOnlineExams: Bool = false,
        now: Date = Date(),
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> ExamDisplayItem? {
        mergedExamItems(officialExams: officialExams, scheduleItems: scheduleItems, calendar: calendar)
            .filter { item in
                guard !item.isEnded(at: now, in: calendar) else { return false }
                if !includeOnlineExams && item.isOnline {
                    return false
                }
                return item.startDate != nil || !item.exam.dateKey.isEmpty
            }
            .sorted { lhs, rhs in
                let lDate = lhs.startDate ?? lhs.exam.startDate(in: calendar) ?? .distantFuture
                let rDate = rhs.startDate ?? rhs.exam.startDate(in: calendar) ?? .distantFuture
                if lDate != rDate { return lDate < rDate }
                return lhs.exam.course < rhs.exam.course
            }
            .first
    }
}

/// 预计算的日历活动索引，供周历分页条 O(1) 查询课程与教务考试红点。
struct ScheduleActivityIndex: Equatable {
    let courseWeekdaysByWeek: [Int: Set<Int>]
    let examDays: Set<Date>

    init(
        occurrences: [CourseOccurrence],
        hideRemoteCourses: Bool,
        officialExams: [ExamRecord],
        calendar: Calendar = ExamRecord.campusCalendar
    ) {
        var weekMap: [Int: Set<Int>] = [:]
        for occ in occurrences where TimetableDisplaySettings.shouldDisplay(occ, hideRemoteCourses: hideRemoteCourses) {
            for week in occ.weeks where TimetableDates.weeks.contains(week) {
                weekMap[week, default: []].insert(occ.day)
            }
        }
        self.courseWeekdaysByWeek = weekMap

        var days = Set<Date>()
        for exam in officialExams {
            if let examDay = exam.dayDate(in: calendar), exam.startDate(in: calendar) != nil {
                days.insert(calendar.startOfDay(for: examDay))
            }
        }
        self.examDays = days
    }

    func hasActivity(
        on date: Date,
        weekOneMonday: Date,
        items: [ScheduleItem],
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> Bool {
        let dayStart = calendar.startOfDay(for: date)
        let weekday = ScheduleAggregator.isoWeekday(of: dayStart, in: calendar)
        let week = ScheduleAggregator.weekIndex(of: dayStart, monday: weekOneMonday, in: calendar)
        if TimetableDates.weeks.contains(week), courseWeekdaysByWeek[week]?.contains(weekday) == true {
            return true
        }
        if examDays.contains(dayStart) {
            return true
        }
        return items.contains { $0.occurs(on: dayStart, in: calendar) }
    }
}

/// 预计算的日历与时间线索引：将课程按 (周, 星期) 预合并、考试与日程按天分桶，供滑动期间 O(1) 查询。
struct ScheduleDataIndex: Equatable {
    struct IndexedOfficialExam: Equatable {
        let exam: ExamRecord
        let start: Date
        let end: Date?
    }

    static let empty = ScheduleDataIndex(
        occurrences: [],
        weekOneMonday: Date(),
        periodSchedule: .xatuDefault,
        hideRemoteCourses: true,
        officialExams: [],
        items: []
    )

    let blocksByWeekAndDay: [Int: [Int: [CourseBlock]]]
    let officialExamsByDay: [Date: [IndexedOfficialExam]]
    let itemsByDay: [Date: [ScheduleItem]]
    let multiDayItems: [ScheduleItem]
    let activeDays: [Date]
    let weekOneMonday: Date
    let periodSchedule: PeriodScheduleConfig

    init(
        occurrences: [CourseOccurrence],
        weekOneMonday: Date,
        periodSchedule: PeriodScheduleConfig,
        hideRemoteCourses: Bool,
        officialExams: [ExamRecord],
        items: [ScheduleItem],
        calendar: Calendar = ExamRecord.campusCalendar
    ) {
        let normalizedWeekOneMonday = calendar.startOfDay(for: weekOneMonday)
        self.weekOneMonday = normalizedWeekOneMonday
        self.periodSchedule = periodSchedule

        let visibleOccurrences = occurrences.filter {
            TimetableDisplaySettings.shouldDisplay($0, hideRemoteCourses: hideRemoteCourses)
        }
        var weekMap: [Int: [Int: [CourseBlock]]] = [:]
        if !visibleOccurrences.isEmpty {
            var occByWeek: [Int: [CourseOccurrence]] = [:]
            for occ in visibleOccurrences {
                for week in occ.weeks where TimetableDates.weeks.contains(week) {
                    occByWeek[week, default: []].append(occ)
                }
            }
            for (week, weekOccs) in occByWeek {
                let blocks = weekOccs.courseBlocks()
                var dayMap: [Int: [CourseBlock]] = [:]
                for block in blocks {
                    dayMap[block.day, default: []].append(block)
                }
                weekMap[week] = dayMap
            }
        }
        self.blocksByWeekAndDay = weekMap

        var examMap: [Date: [IndexedOfficialExam]] = [:]
        for exam in officialExams {
            guard let examDay = exam.dayDate(in: calendar),
                  let start = exam.startDate(in: calendar) else {
                continue
            }
            let dayStart = calendar.startOfDay(for: examDay)
            let end = exam.endDate(in: calendar)
            examMap[dayStart, default: []].append(IndexedOfficialExam(exam: exam, start: start, end: end))
        }
        self.officialExamsByDay = examMap

        var dayItemsMap: [Date: [ScheduleItem]] = [:]
        var multiDay: [ScheduleItem] = []

        for item in items {
            if item.kind.isDeadlineBased {
                var ddlDay: Date?
                if let ddl = item.resolvedDeadline {
                    let day = calendar.startOfDay(for: ddl)
                    ddlDay = day
                    dayItemsMap[day, default: []].append(item)
                }
                if item.kind == .onlineExam, let start = item.startDate {
                    let startDay = calendar.startOfDay(for: start)
                    if startDay != ddlDay {
                        dayItemsMap[startDay, default: []].append(item)
                    }
                }
                continue
            }

            guard let start = item.startDate else {
                if let end = item.endDate {
                    let day = calendar.startOfDay(for: end)
                    dayItemsMap[day, default: []].append(item)
                }
                continue
            }

            if item.isAllDay {
                let startDay = calendar.startOfDay(for: start)
                let endDay = calendar.startOfDay(for: max(start, item.endDate ?? start))
                if startDay == endDay {
                    dayItemsMap[startDay, default: []].append(item)
                } else {
                    multiDay.append(item)
                }
                continue
            }

            let end = max(start, item.endDate ?? start)
            let startDay = calendar.startOfDay(for: start)
            if end == start {
                dayItemsMap[startDay, default: []].append(item)
            } else if let nextDayStart = calendar.date(byAdding: .day, value: 1, to: startDay), end <= nextDayStart {
                dayItemsMap[startDay, default: []].append(item)
            } else {
                multiDay.append(item)
            }
        }

        self.itemsByDay = dayItemsMap
        self.multiDayItems = multiDay

        var activeDaySet = Set<Date>()
        for (week, dayMap) in weekMap where TimetableDates.weeks.contains(week) {
            for (weekday, blocks) in dayMap where !blocks.isEmpty {
                let offsetDays = (week - 1) * 7 + (weekday - 1)
                if let day = calendar.date(byAdding: .day, value: offsetDays, to: normalizedWeekOneMonday) {
                    activeDaySet.insert(calendar.startOfDay(for: day))
                }
            }
        }
        for (day, exams) in examMap where !exams.isEmpty {
            activeDaySet.insert(day)
        }
        for (day, dayItems) in dayItemsMap where !dayItems.isEmpty {
            activeDaySet.insert(day)
        }
        for item in multiDay {
            guard let start = item.startDate else { continue }
            let startDay = calendar.startOfDay(for: start)
            let rawEnd = max(start, item.endDate ?? start)
            let endDay = calendar.startOfDay(for: rawEnd)
            let spanDays = max(0, min(365, calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0))
            for offset in 0...spanDays {
                guard let day = calendar.date(byAdding: .day, value: offset, to: startDay) else { continue }
                let normalized = calendar.startOfDay(for: day)
                if item.occurs(on: normalized, in: calendar) {
                    activeDaySet.insert(normalized)
                }
            }
        }
        self.activeDays = activeDaySet.sorted()
    }

    func exactRowIndex(for date: Date, calendar: Calendar = ExamRecord.campusCalendar) -> Int? {
        guard !activeDays.isEmpty else { return nil }
        let target = calendar.startOfDay(for: date)
        var low = 0
        var high = activeDays.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let midDay = activeDays[mid]
            if midDay == target {
                return mid
            } else if midDay < target {
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return nil
    }

    func targetRowIndex(for date: Date, calendar: Calendar = ExamRecord.campusCalendar) -> Int? {
        guard !activeDays.isEmpty else { return nil }
        let target = calendar.startOfDay(for: date)
        var low = 0
        var high = activeDays.count
        while low < high {
            let mid = (low + high) / 2
            if activeDays[mid] < target {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low < activeDays.count ? low : activeDays.count - 1
    }

    func hasActivity(on date: Date, calendar: Calendar = ExamRecord.campusCalendar) -> Bool {
        let dayStart = calendar.startOfDay(for: date)
        let weekday = ScheduleAggregator.isoWeekday(of: dayStart, in: calendar)
        let week = ScheduleAggregator.weekIndex(of: dayStart, monday: weekOneMonday, in: calendar)

        if TimetableDates.weeks.contains(week),
           let dayBlocks = blocksByWeekAndDay[week]?[weekday],
           !dayBlocks.isEmpty {
            return true
        }
        if let exams = officialExamsByDay[dayStart], !exams.isEmpty {
            return true
        }
        if let dayItems = itemsByDay[dayStart], !dayItems.isEmpty {
            return true
        }
        return multiDayItems.contains { $0.occurs(on: dayStart, in: calendar) }
    }

    func daySchedule(for date: Date, calendar: Calendar = ExamRecord.campusCalendar) -> ScheduleAggregator.DaySchedule {
        let dayStart = calendar.startOfDay(for: date)
        let weekday = ScheduleAggregator.isoWeekday(of: dayStart, in: calendar)
        let week = ScheduleAggregator.weekIndex(of: dayStart, monday: weekOneMonday, in: calendar)

        var timeline: [ScheduleAggregator.DayEntry] = []

        if TimetableDates.weeks.contains(week),
           let dayBlocks = blocksByWeekAndDay[week]?[weekday] {
            timeline.reserveCapacity(dayBlocks.count)
            for block in dayBlocks {
                let interval = ScheduleAggregator.courseInterval(
                    for: block,
                    on: dayStart,
                    periodSchedule: periodSchedule,
                    in: calendar
                )
                timeline.append(.course(block, start: interval.start, end: interval.end))
            }
        }

        if let exams = officialExamsByDay[dayStart] {
            for entry in exams {
                timeline.append(.officialExam(entry.exam, start: entry.start, end: entry.end))
            }
        }

        var pinned: [ScheduleItem] = []

        func appendItem(_ item: ScheduleItem) {
            if item.timelineMoment(on: dayStart, in: calendar) != nil {
                timeline.append(.item(item))
            } else {
                pinned.append(item)
            }
        }

        if let dayItems = itemsByDay[dayStart] {
            for item in dayItems {
                appendItem(item)
            }
        }
        for item in multiDayItems where item.occurs(on: dayStart, in: calendar) {
            appendItem(item)
        }

        if pinned.count > 1 {
            pinned.sort { lhs, rhs in
                if lhs.isCompleted != rhs.isCompleted {
                    return !lhs.isCompleted
                }
                let leftTime = lhs.effectiveDeadline ?? .distantFuture
                let rightTime = rhs.effectiveDeadline ?? .distantFuture
                if leftTime != rightTime { return leftTime < rightTime }
                return lhs.title < rhs.title
            }
        }

        if timeline.count > 1 {
            timeline.sort { lhs, rhs in
                let leftDate = lhs.sortDate(on: dayStart, in: calendar)
                let rightDate = rhs.sortDate(on: dayStart, in: calendar)
                if leftDate != rightDate {
                    return leftDate < rightDate
                }
                return lhs.id < rhs.id
            }
        }

        return ScheduleAggregator.DaySchedule(date: dayStart, pinnedItems: pinned, timelineEntries: timeline)
    }

    func estimatedRowHeight(for date: Date, calendar: Calendar = ExamRecord.campusCalendar) -> CGFloat {
        let dayStart = calendar.startOfDay(for: date)
        let weekday = ScheduleAggregator.isoWeekday(of: dayStart, in: calendar)
        let week = ScheduleAggregator.weekIndex(of: dayStart, monday: weekOneMonday, in: calendar)

        var timelineCount = 0
        var pinnedCount = 0

        if TimetableDates.weeks.contains(week),
           let dayBlocks = blocksByWeekAndDay[week]?[weekday] {
            timelineCount += dayBlocks.count
        }
        if let exams = officialExamsByDay[dayStart] {
            timelineCount += exams.count
        }
        if let dayItems = itemsByDay[dayStart] {
            for item in dayItems {
                if item.timelineMoment(on: dayStart, in: calendar) != nil {
                    timelineCount += 1
                } else {
                    pinnedCount += 1
                }
            }
        }
        for item in multiDayItems where item.occurs(on: dayStart, in: calendar) {
            if item.timelineMoment(on: dayStart, in: calendar) != nil {
                timelineCount += 1
            } else {
                pinnedCount += 1
            }
        }

        if pinnedCount == 0 && timelineCount == 0 {
            return 72
        }
        return CGFloat(64 + pinnedCount * 68 + timelineCount * 74)
    }
}

/// 课程建议匹配排序器：精确/前缀/包含匹配课程名及标题命中课程置顶。
enum ScheduleCourseMatcher {
    static func ranked(candidates: [String], courseName: String, title: String = "") -> [String] {
        var seen = Set<String>()
        let unique = candidates
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }

        let queryCourse = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let queryTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)

        return unique.sorted { lhs, rhs in
            let lRank = matchRank(candidate: lhs, queryCourse: queryCourse, queryTitle: queryTitle)
            let rRank = matchRank(candidate: rhs, queryCourse: queryCourse, queryTitle: queryTitle)
            if lRank != rRank { return lRank < rRank }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
    }

    private static func matchRank(candidate: String, queryCourse: String, queryTitle: String) -> Int {
        let lowCandidate = candidate.lowercased()
        let lowCourse = queryCourse.lowercased()
        if !lowCourse.isEmpty {
            if lowCandidate == lowCourse { return 0 }
            if lowCandidate.hasPrefix(lowCourse) || lowCourse.hasPrefix(lowCandidate) { return 1 }
            if lowCandidate.contains(lowCourse) || lowCourse.contains(lowCandidate) { return 2 }
        }
        let lowTitle = queryTitle.lowercased()
        if !lowTitle.isEmpty {
            if lowTitle.contains(lowCandidate) || (lowCandidate.count >= 2 && lowCandidate.contains(lowTitle)) {
                return 3
            }
        }
        return 4
    }
}
