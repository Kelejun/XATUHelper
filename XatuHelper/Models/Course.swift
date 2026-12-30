import Foundation

/// 一节课的一次出现：某门课在某个星期几的第几节，占用某些教学周。
struct CourseOccurrence: Identifiable, Codable, Hashable {
    var id: String
    /// 课程号，如 060020.03
    var courseKey: String
    /// 课程名，已去掉括号里的课程号
    var name: String
    var teacher: String
    var room: String
    /// 1...7，周一 = 1
    var day: Int
    /// 1...12
    var period: Int
    /// 占用的教学周，升序
    var weeks: [Int]
    /// 线上教室（平台修读）
    var isRemote: Bool
    /// 实践环节选课之类的占位课
    var isPlaceholder: Bool
    var usesFixedDates: Bool? = nil
    var customStartTime: String? = nil
    var customEndTime: String? = nil

    var weekdayLabel: String {
        let labels = ["一", "二", "三", "四", "五", "六", "日"]
        return labels[max(0, min(6, day - 1))]
    }

    var weeksText: String { CourseText.weeks(weeks) }
    var shortRoom: String { CourseText.room(room) }

    /// 第几节到第几节，单节就直接显示节次
    var periodText: String {
        "第 \(period) 节"
    }
}

/// 连排合并后的一块课：周一下午 1-2 节这种。
struct CourseBlock: Identifiable, Hashable {
    var id: String
    var courseKey: String
    var name: String
    var teacher: String
    var room: String
    var day: Int
    var startPeriod: Int
    var endPeriod: Int
    var weeks: [Int]
    var isRemote: Bool
    var isPlaceholder: Bool

    var occurrenceIDs: [String] = []
    var usesFixedDates = false
    var customStartTime: String? = nil
    var customEndTime: String? = nil

    var hasCustomTime: Bool {
        guard let s = customStartTime, let e = customEndTime else { return false }
        return !s.isEmpty && !e.isEmpty
    }

    var customTimeRangeText: String? {
        guard let s = customStartTime, let e = customEndTime, !s.isEmpty, !e.isEmpty else { return nil }
        return "\(s)-\(e)"
    }

    var displayTimeText: String {
        customTimeRangeText ?? periodText
    }

    var span: Int { max(1, endPeriod - startPeriod + 1) }

    var weekdayLabel: String {
        let labels = ["一", "二", "三", "四", "五", "六", "日"]
        return labels[max(0, min(6, day - 1))]
    }

    var periodText: String {
        startPeriod == endPeriod ? "第 \(startPeriod) 节" : "第 \(startPeriod)-\(endPeriod) 节"
    }

    var weeksText: String { CourseText.weeks(weeks) }
    var shortRoom: String { CourseText.room(room) }
}

private enum CourseText {
    static func weeks(_ weeks: [Int]) -> String {
        let values = Set(weeks).sorted()
        guard let first = values.first else { return "" }
        var start = first
        var end = first
        var parts: [String] = []
        for value in values.dropFirst() {
            if value == end + 1 { end = value; continue }
            parts.append(start == end ? "\(start)" : "\(start)-\(end)")
            start = value
            end = value
        }
        parts.append(start == end ? "\(start)" : "\(start)-\(end)")
        return "第" + parts.joined(separator: ",") + "周"
    }

