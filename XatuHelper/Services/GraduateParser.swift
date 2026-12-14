import Foundation

/// 西安工业大学研究生管理信息系统（南京南软 ASP.NET WebForms）HTML 解析器。
enum GraduateParser {
    struct TimetableForm {
        var semesters: [Semester]
        var selectedSemesterID: String
        var semesterFieldName: String?
        var queryButtonName: String?
        var queryButtonValue: String?
        var hiddenFields: [(String, String)]
    }

    // MARK: - 登录与错误检测

    static func isLoginPage(_ html: String, responseURL: URL? = nil) -> Bool {
        if let path = responseURL?.path.lowercased(), path.contains("login.aspx") {
            return true
        }
        return html.contains("ctl00$txtusername")
            || html.contains("ctl00_txtusername")
            || html.contains("createyzm.aspx")
            || html.contains("请重新登录")
            || html.contains("登录超时")
    }

    static func extractHiddenInputs(from html: String) -> [(name: String, value: String)] {
        let tags = matchTags(named: "input", in: html)
        var result: [(String, String)] = []
        for tag in tags {
            let type = attribute("type", in: tag)?.lowercased() ?? "text"
            guard type == "hidden" else { continue }
            guard let name = attribute("name", in: tag), !name.isEmpty else { continue }
            let rawValue = attribute("value", in: tag) ?? ""
            result.append((name: decodeHTML(name), value: decodeHTML(rawValue)))
        }
        return result
    }

    static func extractLoginError(from html: String) -> String? {
        let patterns = [
            #"alert\(\s*'([^']*)'\s*\)"#,
            #"alert\(\s*"([^"]*)"\s*\)"#,
            #"id="ctl00_lbl[^"]*"[^>]*>(.*?)</"#,
            #"class="[^"]*error[^"]*"[^>]*>(.*?)</"#
        ]
        for pattern in patterns {
            if let raw = html.firstMatch(pattern) {
                let cleaned = decodeHTML(raw.strippingTags)
                if !cleaned.isEmpty {
                    return cleaned
                }
            }
        }
        return nil
    }

    // MARK: - 课表表单与课程解析

