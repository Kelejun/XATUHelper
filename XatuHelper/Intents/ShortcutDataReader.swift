import Foundation

struct ShortcutScheduleInput {
    var occurrences: [CourseOccurrence]
    var weekOneMonday: Date
    var exams: [ExamRecord]
}

struct ShortcutCourseItem: Equatable, Hashable, Sendable {
    var id: String
    var courseKey: String
    var name: String
    var room: String
    var fullRoom: String
    var teacher: String
    var startPeriod: Int
    var endPeriod: Int
    var periodsText: String
    var startTime: Date
    var endTime: Date
    var isRemote: Bool
    var isInProgress: Bool
    var minutesUntilStart: Int
    var minutesUntilEnd: Int
}

struct ShortcutExamItem: Equatable, Hashable, Sendable {
    var id: String
    var courseName: String
    var examName: String
    var startTime: Date?
    var endTime: Date?
    var hasKnownStartTime: Bool
    var timeText: String
    var room: String
    var seat: String
    var daysUntil: Int?

    var displayRoom: String {
        let trimmed = room.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "考场待定" : trimmed
    }

    var displaySeat: String? {
        let trimmed = seat.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct ShortcutDaySchedule: Equatable, Hashable, Sendable {
    var id: String
    var date: Date
    var weekday: Int
    var weekdayLabel: String
    var weekNumber: Int
    var hasClass: Bool
    var courseCount: Int
    var examCount: Int
    var firstStartTime: Date?
    var firstStartText: String?
    var firstPeriod: Int?
    var firstTitle: String?
    var firstLocation: String?
    var lastEndTime: Date?
    var summaryText: String
    var courses: [ShortcutCourseItem]
    var exams: [ShortcutExamItem]
}

enum ShortcutDataReader {
    static var campusCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.locale = Locale(identifier: "zh_CN")
        return calendar
    }

    static func weekday(of date: Date, calendar: Calendar = campusCalendar) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }

    static func weekdayLabel(_ index: Int) -> String {
        let labels = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
        guard index >= 1, index <= labels.count else { return "" }
        return labels[index - 1]
    }

