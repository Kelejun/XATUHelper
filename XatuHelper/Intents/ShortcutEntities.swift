import AppIntents
import Foundation

enum ShortcutError: Swift.Error, CustomLocalizedStringResourceConvertible {
    case notLoggedIn
    case noDormConfigured
    case missingCustomDate

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notLoggedIn:
            return "请先打开 XATune 登录账号。"
        case .noDormConfigured:
            return "还没有绑定宿舍，请先在 XATune 的电费页面选择宿舍。"
        case .missingCustomDate:
            return "请选择要查询的日期。"
        }
    }
}

enum ScheduleDayOption: String, AppEnum {
    case today
    case tomorrow
    case custom

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "查询日期"

    static var caseDisplayRepresentations: [ScheduleDayOption: DisplayRepresentation] = [
        .today: "今天",
        .tomorrow: "明天",
        .custom: "指定日期"
    ]

    func resolveDate(customDate: Date?, now: Date = Date(), calendar: Calendar = ShortcutDataReader.campusCalendar) throws -> Date {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .today:
            return today
        case .tomorrow:
            return calendar.date(byAdding: .day, value: 1, to: today) ?? today
        case .custom:
            guard let customDate else { throw ShortcutError.missingCustomDate }
            return calendar.startOfDay(for: customDate)
        }
    }
}

enum NextCourseScopeOption: String, AppEnum {
    case todayOnly
    case nextSevenDays

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "查找范围"

    static var caseDisplayRepresentations: [NextCourseScopeOption: DisplayRepresentation] = [
        .todayOnly: "仅今天",
        .nextSevenDays: "未来 7 天"
    ]

    var searchDays: Int {
        switch self {
        case .todayOnly: return 1
        case .nextSevenDays: return 7
        }
    }
}

enum CampusDestinationOption: String, AppEnum {
    case home
    case timetable
    case exam
    case grade
    case plan
    case electricity
    case calendar
    case checkin
    case leave
    case netfee
    case ehall
    case jwgl

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "校园页面"

    static var caseDisplayRepresentations: [CampusDestinationOption: DisplayRepresentation] = [
        .home: DisplayRepresentation(title: "首页", image: .init(systemName: "house")),
        .timetable: DisplayRepresentation(title: "课程表", image: .init(systemName: "calendar")),
        .exam: DisplayRepresentation(title: "考试安排", image: .init(systemName: "calendar.badge.clock")),
        .grade: DisplayRepresentation(title: "成绩", image: .init(systemName: "chart.bar.xaxis")),
        .plan: DisplayRepresentation(title: "学业完成情况", image: .init(systemName: "graduationcap")),
        .electricity: DisplayRepresentation(title: "宿舍电费", image: .init(systemName: "bolt")),
        .calendar: DisplayRepresentation(title: "校历", image: .init(systemName: "calendar.badge.checkmark")),
        .checkin: DisplayRepresentation(title: "每日签到", image: .init(systemName: "checkmark.seal")),
        .leave: DisplayRepresentation(title: "请销假", image: .init(systemName: "doc.text")),
        .netfee: DisplayRepresentation(title: "校园网充值", image: .init(systemName: "wifi")),
        .ehall: DisplayRepresentation(title: "一网通办", image: .init(systemName: "square.grid.2x2")),
        .jwgl: DisplayRepresentation(title: "教务系统", image: .init(systemName: "graduationcap"))
    ]

    var campusPage: CampusPage {
        switch self {
        case .home: return .home
        case .timetable: return .timetable
        case .exam: return .exam
        case .grade: return .grade
        case .plan: return .plan
        case .electricity: return .electricity
        case .calendar: return .calendar
        case .checkin: return .checkin
        case .leave: return .leave
        case .netfee: return .netfee
        case .ehall: return .ehall
        case .jwgl: return .jwgl
        }
    }
}

// MARK: - AppEntities

