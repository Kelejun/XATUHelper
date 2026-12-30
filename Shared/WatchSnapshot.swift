import Foundation

/// Phone-authored, dated data. The watch never contacts campus services.
struct WatchSnapshot: Codable, Equatable {
    static let schemaVersion = 1
    var schema = schemaVersion
    var generatedAt: Date
    var accountID: String
    var loggedIn: Bool
    var isStandaloneMode: Bool? = nil
    var isGraduateMode: Bool? = nil
    var canUseCAS: Bool? = nil
    var semester: String
    var weekOneMonday: Date
    var timetableUpdatedAt: Date?
    var examsUpdatedAt: Date?
    var scheduleUpdatedAt: Date? = nil
    var lessons: [Lesson]
    var exams: [Exam]
    var scheduleEntries: [ScheduleEntry]? = nil
    var balance: String?
    var balanceUnit: String? = nil
    var balanceUpdatedAt: Date?
    var roomName: String?
    var holidays: [Holiday]

    var isStandalone: Bool {
        isStandaloneMode == true
    }

    var isGraduate: Bool {
        isGraduateMode == true
    }

    var supportsElectricity: Bool {
        !isStandalone && (canUseCAS ?? !isGraduate)
    }

    var supportsHoliday: Bool {
        !isStandalone
    }

    var resolvedScheduleEntries: [ScheduleEntry] {
        scheduleEntries ?? []
    }