    static func room(_ room: String) -> String {
        guard let range = room.range(of: #"\([^()]*\)$"#, options: .regularExpression) else { return room }
        return String(room[..<range.lowerBound])
    }
}

private struct CourseBlockGroup: Hashable {
    var day: Int
    var courseKey: String
    var room: String
    var teacher: String
    var localSeries: String?
    var customStartTime: String?
    var customEndTime: String?
}

extension Array where Element == CourseOccurrence {
    /// 把同一天、同一门课、同一间教室的连续节次合并成一块。
    func courseBlocks() -> [CourseBlock] {
        let groups = Dictionary(grouping: self) { item in
            CourseBlockGroup(day: item.day, courseKey: item.courseKey, room: item.room, teacher: item.teacher,
                  localSeries: item.id.hasPrefix("local-") ? item.id.split(separator: "|").first.map(String.init) : nil,
                  customStartTime: item.customStartTime,
                  customEndTime: item.customEndTime)
        }

        var result: [[String]: CourseBlock] = [:]
        for items in groups.values {
            let ordered = items.sorted { ($0.period, $0.id) < ($1.period, $1.id) }
            for week in Set(items.flatMap(\.weeks)).sorted() {
                var runs: [[CourseOccurrence]] = []
                for item in ordered where item.weeks.contains(week) {
                    if let previous = runs.last?.last, item.period == previous.period + 1 {
                        runs[runs.count - 1].append(item)
                    } else {
                        runs.append([item])
                    }
                }

                for run in runs {
                    guard let first = run.first, let last = run.last else { continue }
                    let ids = run.map(\.id)
                    if result[ids] != nil {
                        result[ids]?.weeks.append(week)
                    } else {
                        result[ids] = CourseBlock(
                            id: "\(first.id)#\(last.period)",
                            courseKey: first.courseKey,
                            name: first.name,
                            teacher: first.teacher,
                            room: first.room,
                            day: first.day,
                            startPeriod: first.period,
                            endPeriod: last.period,
                            weeks: [week],
                            isRemote: first.isRemote,
                            isPlaceholder: first.isPlaceholder,
                            occurrenceIDs: ids,
                            usesFixedDates: first.usesFixedDates == true,
                            customStartTime: first.customStartTime,
                            customEndTime: first.customEndTime
                        )
                    }
                }
            }
        }

        return result.values.sorted {
            ($0.day, $0.startPeriod, $0.id) < ($1.day, $1.startPeriod, $1.id)
        }
    }
}

/// 学年学期
struct Semester: Codable, Hashable, Identifiable {
    var id: String
    /// 完整显示名，如 "2026-2027学年1学期"
    var name: String
    /// 学年，如 "2026-2027"，菜单里用来分组
    var schoolYear: String? = nil
    /// 学期名，如 "1学期"
    var termName: String? = nil
    /// 开学日期，形如 "2026-09-07"，能拿到就能精确算出第几周
    var startDate: String? = nil
    /// 结课日期，形如 "2027-01-17"，用于判定当前是否仍在该学期内
    var endDate: String? = nil

    /// 太长的学期名截一下，给导航栏用的
    var shortName: String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return trimmed.count > 14 ? String(trimmed.prefix(14)) + "…" : trimmed
    }
}

/// 跨模块共用的学期日期推断与当前学期匹配器（仅依赖 Foundation，便于独立回归编译）。
enum SemesterMatcher {
    struct CalendarSpan: Equatable {
        var start: String
        var end: String
    }