struct DayScheduleEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "课表概览"
    static var defaultQuery = DayScheduleQuery()

    var id: String

    @Property(title: "日期")
    var date: Date

    @Property(title: "教学周")
    var weekNumber: Int

    @Property(title: "星期")
    var weekdayLabel: String

    @Property(title: "是否有课")
    var hasClass: Bool

    @Property(title: "课程数")
    var courseCount: Int

    @Property(title: "考试数")
    var examCount: Int

    @Property(title: "最早开始时间")
    var firstStartTime: Date?

    @Property(title: "最早开始时间文本")
    var firstStartText: String?

    @Property(title: "第一节课节次")
    var firstPeriod: Int?

    @Property(title: "第一节课名称")
    var firstTitle: String?

    @Property(title: "第一节课地点")
    var firstLocation: String?

    @Property(title: "最晚结束时间")
    var lastEndTime: Date?

    @Property(title: "文字摘要")
    var summaryText: String

    var displayRepresentation: DisplayRepresentation {
        let subtitle: LocalizedStringResource
        if hasClass, let time = firstStartText, let title = firstTitle {
            subtitle = "\(time) \(title)"
        } else if hasClass, let title = firstTitle {
            subtitle = "\(title)"
        } else {
            subtitle = "无课程安排"
        }
        return DisplayRepresentation(
            title: "\(id) \(weekdayLabel)",
            subtitle: subtitle,
            image: .init(systemName: hasClass ? "calendar.badge.clock" : "calendar")
        )
    }

    init(schedule: ShortcutDaySchedule) {
        self.id = schedule.id
        self.date = schedule.date
        self.weekNumber = schedule.weekNumber
        self.weekdayLabel = schedule.weekdayLabel
        self.hasClass = schedule.hasClass
        self.courseCount = schedule.courseCount
        self.examCount = schedule.examCount
        self.firstStartTime = schedule.firstStartTime
        self.firstStartText = schedule.firstStartText
        self.firstPeriod = schedule.firstPeriod
        self.firstTitle = schedule.firstTitle
        self.firstLocation = schedule.firstLocation
        self.lastEndTime = schedule.lastEndTime
        self.summaryText = schedule.summaryText
    }
}

struct DayScheduleQuery: EntityQuery {
    @Dependency
    var app: AppState

    func entities(for identifiers: [String]) async throws -> [DayScheduleEntity] {
        let input = await MainActor.run { app.shortcutScheduleInput }
        guard let input else { return [] }
        let now = Date()
        return identifiers.compactMap { id in
            guard let date = ShortcutDataReader.parseDayKey(id) else { return nil }
            let schedule = ShortcutDataReader.daySchedule(on: date, in: input, at: now)
            return DayScheduleEntity(schedule: schedule)
        }
    }

    func suggestedEntities() async throws -> [DayScheduleEntity] {
        let input = await MainActor.run { app.shortcutScheduleInput }
        guard let input else { return [] }
        let now = Date()
        let calendar = ShortcutDataReader.campusCalendar
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        return [today, tomorrow].map {
            DayScheduleEntity(schedule: ShortcutDataReader.daySchedule(on: $0, in: input, at: now))
        }
    }
}

struct CourseItemEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "课程"
    static var defaultQuery = CourseItemQuery()

    var id: String

    @Property(title: "课程名称")
    var name: String

    @Property(title: "教室")
    var room: String

    @Property(title: "完整教室")
    var fullRoom: String

    @Property(title: "授课教师")
    var teacher: String

    @Property(title: "节次")
    var periodsText: String

    @Property(title: "开始节次")
    var startPeriod: Int

    @Property(title: "结束节次")
    var endPeriod: Int

    @Property(title: "开始时间")
    var startTime: Date

    @Property(title: "结束时间")
    var endTime: Date

    @Property(title: "正在上课")
    var isInProgress: Bool

    @Property(title: "距开始分钟数")
    var minutesUntilStart: Int

    @Property(title: "距结束分钟数")
    var minutesUntilEnd: Int

    var displayRepresentation: DisplayRepresentation {
        let timeText = "\(ShortcutDataReader.clockText(for: startTime))-\(ShortcutDataReader.clockText(for: endTime))"
        let subtitle = room.isEmpty ? timeText : "\(timeText) · \(room)"
        return DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(subtitle)",
            image: .init(systemName: "book.closed")
        )
    }

    init(course: ShortcutCourseItem) {
        self.id = course.id
        self.name = course.name
        self.room = course.room
        self.fullRoom = course.fullRoom
        self.teacher = course.teacher
        self.periodsText = course.periodsText
        self.startPeriod = course.startPeriod
        self.endPeriod = course.endPeriod
        self.startTime = course.startTime
        self.endTime = course.endTime
        self.isInProgress = course.isInProgress
        self.minutesUntilStart = course.minutesUntilStart
        self.minutesUntilEnd = course.minutesUntilEnd
    }
}

