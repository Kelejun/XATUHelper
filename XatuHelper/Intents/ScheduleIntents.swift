import AppIntents
import Foundation
import SwiftUI

struct GetDayScheduleIntent: AppIntent {
    static var title: LocalizedStringResource = "获取课表概览"
    static var description = IntentDescription("查询今天、明天或指定日期的课表概览，包含是否有课、最早开始时间、第一节课节次与教室等信息。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "日期", default: .today)
    var day: ScheduleDayOption

    @Parameter(title: "指定日期")
    var customDate: Date?

    @Parameter(title: "计入当天考试", default: true)
    var includeExams: Bool

    @Parameter(title: "计入线上课程", default: false)
    var includeRemote: Bool

    @Dependency
    var app: AppState

    static var parameterSummary: some ParameterSummary {
        When(\.$day, .equalTo, .custom) {
            Summary("获取 \(\.$customDate) 的课表概览") {
                \.$day
                \.$includeExams
                \.$includeRemote
            }
        } otherwise: {
            Summary("获取 \(\.$day) 的课表概览") {
                \.$includeExams
                \.$includeRemote
            }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<DayScheduleEntity> & ProvidesDialog & ShowsSnippetView {
        let input = await MainActor.run { app.shortcutScheduleInput }
        guard let input else {
            throw ShortcutError.notLoggedIn
        }
        let now = Date()
        let targetDate = try day.resolveDate(customDate: customDate, now: now)
        let schedule = ShortcutDataReader.daySchedule(
            on: targetDate,
            in: input,
            at: now,
            includeExams: includeExams,
            includeRemote: includeRemote
        )
        let entity = DayScheduleEntity(schedule: schedule)
        return .result(
            value: entity,
            dialog: IntentDialog(stringLiteral: schedule.summaryText),
            view: DayScheduleSnippetView(schedule: schedule)
        )
    }
}

struct GetNextCourseIntent: AppIntent {
    static var title: LocalizedStringResource = "获取当前或下一节课"
    static var description = IntentDescription("查询正在上的课程，或接下来最近的一节课及其时间、教室和倒计时。")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "查找范围", default: .todayOnly)
    var scope: NextCourseScopeOption

    @Parameter(title: "计入线上课程", default: false)
    var includeRemote: Bool

    @Dependency
    var app: AppState

    static var parameterSummary: some ParameterSummary {
        Summary("获取 \(\.$scope) 的当前或下一节课") {
            \.$includeRemote
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<CourseItemEntity?> & ProvidesDialog & ShowsSnippetView {
        let input = await MainActor.run { app.shortcutScheduleInput }
        guard let input else {
            throw ShortcutError.notLoggedIn
        }
        let now = Date()
        let course = ShortcutDataReader.nextCourse(
            in: input,
            at: now,
            searchDays: scope.searchDays,
            includeRemote: includeRemote
        )
        let dialog: String
        if let course {
            let roomPart = course.room.isEmpty ? "" : "，教室 \(course.room)"
            if course.isInProgress {
                dialog = "正在上 \(course.name)\(roomPart)，还有 \(course.minutesUntilEnd) 分钟下课。"
            } else {
                let startText = ShortcutDataReader.clockText(for: course.startTime)
                if course.minutesUntilStart < 120 {
                    dialog = "下一节是 \(startText) 的 \(course.name)\(roomPart)，还有 \(course.minutesUntilStart) 分钟开始。"
                } else {
                    dialog = "下一节是 \(startText) 的 \(course.name)\(roomPart)。"
                }
            }
        } else {
            dialog = scope == .todayOnly ? "今天剩下的时间没有课了。" : "未来 7 天没有课程安排。"
        }

        return .result(
            value: course.map(CourseItemEntity.init),
            dialog: IntentDialog(stringLiteral: dialog),
            view: NextCourseSnippetView(course: course)
        )
    }
}