    static var campusCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return calendar
    }

    static func parseDate(_ raw: String?) -> Date? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let calendar = campusCalendar
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.isLenient = false
        for format in ["yyyy-MM-dd", "yyyy/MM/dd", "yyyy-MM-dd HH:mm:ss", "yyyy/MM/dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) {
                return calendar.startOfDay(for: date)
            }
        }
        return nil
    }

    static func mondayOfWeek(containing date: Date) -> Date {
        let calendar = campusCalendar
        let start = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start) // 1 = 周日
        let offset = (weekday + 5) % 7 // 周一 = 0
        return calendar.date(byAdding: .day, value: -offset, to: start) ?? start
    }

    private static func nextOrSameMonday(from date: Date) -> Date {
        let calendar = campusCalendar
        let start = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start)
        if weekday == 2 { return start }
        let offset = (9 - weekday) % 7
        return calendar.date(byAdding: .day, value: offset, to: start) ?? start
    }

    private static func makeDate(year: Int, month: Int, day: Int) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        return campusCalendar.date(from: components).map { campusCalendar.startOfDay(for: $0) }
    }

    private static func extractAcademicYearAndTerm(for semester: Semester) -> (startYear: Int, endYear: Int, isAutumn: Bool, isSpring: Bool)? {
        let rawYear = [semester.schoolYear, semester.name]
            .compactMap { $0 }
            .first(where: { $0.range(of: #"\d{4}\s*[-–]\s*\d{4}"#, options: .regularExpression) != nil })
        guard let rawYear,
              let yearMatch = rawYear.firstMatch(#"(\d{4}\s*[-–]\s*\d{4})"#) else {
            return nil
        }
        let normalizedYear = yearMatch.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "–", with: "-")
        let parts = normalizedYear.split(separator: "-").map(String.init)
        guard parts.count == 2,
              let startYear = Int(parts[0]),
              let endYear = Int(parts[1]) else {
            return nil
        }

        let termSource = (semester.termName ?? semester.name)
            .replacingOccurrences(of: yearMatch, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let isAutumn = termSource.contains("秋") || termSource.contains("第一") || termSource.contains("1")
        let isSpring = termSource.contains("春") || termSource.contains("第二") || termSource.contains("2")
        guard isAutumn != isSpring else { return nil }
        return (startYear, endYear, isAutumn, isSpring)
    }

    static func inferMonday(
        for semester: Semester,
        calendarSpans: [CalendarSpan] = [],
        today: Date = Date()
    ) -> Date? {
        if let start = parseDate(semester.startDate) {
            return mondayOfWeek(containing: start)
        }
        guard let parsed = extractAcademicYearAndTerm(for: semester) else {
            return nil
        }
        let calendar = campusCalendar
        for span in calendarSpans {
            guard let spanStart = parseDate(span.start) else { continue }
            let y = calendar.component(.year, from: spanStart)
            let m = calendar.component(.month, from: spanStart)
            if parsed.isAutumn && y == parsed.startYear && (8...10).contains(m) {
                return mondayOfWeek(containing: spanStart)
            }
            if parsed.isSpring && y == parsed.endYear && (2...4).contains(m) {
                return mondayOfWeek(containing: spanStart)
            }
        }
        if parsed.isAutumn, let sept1 = makeDate(year: parsed.startYear, month: 9, day: 1) {
            return nextOrSameMonday(from: sept1)
        }
        if parsed.isSpring, let mar1 = makeDate(year: parsed.endYear, month: 3, day: 1) {
            return mondayOfWeek(containing: mar1)
        }
        return nil
    }

    static func inferRange(
        for semester: Semester,
        nextStart: Date? = nil,
        calendarSpans: [CalendarSpan] = [],
        today: Date = Date()
    ) -> (start: Date, end: Date)? {
        let explicitStart = parseDate(semester.startDate)
        guard let start = explicitStart ?? inferMonday(for: semester, calendarSpans: calendarSpans, today: today) else {
            return nil
        }
        let calendar = campusCalendar
        var end: Date?
        if let explicitEnd = parseDate(semester.endDate), explicitEnd >= start {
            end = explicitEnd
        }
        if end == nil {
            for span in calendarSpans {
                guard let spanStart = parseDate(span.start),
                      let spanEnd = parseDate(span.end),
                      spanEnd >= start else { continue }
                let diff = abs(calendar.dateComponents([.day], from: spanStart, to: start).day ?? Int.max)
                if diff <= 35 {
                    end = spanEnd
                    break
                }
            }
        }
        if end == nil && explicitStart == nil, let parsed = extractAcademicYearAndTerm(for: semester) {
            if parsed.isAutumn, let janEnd = makeDate(year: parsed.endYear, month: 1, day: 31), janEnd >= start {
                end = janEnd
            } else if parsed.isSpring, let julEnd = makeDate(year: parsed.endYear, month: 7, day: 31), julEnd >= start {
                end = julEnd
            }
        }
        var resolvedEnd = end ?? (calendar.date(byAdding: .day, value: 153, to: start) ?? start)
        if let nextStart,
           let dayBeforeNext = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: nextStart)),
           resolvedEnd >= nextStart {
            resolvedEnd = max(start, min(resolvedEnd, dayBeforeNext))
        }
        return (start, max(start, resolvedEnd))
    }

    static func resolveCurrentSemesterID(
        semesters: [Semester],
        serverSemesterID: String?,
        calendarSpans: [CalendarSpan] = [],
        today: Date = Date()
    ) -> String {
        let trimmedServer = serverSemesterID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !semesters.isEmpty else { return trimmedServer }

        let startsWithIndex: [(index: Int, semester: Semester, start: Date)] = semesters.enumerated().compactMap { idx, sem in
            let s = parseDate(sem.startDate) ?? inferMonday(for: sem, calendarSpans: calendarSpans, today: today)
            guard let s else { return nil }
            return (idx, sem, s)
        }
        let sortedStarts = startsWithIndex.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.index < $1.index
        }

        struct RangedSemester {
            let index: Int
            let semester: Semester
            let start: Date
            let end: Date
        }

        var ranged: [RangedSemester] = []
        for (pos, entry) in sortedStarts.enumerated() {
            let nextStart = sortedStarts.dropFirst(pos + 1).first(where: { $0.start > entry.start })?.start
            if let range = inferRange(for: entry.semester, nextStart: nextStart, calendarSpans: calendarSpans, today: today) {
                ranged.append(RangedSemester(index: entry.index, semester: entry.semester, start: range.start, end: range.end))
            }
        }

        guard !ranged.isEmpty else {
            if !trimmedServer.isEmpty, semesters.contains(where: { $0.id == trimmedServer }) {
                return trimmedServer
            }
            return semesters[0].id
        }

        let calendar = campusCalendar
        let todayDay = calendar.startOfDay(for: today)

        let active = ranged.filter { $0.start <= todayDay && todayDay <= $0.end }
        if !active.isEmpty {
            let best = active.max { lhs, rhs in
                if lhs.start != rhs.start { return lhs.start < rhs.start }
                let lhsServer = lhs.semester.id == trimmedServer
                let rhsServer = rhs.semester.id == trimmedServer
                if lhsServer != rhsServer { return !lhsServer && rhsServer }
                return lhs.index > rhs.index
            }
            if let best { return best.semester.id }
        }

        let latestPast = ranged.filter { $0.start <= todayDay }.max { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.index > rhs.index
        }
        let earliestFuture = ranged.filter { $0.start > todayDay }.min { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.index < rhs.index
        }

        if let earliestFuture {
            let daysUntilStart = calendar.dateComponents([.day], from: todayDay, to: earliestFuture.start).day ?? Int.max
            if daysUntilStart <= 21 {
                return earliestFuture.semester.id
            }
        }

        if !trimmedServer.isEmpty && (trimmedServer == latestPast?.semester.id || trimmedServer == earliestFuture?.semester.id) {
            return trimmedServer
        }

        return latestPast?.semester.id ?? earliestFuture?.semester.id ?? semesters[0].id
    }
}