struct CourseItemQuery: EntityQuery {
    @Dependency
    var app: AppState

    func entities(for identifiers: [String]) async throws -> [CourseItemEntity] {
        let input = await MainActor.run { app.shortcutScheduleInput }
        guard let input else { return [] }
        let now = Date()
        var results: [CourseItemEntity] = []
        for id in identifiers {
            let parts = id.split(separator: "|", maxSplits: 1)
            guard parts.count == 2,
                  let date = ShortcutDataReader.parseDayKey(String(parts[0])) else { continue }
            let dayCourses = ShortcutDataReader.courses(on: date, in: input, at: now, includeRemote: true)
            if let found = dayCourses.first(where: { $0.id == id }) {
                results.append(CourseItemEntity(course: found))
            }
        }
        return results
    }

    func suggestedEntities() async throws -> [CourseItemEntity] {
        let input = await MainActor.run { app.shortcutScheduleInput }
        guard let input else { return [] }
        let now = Date()
        return ShortcutDataReader.courses(on: now, in: input, at: now).map(CourseItemEntity.init)
    }
}

struct ExamItemEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "考试"
    static var defaultQuery = ExamItemQuery()

    var id: String

    @Property(title: "课程名称")
    var courseName: String

    @Property(title: "考试名称")
    var examName: String

    @Property(title: "开始时间")
    var startTime: Date?

    @Property(title: "结束时间")
    var endTime: Date?

    @Property(title: "考试时间文本")
    var timeText: String

    @Property(title: "考场")
    var room: String

    @Property(title: "座位号")
    var seat: String

    @Property(title: "倒计时天数")
    var daysUntil: Int?

    var displayRepresentation: DisplayRepresentation {
        let detail = [timeText, room, seat.isEmpty ? "" : "座位 \(seat)"]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        return DisplayRepresentation(
            title: "\(courseName)",
            subtitle: "\(detail)",
            image: .init(systemName: "calendar.badge.clock")
        )
    }

    init(exam: ShortcutExamItem) {
        self.id = exam.id
        self.courseName = exam.courseName
        self.examName = exam.examName
        self.startTime = exam.startTime
        self.endTime = exam.endTime
        self.timeText = exam.timeText
        self.room = exam.displayRoom
        self.seat = exam.displaySeat ?? ""
        self.daysUntil = exam.daysUntil
    }
}

struct ExamItemQuery: EntityQuery {
    @Dependency
    var app: AppState

    func entities(for identifiers: [String]) async throws -> [ExamItemEntity] {
        let input = await MainActor.run { app.shortcutScheduleInput }
        guard let input else { return [] }
        let now = Date()
        let set = Set(identifiers)
        return input.exams
            .filter { set.contains($0.id) }
            .map { exam in
                let item = ShortcutExamItem(
                    id: exam.id,
                    courseName: exam.course,
                    examName: exam.name,
                    startTime: exam.startDate(in: ShortcutDataReader.campusCalendar),
                    endTime: exam.endDate(in: ShortcutDataReader.campusCalendar),
                    hasKnownStartTime: exam.startMinutes != nil,
                    timeText: exam.time.trimmingCharacters(in: .whitespacesAndNewlines),
                    room: exam.room,
                    seat: exam.seat,
                    daysUntil: exam.daysUntil(from: now, in: ShortcutDataReader.campusCalendar)
                )
                return ExamItemEntity(exam: item)
            }
    }