    static func weekNumber(of date: Date, monday: Date, calendar: Calendar = campusCalendar) -> Int {
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: monday),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        let raw = Int(floor(Double(days) / 7)) + 1
        return TimetableDates.weeks.contains(raw) ? raw : 0
    }

    static func dayKey(of date: Date, calendar: Calendar = campusCalendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func parseDayKey(_ key: String, calendar: Calendar = campusCalendar) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        return formatter.date(from: key)
    }

    static func clockText(for date: Date, calendar: Calendar = campusCalendar) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        return String(format: "%02d:%02d", hour, minute)
    }

    static func courses(
        on date: Date,
        in input: ShortcutScheduleInput,
        at now: Date,
        includeRemote: Bool = false,
        calendar: Calendar = campusCalendar
    ) -> [ShortcutCourseItem] {
        let dayStart = calendar.startOfDay(for: date)
        let week = weekNumber(of: dayStart, monday: input.weekOneMonday, calendar: calendar)
        guard week > 0 else { return [] }
        let dayIndex = weekday(of: dayStart, calendar: calendar)
        let dateID = dayKey(of: dayStart, calendar: calendar)

        let blocks = input.occurrences
            .filter { item in
                !item.isPlaceholder
                    && (includeRemote || !item.isRemote)
                    && item.day == dayIndex
                    && item.weeks.contains(week)
            }
            .courseBlocks()
            .sorted {
                (PeriodSchedule.startMinutes(of: $0), $0.startPeriod, $0.id)
                    < (PeriodSchedule.startMinutes(of: $1), $1.startPeriod, $1.id)
            }

        return blocks.compactMap { block in
            let startMinutes = PeriodSchedule.startMinutes(of: block)
            let endMinutes = PeriodSchedule.endMinutes(of: block)
            guard let start = calendar.date(byAdding: .minute, value: startMinutes, to: dayStart),
                  let end = calendar.date(byAdding: .minute, value: endMinutes, to: dayStart),
                  end > start else { return nil }
            let inProgress = start <= now && now < end
            let untilStart = inProgress ? 0 : max(0, Int(ceil(start.timeIntervalSince(now) / 60)))
            let untilEnd = max(0, Int(ceil(end.timeIntervalSince(now) / 60)))
            return ShortcutCourseItem(
                id: "\(dateID)|\(block.id)",
                courseKey: block.courseKey,
                name: block.name,
                room: block.shortRoom,
                fullRoom: block.room,
                teacher: block.teacher,
                startPeriod: block.startPeriod,
                endPeriod: block.endPeriod,
                periodsText: block.periodText,
                startTime: start,
                endTime: end,
                isRemote: block.isRemote,
                isInProgress: inProgress,
                minutesUntilStart: untilStart,
                minutesUntilEnd: untilEnd
            )
        }
    }

    static func exams(
        on date: Date,
        in input: ShortcutScheduleInput,
        at now: Date,
        calendar: Calendar = campusCalendar
    ) -> [ShortcutExamItem] {
        let dayStart = calendar.startOfDay(for: date)
        return input.exams
            .filter { exam in
                guard let examDay = exam.dayDate(in: calendar) else { return false }
                return calendar.isDate(examDay, inSameDayAs: dayStart)
            }
            .sorted { ($0.startMinutes ?? Int.max, $0.course, $0.id) < ($1.startMinutes ?? Int.max, $1.course, $1.id) }
            .map { makeExamItem($0, at: now, calendar: calendar) }
    }

    static func daySchedule(
        on date: Date,
        in input: ShortcutScheduleInput,
        at now: Date,
        includeExams: Bool = true,
        includeRemote: Bool = false,
        calendar: Calendar = campusCalendar
    ) -> ShortcutDaySchedule {
        let dayStart = calendar.startOfDay(for: date)
        let key = dayKey(of: dayStart, calendar: calendar)
        let week = weekNumber(of: dayStart, monday: input.weekOneMonday, calendar: calendar)
        let dayIndex = weekday(of: dayStart, calendar: calendar)
        let weekdayText = weekdayLabel(dayIndex)

        let dayCourses = courses(
            on: dayStart,
            in: input,
            at: now,
            includeRemote: includeRemote,
            calendar: calendar
        )
        let dayExams = includeExams
            ? exams(on: dayStart, in: input, at: now, calendar: calendar)
            : []

        let hasSchedule = !dayCourses.isEmpty || !dayExams.isEmpty

        let firstCourse = dayCourses.first
        let firstTimedExam = dayExams.first { $0.hasKnownStartTime && $0.startTime != nil }

        var firstStart: Date?
        var firstPeriod: Int?
        var firstTitle: String?
        var firstLocation: String?

        if let course = firstCourse, let exam = firstTimedExam, let examStart = exam.startTime {
            if examStart < course.startTime {
                firstStart = examStart
                firstPeriod = nil
                firstTitle = exam.courseName
                firstLocation = exam.displayRoom
            } else {
                firstStart = course.startTime
                firstPeriod = course.startPeriod
                firstTitle = course.name
                firstLocation = course.room
            }
        } else if let course = firstCourse {
            firstStart = course.startTime
            firstPeriod = course.startPeriod
            firstTitle = course.name
            firstLocation = course.room
        } else if let exam = firstTimedExam ?? dayExams.first {
            firstStart = exam.hasKnownStartTime ? exam.startTime : nil
            firstPeriod = nil
            firstTitle = exam.courseName
            firstLocation = exam.displayRoom
        }

        let firstStartText = firstStart.map { clockText(for: $0, calendar: calendar) }

        var endCandidates: [Date] = dayCourses.map(\.endTime)
        if includeExams {
            for exam in dayExams {
                if let end = exam.endTime, exam.hasKnownStartTime {
                    endCandidates.append(end)
                }
            }
        }
        let lastEnd = endCandidates.max()

        let dayHeading = relativeDayLabel(for: dayStart, now: now, calendar: calendar)
        let weekPrefix = week > 0 ? "第\(week)周 \(weekdayText)" : weekdayText
        let summary = buildSummary(
            dayHeading: dayHeading,
            weekPrefix: weekPrefix,
            courseCount: dayCourses.count,
            examCount: dayExams.count,
            firstStartText: firstStartText,
            firstTitle: firstTitle,
            firstLocation: firstLocation
        )

        return ShortcutDaySchedule(
            id: key,
            date: dayStart,
            weekday: dayIndex,
            weekdayLabel: weekdayText,
            weekNumber: week,
            hasClass: hasSchedule,
            courseCount: dayCourses.count,
            examCount: dayExams.count,
            firstStartTime: firstStart,
            firstStartText: firstStartText,
            firstPeriod: firstPeriod,
            firstTitle: firstTitle,
            firstLocation: firstLocation,
            lastEndTime: lastEnd,
            summaryText: summary,
            courses: dayCourses,
            exams: dayExams
        )
    }

    static func nextCourse(
        in input: ShortcutScheduleInput,
        at now: Date,
        searchDays: Int = 1,
        includeRemote: Bool = false,
        calendar: Calendar = campusCalendar
    ) -> ShortcutCourseItem? {
        let today = calendar.startOfDay(for: now)
        let days = max(1, searchDays)

        let todayCourses = courses(
            on: today,
            in: input,
            at: now,
            includeRemote: includeRemote,
            calendar: calendar
        )
        if let active = todayCourses.filter(\.isInProgress).min(by: { $0.endTime < $1.endTime }) {
            return active
        }
        if let upcomingToday = todayCourses.first(where: { $0.startTime > now }) {
            return upcomingToday
        }

        guard days > 1 else { return nil }
        for offset in 1..<days {
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let list = courses(
                on: date,
                in: input,
                at: now,
                includeRemote: includeRemote,
                calendar: calendar
            )
            if let first = list.first {
                return first
            }
        }
        return nil
    }

    static func nextExam(
        in input: ShortcutScheduleInput,
        at now: Date,
        calendar: Calendar = campusCalendar
    ) -> ShortcutExamItem? {
        let candidate = input.exams
            .filter { exam in
                exam.dayDate(in: calendar) != nil && !exam.isEnded(at: now, in: calendar)
            }
            .sorted { lhs, rhs in
                let leftStart = lhs.startDate(in: calendar) ?? .distantFuture
                let rightStart = rhs.startDate(in: calendar) ?? .distantFuture
                return (leftStart, lhs.id) < (rightStart, rhs.id)
            }
            .first
        return candidate.map { makeExamItem($0, at: now, calendar: calendar) }
    }

    private static func makeExamItem(
        _ exam: ExamRecord,
        at now: Date,
        calendar: Calendar
    ) -> ShortcutExamItem {
        let hasStart = exam.startMinutes != nil
        let start = exam.startDate(in: calendar)
        let end = exam.endDate(in: calendar)
        let timeText = exam.time.trimmingCharacters(in: .whitespacesAndNewlines)
        return ShortcutExamItem(
            id: exam.id,
            courseName: exam.course,
            examName: exam.name,
            startTime: start,
            endTime: end,
            hasKnownStartTime: hasStart,
            timeText: timeText.isEmpty ? "时间待定" : timeText,
            room: exam.room,
            seat: exam.seat,
            daysUntil: exam.daysUntil(from: now, in: calendar)
        )
    }

    private static func relativeDayLabel(for day: Date, now: Date, calendar: Calendar) -> String {
        let today = calendar.startOfDay(for: now)
        let diff = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        switch diff {
        case 0: return "今天"
        case 1: return "明天"
        case 2: return "后天"
        case -1: return "昨天"
        default:
            let month = calendar.component(.month, from: day)
            let dayNum = calendar.component(.day, from: day)
            return "\(month)月\(dayNum)日"
        }
    }

    private static func buildSummary(
        dayHeading: String,
        weekPrefix: String,
        courseCount: Int,
        examCount: Int,
        firstStartText: String?,
        firstTitle: String?,
        firstLocation: String?
    ) -> String {
        if courseCount == 0 && examCount == 0 {
            return "\(dayHeading)（\(weekPrefix)）没有课。"
        }

        let countPart: String
        switch (courseCount > 0, examCount > 0) {
        case (true, true):
            countPart = "有 \(courseCount) 节课和 \(examCount) 场考试"
        case (true, false):
            countPart = "有 \(courseCount) 节课"
        case (false, true):
            countPart = "有 \(examCount) 场考试"
        case (false, false):
            countPart = "没有课"
        }

        guard let firstTitle, !firstTitle.isEmpty else {
            return "\(dayHeading)（\(weekPrefix)）\(countPart)。"
        }

        let firstPrefix = (courseCount > 0 && examCount == 0) ? "第一节" : "最早"
        let timePart = firstStartText.map { "\($0) " } ?? ""
        let locationPart = (firstLocation?.isEmpty == false) ? "（\(firstLocation!)）" : ""
        return "\(dayHeading)（\(weekPrefix)）\(countPart)，\(firstPrefix) \(timePart)\(firstTitle)\(locationPart)。"
    }
}