    static func extractTimetableForm(from html: String) -> TimetableForm {
        let hidden = extractHiddenInputs(from: html)

        var semesters: [Semester] = []
        var selectedSemesterID = ""
        var semesterFieldName: String?

        let selectBlocks = html.regexGroups(#"<select\b([^>]*)>(.*?)</select>"#)
        for block in selectBlocks {
            guard block.count >= 2 else { continue }
            let attrs = block[0]
            let body = block[1]
            let fieldName = attribute("name", in: "<select \(attrs)>")
            let options = parseSelectOptions(body)
            let semesterOptions = options.filter {
                $0.text.contains("学期") || $0.text.range(of: #"\d{4}\s*[-–]\s*\d{4}"#, options: .regularExpression) != nil
            }
            guard !semesterOptions.isEmpty else { continue }

            semesterFieldName = fieldName.map(decodeHTML)
            semesters = semesterOptions.map { option in
                makeSemester(id: option.value, name: option.text)
            }
            if let selected = semesterOptions.first(where: { $0.isSelected }) {
                selectedSemesterID = selected.value
            } else if let first = semesters.first {
                selectedSemesterID = first.id
            }
            break
        }

        var queryButtonName: String?
        var queryButtonValue: String?
        for tag in matchTags(named: "input", in: html) {
            let type = attribute("type", in: tag)?.lowercased() ?? ""
            guard type == "submit" || type == "button" || type == "image" else { continue }
            let value = decodeHTML(attribute("value", in: tag) ?? "")
            let name = decodeHTML(attribute("name", in: tag) ?? "")
            if value.contains("查询") || name.localizedCaseInsensitiveContains("search") || name.localizedCaseInsensitiveContains("query") || name.localizedCaseInsensitiveContains("cx") {
                queryButtonName = name.isEmpty ? nil : name
                queryButtonValue = value.isEmpty ? "查询" : value
                break
            }
        }
        if queryButtonName == nil {
            let buttonBlocks = html.regexGroups(#"<button\b([^>]*)>(.*?)</button>"#)
            for block in buttonBlocks where block.count >= 2 {
                let text = decodeHTML(block[1].strippingTags)
                if text.contains("查询") {
                    if let name = attribute("name", in: "<button \(block[0])>") {
                        queryButtonName = decodeHTML(name)
                        queryButtonValue = text
                        break
                    }
                }
            }
        }

        return TimetableForm(
            semesters: semesters,
            selectedSemesterID: selectedSemesterID,
            semesterFieldName: semesterFieldName,
            queryButtonName: queryButtonName,
            queryButtonValue: queryButtonValue,
            hiddenFields: hidden
        )
    }

    static func parseTimetable(from html: String) -> [CourseOccurrence] {
        // 先定位主课表所在片段：在「未安排具体时间」之前，且包含「星期一」和「课程:」
        let primarySection: String
        if let range = html.range(of: "未安排具体时间") {
            primarySection = String(html[..<range.lowerBound])
        } else {
            primarySection = html
        }

        // 尽量精确匹配包含课表头「星期一」..「星期日」的 table；如果嵌套了外层布局表，取最后一个含「星期一」的 table 开始片段
        let searchRegion: String
        if let mondayRange = primarySection.range(of: "星期一", options: .backwards) {
            let prefix = primarySection[..<mondayRange.lowerBound]
            if let tableStart = prefix.range(of: "<table", options: .backwards) {
                searchRegion = String(primarySection[tableStart.lowerBound...])
            } else {
                searchRegion = primarySection
            }
        } else {
            searchRegion = primarySection
        }

        let gridHTML: String
        if let endTable = searchRegion.range(of: "</table>") {
            gridHTML = String(searchRegion[..<endTable.upperBound])
        } else {
            gridHTML = searchRegion
        }

        let cells = gridHTML.regexGroups(#"<td\b[^>]*>(.*?)</td>"#).compactMap { $0.first }
        var merged: [String: CourseOccurrence] = [:]
        var order: [String] = []

        for cellHTML in cells {
            let text = cellPlainText(cellHTML)
            guard text.contains("课程:") || text.contains("课程：") else { continue }

            let blocks = splitCourseBlocks(text)
            for block in blocks {
                guard let parsedItems = parseCourseBlock(block) else { continue }
                for item in parsedItems {
                    let key = "\(item.courseKey)|\(item.day)|\(item.period)|\(item.room)|\(item.teacher)"
                    if var existing = merged[key] {
                        existing.weeks = Array(Set(existing.weeks).union(item.weeks)).sorted()
                        merged[key] = existing
                    } else {
                        merged[key] = item
                        order.append(key)
                    }
                }
            }
        }

        return order.compactMap { merged[$0] }
    }

    // MARK: - 成绩解析

    static func parseGrades(from html: String) -> (grades: [GradeRecord], summary: EamsService.GradeSummary?) {
        let rows = html.regexGroups(#"<tr\b[^>]*>(.*?)</tr>"#).compactMap { $0.first }
        var grades: [GradeRecord] = []
        var seenIDs: Set<String> = []

        // 支持左右分栏（一行 8 列：左 4 列学位课程 + 右 4 列选修课程），也支持单栏 4 列表格
        var currentSingleCategory = "学位课程"

        for rowHTML in rows {
            let headerCells = rowHTML.regexGroups(#"<th\b[^>]*>(.*?)</th>"#)
                .compactMap { $0.first }
                .map { decodeHTML($0.strippingTags) }
            if headerCells.contains(where: { $0.contains("选修课程") }) && !headerCells.contains(where: { $0.contains("学位课程") }) {
                currentSingleCategory = "选修课程"
            } else if headerCells.contains(where: { $0.contains("学位课程") }) && !headerCells.contains(where: { $0.contains("选修课程") }) {
                currentSingleCategory = "学位课程"
            }

            let rawCellMatches = rowHTML.regexGroups(#"<td\b([^>]*)>(.*?)</td>"#)
            guard !rawCellMatches.isEmpty else { continue }

            struct GridCell {
                var colStart: Int
                var colspan: Int
                var text: String
            }
            var gridCells: [GridCell] = []
            var colCursor = 0
            for match in rawCellMatches where match.count >= 2 {
                let attrs = match[0]
                let spanText = attribute("colspan", in: "<td \(attrs)>")
                let span = max(1, Int(spanText ?? "1") ?? 1)
                let text = normalizeWhitespace(decodeHTML(match[1].strippingTags))
                gridCells.append(GridCell(colStart: colCursor, colspan: span, text: text))
                colCursor += span
            }

            if gridCells.count == 1 {
                let text = gridCells[0].text
                if text.contains("选修课程") { currentSingleCategory = "选修课程" }
                else if text.contains("学位课程") { currentSingleCategory = "学位课程" }
                continue
            }

            // 8 列双栏布局：0..3 为学位课程，4..7 为选修课程；单栏 4 列表格则沿用 currentSingleCategory
            let isDualPane = colCursor >= 8
            if isDualPane {
                let leftCells = gridCells.filter { $0.colStart < 4 && $0.colspan == 1 }.map(\.text)
                if leftCells.count == 4,
                   let left = makeGradeRecord(cells: leftCells, category: "学位课程", seenIDs: &seenIDs) {
                    grades.append(left)
                }
                let rightCells = gridCells.filter { $0.colStart >= 4 && $0.colspan == 1 }.map(\.text)
                if rightCells.count == 4,
                   let right = makeGradeRecord(cells: rightCells, category: "选修课程", seenIDs: &seenIDs) {
                    grades.append(right)
                }
            } else if gridCells.count == 4 && gridCells.allSatisfy({ $0.colspan == 1 }) {
                if let record = makeGradeRecord(
                    cells: gridCells.map(\.text),
                    category: currentSingleCategory,
                    seenIDs: &seenIDs
                ) {
                    grades.append(record)
                }
            }
        }

        let plain = normalizeWhitespace(decodeHTML(html.strippingTags))
        let earnedCredits = extractMetric(after: "已修学分", in: plain)
        let computedCredits = grades.reduce(0.0) { $0 + (Double($1.credit) ?? 0) }
        let totalCredits = earnedCredits ?? (grades.isEmpty ? nil : computedCredits)

        let summary: EamsService.GradeSummary?
        if grades.isEmpty && (earnedCredits ?? 0) == 0 {
            summary = nil
        } else {
            summary = EamsService.GradeSummary(
                count: grades.count,
                credits: totalCredits,
                gpa: nil
            )
        }

        return (grades, summary)
    }

    // MARK: - 内部解析细节

    static func inferGraduateSemesterMonday(
        semesterName: String,
        calendarSpans: [SemesterMatcher.CalendarSpan] = [],
        today: Date = Date()
    ) -> Date {
        SemesterMatcher.inferMonday(
            for: Semester(id: "", name: semesterName),
            calendarSpans: calendarSpans,
            today: today
        ) ?? SemesterMatcher.mondayOfWeek(containing: today)
    }

    private struct SelectOption {
        var value: String
        var text: String
        var isSelected: Bool
    }

    private static func parseSelectOptions(_ body: String) -> [SelectOption] {
        let matches = body.regexGroups(#"<option\b([^>]*)>(.*?)</option>"#)
        return matches.compactMap { groups in
            guard groups.count >= 2 else { return nil }
            let tag = "<option \(groups[0])>"
            let text = normalizeWhitespace(decodeHTML(groups[1].strippingTags))
            let value = decodeHTML(attribute("value", in: tag) ?? text)
            let isSelected = groups[0].range(of: #"\bselected\b"#, options: [.regularExpression, .caseInsensitive]) != nil
            return SelectOption(value: value, text: text, isSelected: isSelected)
        }
    }

    private static func makeSemester(id: String, name: String) -> Semester {
        let cleaned = normalizeWhitespace(name)
        let year = cleaned.firstMatch(#"(\d{4}\s*[-–]\s*\d{4})"#)?
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "–", with: "-")
        var termName: String?
        if let range = cleaned.range(of: #"\d{4}\s*[-–]\s*\d{4}"#, options: .regularExpression) {
            let tail = String(cleaned[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty {
                termName = tail
            }
        }
        return Semester(
            id: id,
            name: cleaned,
            schoolYear: year,
            termName: termName,
            startDate: nil
        )
    }

    private static func splitCourseBlocks(_ cellText: String) -> [String] {
        let normalized = cellText
            .replacingOccurrences(of: "课程：", with: "课程:")
            .replacingOccurrences(of: "班级：", with: "班级:")
            .replacingOccurrences(of: "主讲教师：", with: "主讲教师:")
        guard let re = try? NSRegularExpression(pattern: #"课程:"#) else { return [normalized] }
        let ns = normalized as NSString
        let matches = re.matches(in: normalized, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [] }

        var blocks: [String] = []
        for (idx, match) in matches.enumerated() {
            let start = match.range.location
            let end = (idx + 1 < matches.count) ? matches[idx + 1].range.location : ns.length
            let slice = ns.substring(with: NSRange(location: start, length: end - start))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !slice.isEmpty {
                blocks.append(slice)
            }
        }
        return blocks
    }

    private static func parseCourseBlock(_ block: String) -> [CourseOccurrence]? {
        let lines = block
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let joined = lines.joined(separator: "\n")

        // 课程名：位于 `课程:` 之后，直到换行或 `班级:` / `(` / `主讲教师:`
        guard let courseName = joined.firstMatch(#"课程:([^\n]+)"#)?
            .replacingOccurrences(of: #"\s*(班级:|主讲教师:).*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !courseName.isEmpty else {
            return nil
        }

        // 教师：位于 `主讲教师:` 之后
        let teacher = joined.firstMatch(#"主讲教师:([^\n]+)"#)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // 星期与节次：例如 `星期三 1-4节` 或 `星期五 3节`
        guard let dayPeriodGroups = joined.regexGroups(#"(星期[一二三四五六日天])\s*(\d+)(?:\s*[-–~]\s*(\d+))?\s*节"#).first,
              dayPeriodGroups.count >= 2,
              let day = parseWeekday(dayPeriodGroups[0]),
              let startPeriod = Int(dayPeriodGroups[1]) else {
            return nil
        }
        let endPeriod = (dayPeriodGroups.count >= 3 && !dayPeriodGroups[2].isEmpty)
            ? (Int(dayPeriodGroups[2]) ?? startPeriod)
            : startPeriod
        let lowerPeriod = max(1, min(startPeriod, endPeriod))
        let upperPeriod = min(16, max(startPeriod, endPeriod))

        // 上课周次：如 `3-8周:连续周`、`1-16周:单周`、`2-14周:双周`、`1,3,5-8周`
        let weeks = parseWeeks(from: joined)
        guard !weeks.isEmpty else { return nil }

        // 教室：优先从周次行前面的括号 `(教2-410)` 中取；注意班级名自己也可能含全角括号，所以专门找不带班级前缀且含短括号或位于周次前的英文括号
        let room = extractRoom(from: lines)

        let courseKey = normalizedCourseKey(courseName)
        return (lowerPeriod...upperPeriod).map { period in
            CourseOccurrence(
                id: "grad-\(courseKey)-\(day)-\(period)-\(room)-\(teacher)",
                courseKey: courseKey,
                name: courseName,
                teacher: teacher,
                room: room,
                day: day,
                period: period,
                weeks: weeks,
                isRemote: room.contains("线上") || room.contains("网络"),
                isPlaceholder: false
            )
        }
    }

    private static func extractRoom(from lines: [String]) -> String {
        // 典型形态：`(教2-410)` 单独一行，或嵌在 `班级:xxx(教2-410)` 末尾
        for line in lines {
            if line.hasPrefix("课程:") || line.hasPrefix("主讲教师:") { continue }
            if line.contains("周") && line.contains("星期") { continue }
            if line.hasPrefix("("), line.hasSuffix(")"), line.count > 2 {
                return String(line.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        for line in lines {
            if line.hasPrefix("课程:") || line.hasPrefix("主讲教师:") { continue }
            if let match = line.regexGroups(#"\(([^()]+)\)\s*$"#).last?.first {
                let trimmed = match.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, trimmed != "专硕", trimmed != "学硕" {
                    return trimmed
                }
            }
        }
        return ""
    }

    private static func parseWeekday(_ text: String) -> Int? {
        switch text {
        case "星期一": return 1
        case "星期二": return 2
        case "星期三": return 3
        case "星期四": return 4
        case "星期五": return 5
        case "星期六": return 6
        case "星期日", "星期天": return 7
        default: return nil
        }
    }

    private static func parseWeeks(from text: String) -> [Int] {
        // 优先匹配 `1-16周:连续周` / `1-16周:单周` / `2-16周:双周` / `1,3,5-8周`
        let candidates = text.regexGroups(#"(?:第)?(\d+(?:\s*[-–~]\s*\d+)?(?:\s*[,，]\s*\d+(?:\s*[-–~]\s*\d+)?)*)\s*周(?:\s*[:：]\s*([^\s\n]+))?"#)
        var weeks: Set<Int> = []
        for match in candidates {
            guard let expr = match.first, !expr.isEmpty else { continue }
            let qualifier = match.count >= 2 ? match[1] : ""
            let isOdd = qualifier.contains("单")
            let isEven = qualifier.contains("双")

            for part in expr.components(separatedBy: CharacterSet(charactersIn: ",，")) {
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                let bounds = trimmed.components(separatedBy: CharacterSet(charactersIn: "-–~"))
                    .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                if bounds.count == 2 {
                    let lo = max(1, min(bounds[0], bounds[1]))
                    let hi = min(30, max(bounds[0], bounds[1]))
                    for w in lo...hi {
                        if isOdd && w % 2 == 0 { continue }
                        if isEven && w % 2 != 0 { continue }
                        weeks.insert(w)
                    }
                } else if bounds.count == 1, let single = bounds.first, (1...30).contains(single) {
                    if isOdd && single % 2 == 0 { continue }
                    if isEven && single % 2 != 0 { continue }
                    weeks.insert(single)
                }
            }
        }
        return weeks.sorted()
    }

    private static func normalizedCourseKey(_ name: String) -> String {
        let stripped = name.replacingOccurrences(of: #"\s+"#, with: "", options: .regularExpression)
        return stripped.isEmpty ? name : stripped
    }

    private static func makeGradeRecord(
        cells: [String],
        category: String,
        seenIDs: inout Set<String>
    ) -> GradeRecord? {
        guard cells.count >= 4 else { return nil }
        let course = cells[0]
        let credit = cells[1]
        let term = cells[2]
        let score = cells[3]

        guard !course.isEmpty else { return nil }
        let ignored = [
            "课程", "没查询到相关内容", "暂无数据", "学分", "成绩",
            "学号", "姓名", "学位学分", "选修学分", "已修学分", "应修学分",
            "教学实践", "社会实践", "学术报告", "开题报告"
        ]
        if ignored.contains(course) || course.contains("没查询到相关内容") || course.contains("学分:") {
            return nil
        }

        let baseID = "grad-\(category)-\(term)-\(course)"
        var uniqueID = baseID
        var index = 2
        while seenIDs.contains(uniqueID) {
            uniqueID = "\(baseID)-\(index)"
            index += 1
        }
        seenIDs.insert(uniqueID)

        return GradeRecord(
            id: uniqueID,
            course: course,
            code: category,
            credit: credit,
            score: score,
            gpa: "",
            term: term,
            components: []
        )
    }

    private static func extractMetric(after label: String, in text: String) -> Double? {
        guard let raw = text.firstMatch(#"\#(label)\s*[:：]?\s*(\d+(?:\.\d+)?)"#) else {
            return nil
        }
        return Double(raw)
    }

    // MARK: - 通用 HTML 辅助

    private static func matchTags(named name: String, in html: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: "<\(name)\\b[^>]*>", options: [.caseInsensitive]) else {
            return []
        }
        let ns = html as NSString
        return re.matches(in: html, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\\b\(NSRegularExpression.escapedPattern(for: name))\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))"
        guard let groups = tag.regexGroups(pattern).first else { return nil }
        for g in groups where !g.isEmpty {
            return g
        }
        // 处理空值属性如 value=""
        if tag.range(of: "\\b\(NSRegularExpression.escapedPattern(for: name))\\s*=\\s*(?:\"\"|'')", options: [.regularExpression, .caseInsensitive]) != nil {
            return ""
        }
        return nil
    }

    private static func cellPlainText(_ html: String) -> String {
        let withNewlines = html
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"</(p|div|tr|li|span)>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        let stripped = withNewlines.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let decoded = decodeHTML(stripped)
        return decoded
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private static func normalizeWhitespace(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
    }
}