    func suggestedEntities() async throws -> [ExamItemEntity] {
        let input = await MainActor.run { app.shortcutScheduleInput }
        guard let input else { return [] }
        let now = Date()
        guard let next = ShortcutDataReader.nextExam(in: input, at: now) else { return [] }
        return [ExamItemEntity(exam: next)]
    }
}

struct ElectricityStatusEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "宿舍电费"
    static var defaultQuery = ElectricityStatusQuery()

    var id: String

    @Property(title: "余额")
    var balance: Double?

    @Property(title: "单位")
    var unit: String

    @Property(title: "余额文本")
    var balanceText: String

    @Property(title: "宿舍名称")
    var roomName: String

    @Property(title: "余额偏低")
    var isLowBalance: Bool

    @Property(title: "更新时间")
    var updatedAt: Date?

    @Property(title: "本次刷新成功")
    var refreshedNow: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(roomName)",
            subtitle: "\(balanceText)",
            image: .init(systemName: "bolt.fill")
        )
    }

    init(
        id: String = "current",
        balance: Double?,
        unit: String,
        balanceText: String,
        roomName: String,
        isLowBalance: Bool,
        updatedAt: Date?,
        refreshedNow: Bool
    ) {
        self.id = id
        self.balance = balance
        self.unit = unit
        self.balanceText = balanceText
        self.roomName = roomName
        self.isLowBalance = isLowBalance
        self.updatedAt = updatedAt
        self.refreshedNow = refreshedNow
    }
}

struct ElectricityStatusQuery: EntityQuery {
    @Dependency
    var app: AppState

    func entities(for identifiers: [String]) async throws -> [ElectricityStatusEntity] {
        guard let current = await MainActor.run(body: { app.currentElectricityStatusEntity(refreshedNow: false) }) else {
            return []
        }
        return identifiers.contains(current.id) ? [current] : []
    }

    func suggestedEntities() async throws -> [ElectricityStatusEntity] {
        guard let current = await MainActor.run(body: { app.currentElectricityStatusEntity(refreshedNow: false) }) else {
            return []
        }
        return [current]
    }
}

@MainActor
extension AppState {
    var shortcutScheduleInput: ShortcutScheduleInput? {
        guard isLoggedIn else { return nil }
        let includeOnline = ScheduleDisplaySettings.includeOnlineExamInNextExam
        let mergedExams = ScheduleAggregator.mergedExamItems(
            officialExams: activeOfficialExams,
            scheduleItems: scheduleItems
        ).compactMap { item -> ExamRecord? in
            guard includeOnline || !item.isOnline else { return nil }
            return item.exam
        }
        return ShortcutScheduleInput(
            occurrences: reminderOccurrences,
            weekOneMonday: reminderMonday,
            exams: mergedExams
        )
    }

    func currentElectricityStatusEntity(refreshedNow: Bool) -> ElectricityStatusEntity? {
        guard isCampusMode, isLoggedIn, let dorm else { return nil }
        let unit = electricityUnit
        let cleaned = electricityBalance?
            .replacingOccurrences(of: "¥", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let numeric = cleaned.flatMap(Double.init)
        let balanceText: String
        if let numeric {
            balanceText = String(format: "%.2f %@", numeric, unit)
        } else if let raw = cleaned, !raw.isEmpty {
            balanceText = "\(raw) \(unit)"
        } else {
            balanceText = "暂无数据"
        }
        return ElectricityStatusEntity(
            id: dorm.roomID.isEmpty ? "current" : dorm.roomID,
            balance: numeric,
            unit: unit,
            balanceText: balanceText,
            roomName: dorm.displayName,
            isLowBalance: isLowBalance,
            updatedAt: electricityCheckedAt,
            refreshedNow: refreshedNow
        )
    }
}
