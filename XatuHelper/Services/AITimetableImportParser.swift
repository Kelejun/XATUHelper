import Foundation

/// AI 识图导入课表：提供 XATune 专用提示词与高容错 JSON 解析器。
enum AITimetableImport {
    static let schemaVersion = "xatune-ai-v1"

    /// 引导任意多模态 AI 从学期完整课表截图中提取标准 JSON 的提示词
    static let prompt: String = """
请仔细识别我发送的学期完整课表图片，并将所有信息整理为下面规定的单个 JSON 对象。只输出这个 JSON 对象本身：不要任何开场白、解释说明、Markdown 标记或代码块围栏。

【总体格式要求】
1. 只输出一个合法 JSON 对象，以 { 开头、以 } 结尾，使用英文半角标点，不要注释，不要尾随逗号。
2. 未在图中出现或无法确认的可选字段请直接省略，不要写 null、空字符串，也不要猜测编造。
3. 课程名、地点、教师中避免出现未转义的英文双引号。

【顶层字段】
- "schema": 固定写 "xatune-ai-v1"
- "school": 学校全称（字符串，图中未出现则省略）
- "semester": 学期名称，如 "2026-2027学年第一学期"（字符串，图中未出现则省略）
- "weekOneMonday": 第 1 周周一日期，格式 "YYYY-MM-DD"（字符串，仅图中明确标出开学日期或第 1 周日期时填写，否则省略）
- "timeSlots": 作息时间数组（仅图中明确标出每节上下课时间时填写，否则省略）。每项为 {"period": 节次数字, "start": "HH:mm", "end": "HH:mm"}，24 小时制，从第 1 节开始依次排列。
- "courses": 课程数组（必填；若图片无法识别出任何课程则输出空数组 []）

【courses 单条课程字段】
- "name": 课程全称（必填，字符串，保留图中的括号、数字与英文）
- "day": 星期（必填，整数：1=周一，2=周二，3=周三，4=周四，5=周五，6=周六，7=周日）
- "startPeriod": 开始小节（必填，整数，从 1 开始）
- "endPeriod": 结束小节（必填，整数，需满足 startPeriod <= endPeriod <= 16）
- "weeks": 上课周次（必填，字符串，如 "1-16"、"1-8,10-16"、"1-16单"、"2-16双"）
- "room": 上课地点/教室（可选，字符串，没有则省略）
- "teacher": 任课教师（可选，字符串，没有则省略）

【节次与连堂规则】
- 若图片按大节排布（1 大节 = 2 小节）：第 1 大节=1-2，第 2 大节=3-4，第 3 大节=5-6，第 4 大节=7-8，第 5 大节=9-10，第 6 大节=11-12；若行头写明 1-2 节、3-4 节则按行头对应；若每行 1 小节则直接用行号。
- 连堂合并：同一天、同一门课、周次/教室/教师完全相同且节次连续时，合并为一条，startPeriod 取最早、endPeriod 取最晚；中间隔了空节或其他课不要合并。
- 同格多课拆分为多条；没有明确星期和节次的条目不要输出。

【周次规则】
- 连续周写 "1-16"，离散周写 "1,3,5"，混合写 "1-8,10-16"，范围左侧须 <= 右侧。
- 仅当图中明确标注单周/奇数周时在范围后加 "单"（如 "1-16单"），明确标注双周/偶数周时加 "双"（如 "2-16双"）。表头如 "1-8周课表" 表示范围 "1-8"，不是单周。

【输出示例】
{"schema":"xatune-ai-v1","school":"示例大学","semester":"2026-2027学年第一学期","weekOneMonday":"2026-08-31","timeSlots":[{"period":1,"start":"08:00","end":"08:45"},{"period":2,"start":"08:55","end":"09:40"}],"courses":[{"name":"高等数学(上)","day":1,"startPeriod":1,"endPeriod":2,"weeks":"1-16","room":"教A101","teacher":"张三"},{"name":"大学英语(4)","day":3,"startPeriod":3,"endPeriod":4,"weeks":"1-8,10-16","room":"B202"},{"name":"物理实验","day":2,"startPeriod":5,"endPeriod":8,"weeks":"1-16单"}]}

现在请根据图片直接输出合法 JSON 对象。
"""

