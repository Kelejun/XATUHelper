import Foundation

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
    var source: ScheduleItemSource = .manual
    var externalID: String? = nil
    var sourceURL: String? = nil
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    /// 实际生效的截止时间：优先显式截止时间，其次由“基准时刻 + 同步时相对剩余时间”推算。
    var resolvedDeadline: Date? {
        if let deadline { return deadline }
        if let anchor = deadlineAnchor, let remaining = remainingSecondsAtSync {
            return anchor.addingTimeInterval(remaining)
        }
        return nil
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
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "M月d日 HH:mm"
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
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"

        let hmFormatter = DateFormatter()
        hmFormatter.calendar = calendar
        hmFormatter.timeZone = calendar.timeZone
        hmFormatter.locale = Locale(identifier: "en_US_POSIX")
        hmFormatter.dateFormat = "HH:mm"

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
}

/// 日程页面展示模式。
enum ScheduleDisplayMode: String, CaseIterable, Hashable, Identifiable {
    case day
    case deadlines

    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "日程"
        case .deadlines: return "DDL"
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
            if item.kind.isDeadlineBased {
                // 当天有明确同日开放+结束时间段的线上考试也可进时间线，其余 DDL 置顶展示
                if item.kind == .onlineExam,
                   let start = item.startDate,
                   let end = item.resolvedDeadline,
                   calendar.isDate(start, inSameDayAs: dayStart),
                   calendar.isDate(end, inSameDayAs: dayStart),
                   end > start {
                    timeline.append(.item(item))
                } else {
                    pinned.append(item)
                }
            } else if item.isAllDay || item.startDate == nil {
                pinned.append(item)
            } else {
                timeline.append(.item(item))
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
            if lhs.sortDate != rhs.sortDate {
                return lhs.sortDate < rhs.sortDate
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
        !daySchedule(
            for: date,
            occurrences: occurrences,
            weekOneMonday: weekOneMonday,
            periodSchedule: periodSchedule,
            hideRemoteCourses: hideRemoteCourses,
            officialExams: officialExams,
            items: items,
            calendar: calendar
        ).isEmpty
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

    /// 获取最近一场未结束、未完成的考试（教务考试 + 自建/线上考试）。
    static func nextUpcomingExam(
        officialExams: [ExamRecord],
        scheduleItems: [ScheduleItem],
        now: Date = Date(),
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> ExamDisplayItem? {
        mergedExamItems(officialExams: officialExams, scheduleItems: scheduleItems, calendar: calendar)
            .filter { item in
                guard !item.isEnded(at: now, in: calendar) else { return false }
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