struct TimetableSnapshot: Codable {
    struct WeekAnchor: Codable {
        var semesterID: String
        var monday: Date
    }

    var occurrences: [CourseOccurrence]
    var studentID: String
    var semesterID: String
    var fetchedAt: Date
    var weekOneMonday: Date
    var unitCount: Int

    // 下面几项是后加的，老缓存里没有这些键，解码成 nil 就行
    var semesters: [Semester]?
    var selectedSemesterID: String?
    var currentSemesterID: String?
    var kind: String?
    var manualWeekAnchor: WeekAnchor? = nil
    var includesHiddenCourses: Bool? = nil
}

enum TimetableDisplaySettings {
    static let hideRemoteCoursesKey = "hideRemoteCourses"

    static var hideRemoteCourses: Bool {
        if UserDefaults.standard.object(forKey: hideRemoteCoursesKey) == nil {
            return true
        }
        return UserDefaults.standard.bool(forKey: hideRemoteCoursesKey)
    }

    static func shouldDisplay(_ occurrence: CourseOccurrence, hideRemoteCourses: Bool = Self.hideRemoteCourses) -> Bool {
        !hideRemoteCourses || (!occurrence.isRemote && !occurrence.isPlaceholder)
    }

    static func shouldDisplay(_ block: CourseBlock, hideRemoteCourses: Bool = Self.hideRemoteCourses) -> Bool {
        !hideRemoteCourses || (!block.isRemote && !block.isPlaceholder)
    }
}

extension String {
    /// 返回所有匹配的捕获组（第 1 组起）
    func regexGroups(_ pattern: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = self as NSString
        let range = NSRange(location: 0, length: ns.length)
        return re.matches(in: self, options: [], range: range).map { m in
            (1..<m.numberOfRanges).map { idx in
                if let r = Range(m.range(at: idx), in: self) { return String(self[r]) }
                return ""
            }
        }
    }

    func firstMatch(_ pattern: String) -> String? {
        if let group = regexGroups(pattern).first?.first, !group.isEmpty {
            return group
        }
        // 没写括号的正则也认，返回整段匹配
        return range(of: pattern, options: .regularExpression).map { String(self[$0]) }
    }

    var strippingTags: String {
        replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