    struct ParsedPayload: Equatable {
        var schoolName: String?
        var result: UniversalImportResult
    }

    enum ParseError: LocalizedError, Equatable {
        case emptyInput
        case noJSONFound
        case invalidJSON
        case emptyCourses

        var errorDescription: String? {
            switch self {
            case .emptyInput:
                return "请先粘贴 AI 返回的内容"
            case .noJSONFound:
                return "未在粘贴内容中找到有效的 JSON 数据，请确认已完整复制 AI 的回复"
            case .invalidJSON:
                return "JSON 格式解析失败，请检查是否复制完整，或让 AI 重新输出纯 JSON"
            case .emptyCourses:
                return "未识别到有效课程，请确认截图包含完整学期课表后重试"
            }
        }
    }

    /// 面向校内同学批量导入机构/培训班/社团等补充课程的专用提示词（支持精确钟点时间与公历日期）
    static func supplementPrompt(
        semesterName: String?,
        weekOneMonday: String?,
        periodSchedule: PeriodScheduleConfig
    ) -> String {
        var contextLines: [String] = []
        if let semesterName, !semesterName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            contextLines.append("- 当前学期：\(semesterName)")
        }
        if let weekOneMonday, !weekOneMonday.isEmpty {
            contextLines.append("- 第 1 周周一日期：\(weekOneMonday)")
        }
        if !periodSchedule.slots.isEmpty {
            let preview = periodSchedule.slots.prefix(12).map { "第\($0.period)节 \($0.start)-\($0.end)" }.joined(separator: "，")
            contextLines.append("- 校内参考作息：\(preview)")
        }
        let contextSection = contextLines.isEmpty ? "" : "\n【当前课表参考信息】\n" + contextLines.joined(separator: "\n") + "\n"