    var isLowBalance: Bool {
        guard let text = balance else { return false }
        let cleaned = text.replacingOccurrences(of: "¥", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(cleaned) else { return false }
        return value < 10
    }

    var resolvedBalanceUnit: String {
        balanceUnit == "元" ? "元" : "度"
    }

    var electricityBalanceLabel: String {
        resolvedBalanceUnit == "元" ? "剩余金额" : "剩余电量"
    }

    enum ScheduleKind: String, Codable, CaseIterable, Hashable {
        case event
        case homework
        case customExam
        case onlineExam
        case onlineStudy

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

        var isDeadlineBased: Bool {
            switch self {
            case .homework, .onlineExam, .onlineStudy: return true
            case .event, .customExam: return false
            }
        }

        var supportsCompletion: Bool {
            isDeadlineBased
        }

        var isExamKind: Bool {
            self == .customExam || self == .onlineExam
        }
    }

    struct ScheduleEntry: Codable, Identifiable, Hashable {
        var id: String
        var kind: ScheduleKind
        var typeLabel: String
        var title: String
        var courseName: String = ""
        var startDate: Date? = nil
        var endDate: Date? = nil
        var deadline: Date? = nil
        var isAllDay: Bool = false
        var location: String = ""
        var seat: String = ""
        var durationMinutes: Int? = nil
        var remainingTaskCount: Int? = nil
        var note: String = ""
        var isCompleted: Bool = false
        var completedAt: Date? = nil
        var isFromChaoxing: Bool = false
        var updatedAt: Date = .distantPast

        var remainingTaskLabel: String? {
            guard kind == .onlineStudy, let count = remainingTaskCount, count >= 0 else { return nil }
            return "剩余 \(count) 个任务点"
        }

        var effectiveDeadline: Date? {
            deadline ?? endDate ?? startDate
        }

        var displayLocation: String? {
            let trimmed = location.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        var displaySeat: String? {
            let trimmed = seat.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        var displayCourseName: String? {
            let trimmed = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        var displayNote: String? {
            let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        func occurs(on day: Date, in calendar: Calendar = WatchSnapshot.campusCalendar) -> Bool {
            let dayStart = calendar.startOfDay(for: day)
            guard let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
                return false
            }

            if kind.isDeadlineBased {
                if let ddl = deadline, dayStart <= ddl && ddl < nextDayStart {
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

        func timelineMoment(
            on dayStart: Date,
            in calendar: Calendar = WatchSnapshot.campusCalendar
        ) -> (sortDate: Date, endDate: Date?, secondaryLabel: String?)? {
            guard let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
                return nil
            }

            if kind.isDeadlineBased {
                if kind == .onlineExam,
                   let start = startDate,
                   let ddl = deadline,
                   dayStart <= start && start < nextDayStart,
                   dayStart <= ddl && ddl < nextDayStart,
                   ddl > start {
                    return (sortDate: start, endDate: ddl, secondaryLabel: nil)
                }
                if let ddl = deadline, dayStart <= ddl && ddl < nextDayStart {
                    return (sortDate: ddl, endDate: ddl, secondaryLabel: "截止")
                }
                if kind == .onlineExam, let start = startDate, dayStart <= start && start < nextDayStart {
                    return (sortDate: start, endDate: start, secondaryLabel: "开放")
                }
                return nil
            }

            if isAllDay { return nil }
            guard let start = startDate else { return nil }
            let end = endDate.map { max(start, $0) }
            return (sortDate: start, endDate: end, secondaryLabel: nil)
        }
    }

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

    enum DayTimelineItem: Identifiable, Hashable {
        case lesson(Lesson)
        case exam(Exam)
        case schedule(ScheduleEntry, sortDate: Date, endDate: Date?, secondaryLabel: String?)

        var id: String {
            switch self {
            case .lesson(let lesson): return "lesson-\(lesson.id)"
            case .exam(let exam): return "exam-\(exam.id)"
            case .schedule(let entry, _, _, _): return "schedule-\(entry.id)"
            }
        }

        var sortDate: Date {
            switch self {
            case .lesson(let lesson): return lesson.start
            case .exam(let exam): return exam.start
            case .schedule(_, let sortDate, _, _): return sortDate
            }
        }

        var endDate: Date? {
            switch self {
            case .lesson(let lesson): return lesson.end
            case .exam(let exam): return exam.end
            case .schedule(_, _, let endDate, _): return endDate
            }
        }

        func isEnded(at now: Date) -> Bool {
            switch self {
            case .lesson(let lesson):
                return lesson.end <= now
            case .exam(let exam):
                return exam.end <= now
            case .schedule(let entry, let sortDate, let endDate, _):
                if entry.kind.supportsCompletion && entry.isCompleted { return true }
                return (endDate ?? sortDate) <= now
            }
        }
    }

    struct DaySchedule: Equatable {
        var date: Date
        var pinnedItems: [ScheduleEntry]
        var timelineItems: [DayTimelineItem]

        var isEmpty: Bool {
            pinnedItems.isEmpty && timelineItems.isEmpty
        }

        var totalCount: Int {
            pinnedItems.count + timelineItems.count
        }
    }

    struct Lesson: Codable, Identifiable, Hashable {
        var id: String
        var name: String
        var room: String
        var fullRoom: String
        var teacher: String
        var periods: String
        var start: Date
        var end: Date
        var colorIndex: Int? = nil
    }

    struct Exam: Codable, Identifiable, Hashable {
        var id: String
        var name: String
        var start: Date
        /// Unknown end times stay visible until the end of the examination day.
        var end: Date
        var time: String
        var room: String
        var seat: String
        var note: String
        var hasStartTime: Bool? = nil
        var isOnline: Bool? = nil
        var isCustom: Bool? = nil

        var knowsStartTime: Bool {
            if let hasStartTime { return hasStartTime }
            return time.range(of: #"\d{1,2}\s*[:：]\s*\d{2}"#, options: .regularExpression) != nil
        }

        var displayRoom: String {
            let location = room.trimmingCharacters(in: .whitespacesAndNewlines)
            return location.isEmpty ? "考场待定" : location
        }

        var displaySeat: String? {
            let value = seat.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
    }

    struct Holiday: Codable, Identifiable, Equatable {
        var id: String
        var title: String
        var date: Date
    }

    static var campusCalendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        value.locale = Locale(identifier: "zh_CN")
        return value
    }

    static var empty: Self {
        Self(generatedAt: .distantPast, accountID: "", loggedIn: false, semester: "",
             weekOneMonday: .distantPast, lessons: [], exams: [], holidays: [])
    }

    func lessons(on date: Date) -> [Lesson] {
        guard loggedIn else { return [] }
        return lessons.filter { Self.campusCalendar.isDate($0.start, inSameDayAs: date) }
            .sorted { $0.start < $1.start }
    }

    func currentLesson(at date: Date) -> Lesson? {
        guard loggedIn else { return nil }
        return lessons.filter { $0.start <= date && date < $0.end }.min { $0.end < $1.end }
    }

    func nextLesson(at date: Date) -> Lesson? {
        guard loggedIn else { return nil }
        return lessons.filter { $0.start > date }.min { $0.start < $1.start }
    }

    func nextHomeLesson(at date: Date) -> Lesson? {
        guard let next = nextLesson(at: date),
              Self.days(from: date, to: next.start) <= 1 else { return nil }
        return next
    }

    func nextTimetableDay(after date: Date) -> Date? {
        let calendar = Self.campusCalendar
        guard loggedIn, let tomorrow = calendar.dateInterval(of: .day, for: date)?.end else { return nil }
        return lessons.lazy.map(\.start).filter { $0 >= tomorrow }.min().map { calendar.startOfDay(for: $0) }
    }

    func upcomingExams(at date: Date) -> [Exam] {
        guard loggedIn else { return [] }
        return exams.filter { $0.end > date }.sorted { $0.start < $1.start }
    }

    func todayExam(at date: Date) -> Exam? {
        upcomingExams(at: date).first { Self.campusCalendar.isDate($0.start, inSameDayAs: date) }
    }

    enum HomeExam {
        case aboveCourses(Exam), belowCourses(Exam)
    }

    func homeExam(at date: Date) -> HomeExam? {
        guard let exam = upcomingExams(at: date).first else { return nil }
        switch Self.days(from: date, to: exam.start) {
        case ...3: return .aboveCourses(exam)
        case 4...7: return .belowCourses(exam)
        default: return nil
        }
    }

    func nextHoliday(at date: Date) -> Holiday? {
        guard loggedIn else { return nil }
        let today = Self.campusCalendar.startOfDay(for: date)
        return holidays.filter { $0.date >= today }.min { $0.date < $1.date }
    }

    func week(at date: Date) -> Int {
        let days = Self.days(from: weekOneMonday, to: date)
        return days < 0 ? 0 : days / 7 + 1
    }

    static func days(from: Date, to: Date) -> Int {
        let calendar = campusCalendar
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: from),
                                       to: calendar.startOfDay(for: to)).day ?? 0
    }

    static func parseDay(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = campusCalendar
        formatter.timeZone = campusCalendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter.date(from: value)
    }

    static func clock(_ date: Date) -> String { format(date, "HH:mm") }
    static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = campusCalendar
        formatter.timeZone = campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }

    static func dayLabel(_ date: Date, relativeTo now: Date) -> String {
        switch days(from: now, to: date) {
        case 0: return "今天"
        case 1: return "明天"
        case 2: return "后天"
        default: return format(date, "M月d日")
        }
    }

    static func timetableTitle(for date: Date, relativeTo now: Date) -> String {
        let offset = days(from: now, to: date)
        switch offset {
        case 0: return "今日课表"
        case 1: return "明日课表"
        case 2: return "后天课表"
        default:
            let weekdayFromMonday = (campusCalendar.component(.weekday, from: now) + 5) % 7
            let daysUntilMonday = 7 - weekdayFromMonday
            if offset < daysUntilMonday { return format(date, "EEE") + "课表" }
            if offset < daysUntilMonday + 7 { return "下" + format(date, "EEE") + "课表" }
            return format(date, "M月d日") + "课表"
        }
    }

    /// Known transitions are precomputed for complications, without a network round trip.
    func timelineDates(after date: Date, horizon: TimeInterval = 48 * 3600) -> [Date] {
        let limit = date.addingTimeInterval(horizon)
        var values = lessons.flatMap { [$0.start, $0.end] } + exams.flatMap { [$0.start, $0.end] }
        for entry in resolvedScheduleEntries where !(entry.kind.supportsCompletion && entry.isCompleted) {
            if let deadline = entry.deadline { values.append(deadline) }
            if let start = entry.startDate { values.append(start) }
            if let end = entry.endDate { values.append(end) }
        }
        let calendar = Self.campusCalendar
        for offset in 1...3 {
            if let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) {
                values.append(day)
            }
        }
        return Array(Set(values.filter { $0 > date && $0 <= limit })).sorted()
    }

    // MARK: - 日程与待办离线聚合

    func deadlineBuckets(at now: Date) -> [(urgency: DeadlineUrgency, items: [ScheduleEntry])] {
        guard loggedIn else { return [] }
        let filtered = resolvedScheduleEntries.filter { $0.kind.isDeadlineBased && !$0.isCompleted }
        let calendar = Self.campusCalendar
        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        let threeDayEnd = calendar.date(byAdding: .day, value: 4, to: todayStart) ?? todayStart
        let sevenDayEnd = calendar.date(byAdding: .day, value: 8, to: todayStart) ?? todayStart

        var grouped: [DeadlineUrgency: [ScheduleEntry]] = [:]
        for item in filtered {
            guard let ddl = item.deadline else {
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
            let sorted: [ScheduleEntry]
            if urgency == .noDeadline {
                sorted = list.sorted { lhs, rhs in
                    let lTasks = lhs.remainingTaskCount ?? -1
                    let rTasks = rhs.remainingTaskCount ?? -1
                    if lTasks != rTasks { return lTasks > rTasks }
                    if lhs.courseName != rhs.courseName { return lhs.courseName < rhs.courseName }
                    return lhs.title < rhs.title
                }
            } else {
                sorted = list.sorted { lhs, rhs in
                    let l = lhs.deadline ?? .distantFuture
                    let r = rhs.deadline ?? .distantFuture
                    return l == r ? lhs.title < rhs.title : l < r
                }
            }
            return (urgency: urgency, items: sorted)
        }
    }

    func completedDeadlines() -> [ScheduleEntry] {
        guard loggedIn else { return [] }
        return resolvedScheduleEntries
            .filter { $0.kind.isDeadlineBased && $0.isCompleted }
            .sorted { ($0.completedAt ?? $0.updatedAt) > ($1.completedAt ?? $1.updatedAt) }
    }

    func upcomingDeadlines(at now: Date, limit: Int = 6) -> [ScheduleEntry] {
        guard loggedIn else { return [] }
        let candidates = resolvedScheduleEntries
            .filter { $0.kind.isDeadlineBased && !$0.isCompleted && $0.deadline != nil }
            .sorted { lhs, rhs in
                let l = lhs.deadline ?? .distantFuture
                let r = rhs.deadline ?? .distantFuture
                return l == r ? lhs.title < rhs.title : l < r
            }
        return Array(candidates.prefix(max(0, limit)))
    }

    func urgentDeadlineSummary(at now: Date, withinDays: Int = 7) -> (overdue: Int, urgent: Int) {
        guard loggedIn else { return (0, 0) }
        let calendar = Self.campusCalendar
        let todayStart = calendar.startOfDay(for: now)
        let cutoff = calendar.date(byAdding: .day, value: withinDays + 1, to: todayStart) ?? now
        var overdue = 0
        var urgent = 0
        for item in resolvedScheduleEntries where item.kind.isDeadlineBased && !item.isCompleted {
            guard let ddl = item.deadline else { continue }
            if ddl < now {
                overdue += 1
            } else if ddl < cutoff {
                urgent += 1
            }
        }
        return (overdue, urgent)
    }

    func daySchedule(on date: Date) -> DaySchedule {
        let calendar = Self.campusCalendar
        let dayStart = calendar.startOfDay(for: date)
        guard loggedIn else {
            return DaySchedule(date: dayStart, pinnedItems: [], timelineItems: [])
        }

        let entries = resolvedScheduleEntries
        let scheduleIDs = Set(entries.map(\.id))

        var timeline: [DayTimelineItem] = lessons(on: dayStart).map { .lesson($0) }

        for exam in exams where calendar.isDate(exam.start, inSameDayAs: dayStart) {
            if exam.id.hasPrefix("schedule-") {
                let rawID = String(exam.id.dropFirst("schedule-".count))
                if scheduleIDs.contains(rawID) { continue }
            }
            timeline.append(.exam(exam))
        }

        var pinned: [ScheduleEntry] = []
        for entry in entries where entry.occurs(on: dayStart, in: calendar) {
            if let moment = entry.timelineMoment(on: dayStart, in: calendar) {
                timeline.append(.schedule(
                    entry,
                    sortDate: moment.sortDate,
                    endDate: moment.endDate,
                    secondaryLabel: moment.secondaryLabel
                ))
            } else {
                pinned.append(entry)
            }
        }

        pinned.sort { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted { return !lhs.isCompleted }
            let leftTime = lhs.effectiveDeadline ?? .distantFuture
            let rightTime = rhs.effectiveDeadline ?? .distantFuture
            if leftTime != rightTime { return leftTime < rightTime }
            return lhs.title < rhs.title
        }

        timeline.sort { lhs, rhs in
            if lhs.sortDate != rhs.sortDate { return lhs.sortDate < rhs.sortDate }
            return lhs.id < rhs.id
        }

        return DaySchedule(date: dayStart, pinnedItems: pinned, timelineItems: timeline)
    }

    func nextActiveDay(after date: Date, horizonDays: Int = 30) -> Date? {
        guard loggedIn, horizonDays >= 1 else { return nil }
        let calendar = Self.campusCalendar
        let startOfToday = calendar.startOfDay(for: date)
        for offset in 1...horizonDays {
            guard let candidate = calendar.date(byAdding: .day, value: offset, to: startOfToday) else { continue }
            if !daySchedule(on: candidate).isEmpty {
                return candidate
            }
        }
        return nil
    }

    func upcomingActiveDays(from date: Date, horizonDays: Int = 14, limit: Int = 10) -> [Date] {
        guard loggedIn, horizonDays >= 0, limit > 0 else { return [] }
        let calendar = Self.campusCalendar
        let startOfToday = calendar.startOfDay(for: date)
        var result: [Date] = []
        for offset in 0...horizonDays {
            guard let candidate = calendar.date(byAdding: .day, value: offset, to: startOfToday) else { continue }
            if !daySchedule(on: candidate).isEmpty {
                result.append(candidate)
                if result.count >= limit { break }
            }
        }
        return result
    }

    func currentOrNextTodayEvent(at date: Date) -> ScheduleEntry? {
        guard loggedIn else { return nil }
        let calendar = Self.campusCalendar
        let todayStart = calendar.startOfDay(for: date)
        let events = resolvedScheduleEntries.compactMap { entry -> (ScheduleEntry, Date, Date)? in
            guard entry.kind == .event, !entry.isAllDay, entry.occurs(on: todayStart, in: calendar),
                  let start = entry.startDate else { return nil }
            let end = max(start, entry.endDate ?? start)
            guard end > date else { return nil }
            return (entry, start, end)
        }
        if let active = events.filter({ $0.1 <= date && date < $0.2 }).min(by: { $0.2 < $1.2 }) {
            return active.0
        }
        return events.filter({ $0.1 > date }).min(by: { $0.1 < $1.1 })?.0
    }

    static func deadlineRelativeText(_ deadline: Date, relativeTo now: Date) -> String {
        if deadline < now { return "已逾期" }
        let offset = days(from: now, to: deadline)
        switch offset {
        case 0: return "今天 \(clock(deadline))"
        case 1: return "明天 \(clock(deadline))"
        case 2: return "后天 \(clock(deadline))"
        case 3...7: return "\(offset) 天后"
        default: return format(deadline, "M月d日")
        }
    }

    static func scheduleDayTitle(for date: Date, relativeTo now: Date) -> String {
        switch days(from: now, to: date) {
        case 0: return "今日日程"
        case 1: return "明日日程"
        case 2: return "后天日程"
        default:
            let weekdayFromMonday = (campusCalendar.component(.weekday, from: now) + 5) % 7
            let daysUntilMonday = 7 - weekdayFromMonday
            let offset = days(from: now, to: date)
            if offset < daysUntilMonday { return format(date, "EEE") + "日程" }
            if offset < daysUntilMonday + 7 { return "下" + format(date, "EEE") + "日程" }
            return format(date, "M月d日") + "日程"
        }
    }
}

/// Watch 发起的待办完成状态变更指令，支持离线排队并由时间戳防覆盖。
struct WatchTodoAction: Codable, Equatable, Hashable {
    var actionID: String
    var accountID: String
    var itemID: String
    var isCompleted: Bool
    var timestamp: Date
}

/// A descriptor can clear a switched/logged-out account before a large file arrives.
struct WatchSyncDescriptor: Codable, Equatable {
    var generatedAt: Date
    var accountID: String
    var loggedIn: Bool

    init(_ snapshot: WatchSnapshot) {
        generatedAt = snapshot.generatedAt
        accountID = snapshot.accountID
        loggedIn = snapshot.loggedIn
    }
}

struct WatchCache: Codable {
    var descriptor: WatchSyncDescriptor?
    var snapshot: WatchSnapshot?
    var pendingTodoActions: [WatchTodoAction]? = nil

    mutating func applyLocalTodoAction(_ action: WatchTodoAction) -> Bool {
        guard var current = snapshot, current.loggedIn, current.accountID == action.accountID else {
            return false
        }
        var entries = current.resolvedScheduleEntries
        guard let index = entries.firstIndex(where: { $0.id == action.itemID }),
              entries[index].kind.supportsCompletion else {
            return false
        }
        entries[index].isCompleted = action.isCompleted
        entries[index].completedAt = action.isCompleted ? action.timestamp : nil
        entries[index].updatedAt = action.timestamp
        current.scheduleEntries = entries
        snapshot = current

        var pending = (pendingTodoActions ?? []).filter { $0.itemID != action.itemID }
        pending.append(action)
        pendingTodoActions = pending
        return true
    }

    mutating func receive(_ incoming: WatchSyncDescriptor) -> Bool {
        guard descriptor.map({ incoming.generatedAt >= $0.generatedAt }) ?? true else { return false }
        if !incoming.loggedIn || snapshot?.accountID != incoming.accountID {
            snapshot = nil
            pendingTodoActions = nil
        }
        descriptor = incoming
        return true
    }

    mutating func receive(_ incoming: WatchSnapshot) -> Bool {
        guard incoming.schema == WatchSnapshot.schemaVersion,
              descriptor.map({ incoming.generatedAt >= $0.generatedAt }) ?? true else { return false }
        descriptor = WatchSyncDescriptor(incoming)
        guard incoming.loggedIn else {
            snapshot = nil
            pendingTodoActions = nil
            return true
        }

        var merged = incoming
        var remainingPending: [WatchTodoAction] = []
        if let pending = pendingTodoActions, !pending.isEmpty {
            var entries = merged.resolvedScheduleEntries
            for action in pending {
                guard action.accountID == merged.accountID else { continue }
                if merged.generatedAt >= action.timestamp { continue }
                if let index = entries.firstIndex(where: { $0.id == action.itemID }) {
                    if entries[index].updatedAt >= action.timestamp { continue }
                    entries[index].isCompleted = action.isCompleted
                    entries[index].completedAt = action.isCompleted ? action.timestamp : nil
                    entries[index].updatedAt = action.timestamp
                    remainingPending.append(action)
                }
            }
            if merged.scheduleEntries != nil || !entries.isEmpty {
                merged.scheduleEntries = entries
            }
        }
        pendingTodoActions = remainingPending.isEmpty ? nil : remainingPending
        snapshot = merged
        return true
    }
}