        return """
请仔细识别我发送的机构课表、培训班安排、社团或补充课程表（图片或文字），并将所有课程整理为单个合法 JSON 对象。只输出这个 JSON 对象本身：不要任何开场白、解释说明、Markdown 标记或代码块围栏。
\(contextSection)
【总体格式要求】
1. 只输出一个合法 JSON 对象，以 { 开头、以 } 结尾，使用英文半角标点，不要注释，不要尾随逗号。
2. 未出现或无法确认的可选字段请直接省略，不要写 null 或空字符串，不要猜测编造。

【顶层字段】
- "schema": 固定写 "xatune-ai-v1"
- "courses": 课程数组（必填；若无法识别则输出 []）

【courses 单条课程字段】
- "name": 课程名称（必填，字符串）
- "room": 上课地点/教室/校区（可选，字符串）
- "teacher": 任课老师/助教（可选，字符串）
- 时间二选一（优先填精确钟点时间）：
  1) 精确钟点时间（不对齐校内节次时务必使用）："startTime": "HH:mm", "endTime": "HH:mm"（24 小时制，如 "13:30"、"15:30"）
  2) 校内节次："startPeriod": 开始节次数字, "endPeriod": 结束节次数字
- 日期二选一：
  1) 公历日期（机构课表只有具体日期时直接使用，无需自己换算周次）："dates": ["YYYY-MM-DD", ...]
  2) 教学周次："day": 星期整数(1=周一...7=周日), "weeks": "1-16" 或 "1,3,5" 或 "1-16单"

【输出示例】
{"schema":"xatune-ai-v1","courses":[{"name":"雅思口语冲刺","startTime":"13:30","endTime":"15:30","dates":["2026-10-10","2026-10-17"],"room":"小寨校区302","teacher":"王老师"},{"name":"考研数学强化","day":6,"startTime":"19:00","endTime":"21:00","weeks":"5-16","room":"图书馆研讨室"},{"name":"钢琴社团课","day":3,"startPeriod":9,"endPeriod":10,"weeks":"2-12双","room":"活动中心204"}]}

现在请直接输出合法 JSON 对象。
"""
    }

    static func parse(
        _ rawInput: String,
        referenceSchedule: PeriodScheduleConfig = PeriodSchedule.current,
        weekOneMonday: Date? = nil
    ) throws -> ParsedPayload {
        let trimmed = rawInput
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ParseError.emptyInput }

        let extracted = extractJSONCandidate(from: trimmed)
        guard let candidate = extracted, !candidate.isEmpty else {
            throw ParseError.noJSONFound
        }

        let jsonObject = try decodeJSONObject(from: candidate)

        var schoolName: String? = nil
        var semesterName: String? = nil
        var parsedWeekOneMonday: String? = nil
        var timeSlots: [ImportedTimeSlotDraft] = []
        var rawCourses: [Any] = []

        if let dict = jsonObject as? [String: Any] {
            schoolName = cleanOptionalText(
                firstString(in: dict, keys: ["school", "schoolName", "university", "college"]),
                maxLength: 24
            )
            semesterName = cleanOptionalText(
                firstString(in: dict, keys: ["semester", "semesterName", "term", "termName"]),
                maxLength: 40
            )
            if let rawDate = firstString(in: dict, keys: ["weekOneMonday", "firstWeekMonday", "startDate", "semesterStartDate"]) {
                parsedWeekOneMonday = normalizeDateToMonday(rawDate)
            }
            if let rawSlots = firstArray(in: dict, keys: ["timeSlots", "schedule", "periods", "times"]) {
                timeSlots = parseTimeSlots(rawSlots)
            }
            if let coursesArray = firstArray(in: dict, keys: ["courses", "items", "list", "timetable", "classes"]) {
                rawCourses = coursesArray
            }
        } else if let array = jsonObject as? [Any] {
            rawCourses = array
        } else {
            throw ParseError.invalidJSON
        }

        let effectiveSchedule: PeriodScheduleConfig
        if !timeSlots.isEmpty, let candidateSchedule = UniversalImportResult(
            status: .ok, message: "", semesterName: nil, weekOneMonday: nil,
            terms: [], courses: [], timeSlots: timeSlots
        ).toPeriodScheduleConfig() {
            effectiveSchedule = candidateSchedule
        } else {
            effectiveSchedule = referenceSchedule
        }

        let effectiveMonday: Date
        if let weekOneMonday {
            effectiveMonday = TimetableDates.calendar.startOfDay(for: weekOneMonday)
        } else if let raw = parsedWeekOneMonday, let parsed = parseISODate(raw) {
            effectiveMonday = parsed
        } else {
            effectiveMonday = StandaloneWorkspace.mondayOfWeek(containing: Date())
        }

        let parsedCourses = parseCourses(
            rawCourses,
            referenceSchedule: effectiveSchedule,
            weekOneMonday: effectiveMonday
        )
        guard !parsedCourses.isEmpty else {
            throw ParseError.emptyCourses
        }

        let result = UniversalImportResult(
            status: .ok,
            message: "AI 解析成功，共识别 \(parsedCourses.count) 条课程安排",
            semesterName: semesterName,
            weekOneMonday: parsedWeekOneMonday,
            terms: [],
            courses: parsedCourses,
            timeSlots: timeSlots
        )
        return ParsedPayload(schoolName: schoolName, result: result)
    }

    // MARK: - JSON 提取与清理

    private static func decodeJSONObject(from candidate: String) throws -> Any {
        if let data = candidate.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            return obj
        }
        let cleaned = sanitizeCommonJSONIssues(candidate)
        if let data = cleaned.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            return obj
        }
        throw ParseError.invalidJSON
    }

    /// 去除 Markdown 代码块并按括号配对提取最外层 JSON 对象或数组
    private static func extractJSONCandidate(from text: String) -> String? {
        var working = text
        if let fenceStart = working.range(of: "```") {
            let afterFence = working[fenceStart.upperBound...]
            let contentStart: String.Index
            if let newline = afterFence.firstIndex(of: "\n") {
                contentStart = afterFence.index(after: newline)
            } else {
                contentStart = afterFence.startIndex
            }
            if let fenceEnd = working.range(of: "```", range: contentStart..<working.endIndex) {
                working = String(working[contentStart..<fenceEnd.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        guard let startIdx = working.firstIndex(where: { $0 == "{" || $0 == "[" }) else {
            return nil
        }
        let openChar = working[startIdx]
        let closeChar: Character = openChar == "{" ? "}" : "]"

        var depth = 0
        var inString = false
        var escaped = false
        var index = startIdx
        while index < working.endIndex {
            let ch = working[index]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == openChar {
                    depth += 1
                } else if ch == closeChar {
                    depth -= 1
                    if depth == 0 {
                        return String(working[startIdx...index])
                    }
                }
            }
            index = working.index(after: index)
        }
        return String(working[startIdx...])
    }

    private static func sanitizeCommonJSONIssues(_ json: String) -> String {
        // 移除对象/数组结尾多余的尾随逗号（仅在字符串外部）
        var output = ""
        output.reserveCapacity(json.count)
        let chars = Array(json)
        var inString = false
        var escaped = false
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inString {
                output.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i += 1
                continue
            }

            if ch == "\"" {
                inString = true
                output.append(ch)
                i += 1
                continue
            }

            if ch == "," {
                var j = i + 1
                while j < chars.count && chars[j].isWhitespace {
                    j += 1
                }
                if j < chars.count && (chars[j] == "}" || chars[j] == "]") {
                    i += 1
                    continue
                }
            }

            output.append(ch)
            i += 1
        }
        return output
    }

    // MARK: - 课程、周次、作息解析

    private static func parseCourses(
        _ rawItems: [Any],
        referenceSchedule: PeriodScheduleConfig,
        weekOneMonday: Date
    ) -> [ImportedCourseDraft] {
        let maxPeriod = max(PeriodScheduleConfig.maxPeriodCount, referenceSchedule.periodCount)
        var drafts: [ImportedCourseDraft] = []

        for item in rawItems {
            guard let dict = item as? [String: Any] else { continue }
            guard let rawName = firstString(in: dict, keys: ["name", "courseName", "title", "n"]) else {
                continue
            }
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            let room = firstString(in: dict, keys: ["room", "location", "classroom", "position", "l"])?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let teacher = firstString(in: dict, keys: ["teacher", "instructor", "t"])?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let explicitTime = parseCustomTimeRange(from: dict)
            let periodRange = parsePeriodRange(from: dict, maxPeriod: maxPeriod)

            let resolvedStartPeriod: Int
            let resolvedEndPeriod: Int
            let customStartTime: String?
            let customEndTime: String?

            if let (startMin, endMin) = explicitTime {
                let formattedStart = PeriodScheduleConfig.formatMinutes(startMin)
                let formattedEnd = PeriodScheduleConfig.formatMinutes(endMin)
                if let (pStart, pEnd) = periodRange {
                    resolvedStartPeriod = pStart
                    resolvedEndPeriod = pEnd
                    let slotStart = referenceSchedule.slots.indices.contains(pStart - 1)
                        ? PeriodScheduleConfig.parseMinutes(referenceSchedule.slots[pStart - 1].start)
                        : nil
                    let slotEnd = referenceSchedule.slots.indices.contains(pEnd - 1)
                        ? PeriodScheduleConfig.parseMinutes(referenceSchedule.slots[pEnd - 1].end)
                        : nil
                    if slotStart == startMin && slotEnd == endMin {
                        customStartTime = nil
                        customEndTime = nil
                    } else {
                        customStartTime = formattedStart
                        customEndTime = formattedEnd
                    }
                } else {
                    let approx = referenceSchedule.approximatePeriodRange(startMinutes: startMin, endMinutes: endMin)
                    resolvedStartPeriod = approx.start
                    resolvedEndPeriod = approx.end
                    customStartTime = formattedStart
                    customEndTime = formattedEnd
                }
            } else if let (pStart, pEnd) = periodRange {
                resolvedStartPeriod = pStart
                resolvedEndPeriod = pEnd
                customStartTime = nil
                customEndTime = nil
            } else {
                continue
            }

            let fixedDateList = parseDateList(firstValue(in: dict, keys: ["dates", "dateList", "date"]))
            if !fixedDateList.isEmpty {
                let calendar = TimetableDates.calendar
                var grouped: [Int: (weeks: Set<Int>, dateStrings: Set<String>)] = [:]
                for date in fixedDateList {
                    let startOfDay = calendar.startOfDay(for: date)
                    let weekday = (calendar.component(.weekday, from: startOfDay) + 5) % 7 + 1
                    let week = TimetableDates.week(of: startOfDay, monday: weekOneMonday)
                    guard TimetableDates.weeks.contains(week) else { continue }
                    grouped[weekday, default: ([], [])].weeks.insert(week)
                    grouped[weekday, default: ([], [])].dateStrings.insert(formatISODate(startOfDay))
                }
                for weekday in grouped.keys.sorted() {
                    guard let entry = grouped[weekday], !entry.weeks.isEmpty else { continue }
                    drafts.append(ImportedCourseDraft(
                        name: name,
                        teacher: teacher,
                        room: room,
                        day: weekday,
                        startPeriod: resolvedStartPeriod,
                        endPeriod: resolvedEndPeriod,
                        weeks: entry.weeks.sorted(),
                        customStartTime: customStartTime,
                        customEndTime: customEndTime,
                        fixedDates: entry.dateStrings.sorted()
                    ))
                }
                continue
            }

            guard let day = parseDay(firstValue(in: dict, keys: ["day", "weekday", "dayOfWeek", "d"])),
                  (1...7).contains(day) else {
                continue
            }

            let weeks = parseWeeks(firstValue(in: dict, keys: ["weeks", "week", "w"]))
            guard !weeks.isEmpty else { continue }

            drafts.append(ImportedCourseDraft(
                name: name,
                teacher: teacher,
                room: room,
                day: day,
                startPeriod: resolvedStartPeriod,
                endPeriod: resolvedEndPeriod,
                weeks: weeks,
                customStartTime: customStartTime,
                customEndTime: customEndTime,
                fixedDates: nil
            ))
        }
        return drafts
    }

    private static func parseCustomTimeRange(from dict: [String: Any]) -> (Int, Int)? {
        if let rawStart = firstString(in: dict, keys: ["startTime", "beginTime", "fromTime"]),
           let rawEnd = firstString(in: dict, keys: ["endTime", "finishTime", "toTime"]),
           let sMin = PeriodScheduleConfig.parseMinutes(rawStart),
           let eMin = PeriodScheduleConfig.parseMinutes(rawEnd),
           eMin > sMin {
            return (sMin, eMin)
        }
        if let rawCombined = firstString(in: dict, keys: ["time", "timeRange", "clock"]) {
            let normalized = rawCombined
                .replacingOccurrences(of: "：", with: ":")
                .replacingOccurrences(of: "～", with: "-")
                .replacingOccurrences(of: "~", with: "-")
                .replacingOccurrences(of: "—", with: "-")
                .replacingOccurrences(of: "–", with: "-")
                .replacingOccurrences(of: "至", with: "-")
                .replacingOccurrences(of: "到", with: "-")
            let parts = normalized.split(separator: "-").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count == 2,
               let sMin = PeriodScheduleConfig.parseMinutes(parts[0]),
               let eMin = PeriodScheduleConfig.parseMinutes(parts[1]),
               eMin > sMin {
                return (sMin, eMin)
            }
        }
        return nil
    }

    private static func parseDateList(_ value: Any?) -> [Date] {
        var rawStrings: [String] = []
        if let array = value as? [Any] {
            rawStrings = array.compactMap { $0 as? String }
        } else if let str = value as? String {
            rawStrings = str
                .replacingOccurrences(of: "，", with: ",")
                .replacingOccurrences(of: "、", with: ",")
                .replacingOccurrences(of: ";", with: ",")
                .replacingOccurrences(of: "；", with: ",")
                .split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        var seen = Set<String>()
        var result: [Date] = []
        for raw in rawStrings {
            guard let date = parseISODate(raw) else { continue }
            let key = formatISODate(date)
            if seen.insert(key).inserted {
                result.append(date)
            }
        }
        return result.sorted()
    }

    static func parseISODate(_ raw: String) -> Date? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        let parts = cleaned.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (2000...2100).contains(year),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        let calendar = TimetableDates.calendar
        guard let date = calendar.date(from: comps) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        return calendar.startOfDay(for: date)
    }

    private static func formatISODate(_ date: Date) -> String {
        let comps = TimetableDates.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    private static func parsePeriodRange(from dict: [String: Any], maxPeriod: Int) -> (Int, Int)? {
        if let start = parseInt(firstValue(in: dict, keys: ["startPeriod", "startSection", "start", "s"])) {
            let end = parseInt(firstValue(in: dict, keys: ["endPeriod", "endSection", "end", "e"])) ?? start
            guard start >= 1, end >= start, end <= maxPeriod else { return nil }
            return (start, end)
        }
        if let sections = firstArray(in: dict, keys: ["sections", "periods"]) {
            let nums = sections.compactMap(parseInt).filter { (1...maxPeriod).contains($0) }.sorted()
            guard let first = nums.first, let last = nums.last else { return nil }
            return (first, last)
        }
        return nil
    }

    private static func parseTimeSlots(_ rawSlots: [Any]) -> [ImportedTimeSlotDraft] {
        var result: [ImportedTimeSlotDraft] = []
        for (index, item) in rawSlots.enumerated() {
            if let dict = item as? [String: Any] {
                let period = parseInt(firstValue(in: dict, keys: ["period", "node", "index", "p"])) ?? (index + 1)
                guard let rawStart = firstString(in: dict, keys: ["start", "startTime", "s"]),
                      let rawEnd = firstString(in: dict, keys: ["end", "endTime", "e"]),
                      let startMin = PeriodScheduleConfig.parseMinutes(rawStart),
                      let endMin = PeriodScheduleConfig.parseMinutes(rawEnd),
                      endMin > startMin else {
                    continue
                }
                result.append(ImportedTimeSlotDraft(
                    period: period,
                    start: PeriodScheduleConfig.formatMinutes(startMin),
                    end: PeriodScheduleConfig.formatMinutes(endMin)
                ))
            } else if let tuple = item as? [Any], tuple.count >= 2,
                      let rawStart = tuple[0] as? String,
                      let rawEnd = tuple[1] as? String,
                      let startMin = PeriodScheduleConfig.parseMinutes(rawStart),
                      let endMin = PeriodScheduleConfig.parseMinutes(rawEnd),
                      endMin > startMin {
                result.append(ImportedTimeSlotDraft(
                    period: index + 1,
                    start: PeriodScheduleConfig.formatMinutes(startMin),
                    end: PeriodScheduleConfig.formatMinutes(endMin)
                ))
            }
        }
        return result.sorted { $0.period < $1.period }
    }

    static func parseWeeks(_ value: Any?) -> [Int] {
        if let list = value as? [Any] {
            return Array(Set(list.compactMap(parseInt).filter { (1...30).contains($0) })).sorted()
        }
        if let single = parseInt(value) {
            return (1...30).contains(single) ? [single] : []
        }
        guard let raw = value as? String else { return [] }
        return parseWeeksString(raw)
    }

    static func parseWeeksString(_ raw: String) -> [Int] {
        let normalized = raw
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "、", with: ",")
            .replacingOccurrences(of: "；", with: ",")
            .replacingOccurrences(of: ";", with: ",")
            .replacingOccurrences(of: "～", with: "-")
            .replacingOccurrences(of: "~", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "至", with: "-")
            .replacingOccurrences(of: "到", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }

        var result = Set<Int>()
        let parts = normalized.split(separator: ",")
        for rawPart in parts {
            var token = String(rawPart).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { continue }

            let lower = token.lowercased()
            let isOdd = token.contains("单") || token.contains("奇") || lower.contains("odd")
            let isEven = token.contains("双") || token.contains("偶") || lower.contains("even")

            token = token
                .replacingOccurrences(of: "第", with: "")
                .replacingOccurrences(of: "周", with: "")
                .replacingOccurrences(of: "单", with: "")
                .replacingOccurrences(of: "双", with: "")
                .replacingOccurrences(of: "奇数", with: "")
                .replacingOccurrences(of: "偶数", with: "")
                .replacingOccurrences(of: "奇", with: "")
                .replacingOccurrences(of: "偶", with: "")
                .replacingOccurrences(of: "(", with: "")
                .replacingOccurrences(of: ")", with: "")
                .replacingOccurrences(of: "（", with: "")
                .replacingOccurrences(of: "）", with: "")
                .replacingOccurrences(of: "odd", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "even", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if token.contains("-") {
                let bounds = token.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                guard bounds.count == 2 else { continue }
                let low = max(1, bounds[0])
                let high = min(30, bounds[1])
                guard low <= high else { continue }
                for w in low...high {
                    if isOdd && w % 2 == 0 { continue }
                    if isEven && w % 2 != 0 { continue }
                    result.insert(w)
                }
            } else if let single = Int(token), (1...30).contains(single) {
                if isOdd && single % 2 == 0 { continue }
                if isEven && single % 2 != 0 { continue }
                result.insert(single)
            }
        }
        return result.sorted()
    }

    private static func parseDay(_ value: Any?) -> Int? {
        if let num = parseInt(value) {
            return (1...7).contains(num) ? num : nil
        }
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        let cleaned = text
            .replacingOccurrences(of: "星期", with: "")
            .replacingOccurrences(of: "周", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        switch cleaned.lowercased() {
        case "1", "一", "mon", "monday": return 1
        case "2", "二", "tue", "tuesday": return 2
        case "3", "三", "wed", "wednesday": return 3
        case "4", "四", "thu", "thursday": return 4
        case "5", "五", "fri", "friday": return 5
        case "6", "六", "sat", "saturday": return 6
        case "7", "日", "天", "sun", "sunday": return 7
        default: return nil
        }
    }

    private static func normalizeDateToMonday(_ raw: String) -> String? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        let parts = cleaned.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (2000...2100).contains(year),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        let formatted = String(format: "%04d-%02d-%02d", year, month, day)
        return PeerTimetable.normalizeWeekOneMonday(formatted)
    }

    private static func firstValue(in dict: [String: Any], keys: [String]) -> Any? {
        for key in keys {
            if let value = dict[key], !(value is NSNull) {
                return value
            }
        }
        return nil
    }

    private static func firstString(in dict: [String: Any], keys: [String]) -> String? {
        guard let value = firstValue(in: dict, keys: keys) else { return nil }
        if let str = value as? String {
            return str
        }
        return nil
    }

    private static func firstArray(in dict: [String: Any], keys: [String]) -> [Any]? {
        guard let value = firstValue(in: dict, keys: keys) else { return nil }
        return value as? [Any]
    }

    private static func parseInt(_ value: Any?) -> Int? {
        if let intVal = value as? Int { return intVal }
        if let numVal = value as? NSNumber {
            // 排除 Bool 被 NSNumber 误转成 0/1
            if CFGetTypeID(numVal) == CFBooleanGetTypeID() { return nil }
            return numVal.intValue
        }
        if let strVal = value as? String {
            return Int(strVal.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func cleanOptionalText(_ raw: String?, maxLength: Int) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.count <= maxLength { return trimmed }
        return String(trimmed.prefix(maxLength))
    }
}
