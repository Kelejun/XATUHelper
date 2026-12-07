import Foundation

struct FreeClassroomOption: Identifiable, Hashable, Codable {
    var id: String
    var name: String
}

struct FreeClassroomOptions: Equatable {
    var campuses: [FreeClassroomOption]
    var buildings: [FreeClassroomOption]
    var types: [FreeClassroomOption]

    static let fallback = FreeClassroomOptions(
        campuses: [
            FreeClassroomOption(id: "4", name: "未央"),
            FreeClassroomOption(id: "1", name: "金花"),
            FreeClassroomOption(id: "22", name: "XJCL试读")
        ],
        buildings: [
            FreeClassroomOption(id: "8", name: "教1楼"),
            FreeClassroomOption(id: "7", name: "教2楼"),
            FreeClassroomOption(id: "6", name: "教3楼"),
            FreeClassroomOption(id: "5", name: "教4楼"),
            FreeClassroomOption(id: "4", name: "教5楼"),
            FreeClassroomOption(id: "3", name: "教6楼"),
            FreeClassroomOption(id: "82", name: "教7楼"),
            FreeClassroomOption(id: "83", name: "教8楼"),
            FreeClassroomOption(id: "81", name: "教9楼"),
            FreeClassroomOption(id: "15", name: "工1楼"),
            FreeClassroomOption(id: "14", name: "工2楼"),
            FreeClassroomOption(id: "13", name: "工3楼"),
            FreeClassroomOption(id: "12", name: "工4楼"),
            FreeClassroomOption(id: "11", name: "工5楼"),
            FreeClassroomOption(id: "10", name: "工6楼"),
            FreeClassroomOption(id: "9", name: "工7楼"),
            FreeClassroomOption(id: "24", name: "教一楼"),
            FreeClassroomOption(id: "22", name: "教二楼"),
            FreeClassroomOption(id: "23", name: "教三楼"),
            FreeClassroomOption(id: "19", name: "教四楼"),
            FreeClassroomOption(id: "21", name: "教五楼"),
            FreeClassroomOption(id: "20", name: "教六楼"),
            FreeClassroomOption(id: "17", name: "金花行政楼"),
            FreeClassroomOption(id: "121", name: "大学生活动中心"),
            FreeClassroomOption(id: "2", name: "未央实验室"),
            FreeClassroomOption(id: "61", name: "未央室内体育馆"),
            FreeClassroomOption(id: "1", name: "未央操场"),
            FreeClassroomOption(id: "18", name: "金花操场"),
            FreeClassroomOption(id: "16", name: "中试基地"),
            FreeClassroomOption(id: "41", name: "在线平台_未央"),
            FreeClassroomOption(id: "42", name: "在线平台_金花")
        ],
        types: [
            FreeClassroomOption(id: "2", name: "多媒体"),
            FreeClassroomOption(id: "1", name: "普通"),
            FreeClassroomOption(id: "10", name: "计算机房"),
            FreeClassroomOption(id: "3", name: "语音室"),
            FreeClassroomOption(id: "5", name: "实验室"),
            FreeClassroomOption(id: "4", name: "画室"),
            FreeClassroomOption(id: "6", name: "实习工厂"),
            FreeClassroomOption(id: "7", name: "物理实验室"),
            FreeClassroomOption(id: "8", name: "电工实验室"),
            FreeClassroomOption(id: "11", name: "电子实验室"),
            FreeClassroomOption(id: "13", name: "设计室"),
            FreeClassroomOption(id: "14", name: "专用教室"),
            FreeClassroomOption(id: "15", name: "专业合班"),
            FreeClassroomOption(id: "101", name: "多媒体（圣理工国际专用）"),
            FreeClassroomOption(id: "81", name: "室内体育"),
            FreeClassroomOption(id: "12", name: "操场"),
            FreeClassroomOption(id: "41", name: "办公室"),
            FreeClassroomOption(id: "61", name: "虚拟场地")
        ]
    )
}

enum FreeClassroomQueryMode: String, CaseIterable, Identifiable {
    case period = "0"
    case time = "1"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .period: return "按节次"
        case .time: return "按时间"
        }
    }
}

struct FreeClassroomQuery: Equatable {
    var date: Date
    var mode: FreeClassroomQueryMode = .period
    var startPeriod: Int = 1
    var endPeriod: Int = 2
    var startTime: String = "08:20"
    var endTime: String = "10:00"
    var campusID: String = "4"
    var buildingID: String = ""
    var typeID: String = ""
    var minSeats: Int?
    var keyword: String = ""
    var pageNo: Int = 1
    var pageSize: Int = 1000
    var orderBy: String = "classroom.name asc"

    var clampedStartPeriod: Int {
        min(max(startPeriod, 1), 12)
    }

    var clampedEndPeriod: Int {
        min(max(endPeriod, clampedStartPeriod), 12)
    }

    func formattedDate(in calendar: Calendar = FreeClassroomScheduleHelper.beijingCalendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 2026
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}

struct FreeClassroom: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var building: String
    var campus: String
    var type: String
    var capacity: Int
}

struct FreeClassroomSearchResult: Equatable {
    var items: [FreeClassroom]
    var totalCount: Int
    var fetchedAt: Date
}

enum FreeClassroomScheduleHelper {
    static var beijingCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return calendar
    }()

    /// 根据当前时刻推算最合适的空教室查询日期与节次（仅覆盖教务系统支持的 1...12 节）。
    static func defaultSelection(
        at now: Date,
        schedule: PeriodScheduleConfig = .xatuDefault,
        calendar: Calendar = beijingCalendar
    ) -> (date: Date, startPeriod: Int, endPeriod: Int) {
        let slots = Array(schedule.normalized().slots.prefix(12))
        let components = calendar.dateComponents([.hour, .minute], from: now)
        let nowMinutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        let today = calendar.startOfDay(for: now)

        for slot in slots {
            guard let endMinutes = PeriodScheduleConfig.parseMinutes(slot.end) else { continue }
            if endMinutes > nowMinutes {
                let period = min(max(slot.period, 1), 12)
                if period % 2 == 1 {
                    return (today, period, min(period + 1, 12))
                }
                // 偶数节正在进行或前一小节刚下课，默认只查本节，避免漏掉上一节刚下课的空教室。
                return (today, period, period)
            }
        }

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        return (tomorrow, 1, 2)
    }

    /// 常见教学楼排序：教1~教9 -> 教一~教六 -> 工1~工7 -> 其他按名称。
    static func buildingSortRank(_ building: String) -> (Int, Int, String) {
        let trimmed = building.trimmingCharacters(in: .whitespacesAndNewlines)
        if let num = trimmed.firstMatch(#"^教(\d+)楼$"#).flatMap(Int.init) {
            return (0, num, trimmed)
        }
        let chineseDigits: [String: Int] = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        if let ch = trimmed.firstMatch(#"^教([一二三四五六七八九])楼$"#), let num = chineseDigits[ch] {
            return (1, num, trimmed)
        }
        if let num = trimmed.firstMatch(#"^工(\d+)楼$"#).flatMap(Int.init) {
            return (2, num, trimmed)
        }
        return (3, 0, trimmed)
    }
}

enum FreeClassroomParser {
    static func parseOptions(html: String) -> FreeClassroomOptions {
        let campuses = parseSelectOptions(
            in: html,
            selectPatterns: [
                #"(?is)<select[^>]*\bid\s*=\s*["']campus["'][^>]*>([\s\S]*?)</select>"#,
                #"(?is)<select[^>]*\bname\s*=\s*["']classroom\.campus\.id["'][^>]*>([\s\S]*?)</select>"#
            ]
        )
        let buildings = parseSelectOptions(
            in: html,
            selectPatterns: [
                #"(?is)<select[^>]*\bid\s*=\s*["']building["'][^>]*>([\s\S]*?)</select>"#,
                #"(?is)<select[^>]*\bname\s*=\s*["']classroom\.building\.id["'][^>]*>([\s\S]*?)</select>"#
            ]
        )
        let types = parseSelectOptions(
            in: html,
            selectPatterns: [
                #"(?is)<select[^>]*\bid\s*=\s*["']type["'][^>]*>([\s\S]*?)</select>"#,
                #"(?is)<select[^>]*\bname\s*=\s*["']classroom\.type\.id["'][^>]*>([\s\S]*?)</select>"#
            ]
        )

        return FreeClassroomOptions(
            campuses: campuses.isEmpty ? FreeClassroomOptions.fallback.campuses : campuses,
            buildings: buildings.isEmpty ? FreeClassroomOptions.fallback.buildings : buildings,
            types: types.isEmpty ? FreeClassroomOptions.fallback.types : types
        )
    }

    static func parseSearchResult(html: String, fetchedAt: Date = Date()) -> FreeClassroomSearchResult {
        let tableHTML = html.firstMatch(#"(?is)<table[^>]*class\s*=\s*["'][^"']*\bgridtable\b[^"']*["'][^>]*>([\s\S]*?)</table>"#) ?? html

        var nameColumn = 1
        var buildingColumn = 2
        var campusColumn = 3
        var typeColumn = 4
        var capacityColumn = 5

        if let thead = tableHTML.firstMatch(#"(?is)<thead[^>]*>([\s\S]*?)</thead>"#) {
            let headers = thead.regexGroups(#"(?is)<th\b[^>]*>([\s\S]*?)</th>"#)
                .compactMap { $0.first }
                .map { decodeEntities($0.strippingTags) }
            if !headers.isEmpty {
                if let idx = headers.firstIndex(where: { $0.contains("名称") }) { nameColumn = idx }
                if let idx = headers.firstIndex(where: { $0.contains("教学楼") }) { buildingColumn = idx }
                if let idx = headers.firstIndex(where: { $0.contains("校区") }) { campusColumn = idx }
                if let idx = headers.firstIndex(where: { $0.contains("设备") || $0.contains("类型") }) { typeColumn = idx }
                if let idx = headers.firstIndex(where: { $0.contains("容量") }) { capacityColumn = idx }
            }
        }

        let bodyHTML = tableHTML.firstMatch(#"(?is)<tbody[^>]*>([\s\S]*?)</tbody>"#) ?? tableHTML
        let rowMatches = bodyHTML.regexGroups(#"(?is)<tr\b([^>]*)>([\s\S]*?)</tr>"#)

        var items: [FreeClassroom] = []
        var seenIDs = Set<String>()

        for row in rowMatches {
            guard row.count >= 2 else { continue }
            let attrs = row[0]
            let content = row[1]
            let hasGridDataClass = attrs.range(of: #"(?i)\bgriddata-(?:even|odd)\b"#, options: .regularExpression) != nil
            let cells = content.regexGroups(#"(?is)<td\b[^>]*>([\s\S]*?)</td>"#)
                .compactMap { $0.first }
                .map { cleanCellText($0) }

            guard hasGridDataClass ? cells.count >= 5 : cells.count >= 6 else { continue }
            guard let name = cell(cells, at: nameColumn), !name.isEmpty else { continue }

            let building = cell(cells, at: buildingColumn) ?? ""
            let campus = cell(cells, at: campusColumn) ?? ""
            let type = cell(cells, at: typeColumn) ?? ""
            let rawCapacity = cell(cells, at: capacityColumn) ?? ""
            let capacity = Int(rawCapacity.firstMatch(#"(\d+)"#) ?? "") ?? 0

            let baseID = "\(campus)|\(building)|\(name)"
            var resolvedID = baseID
            if seenIDs.contains(resolvedID) {
                resolvedID = "\(baseID)|\(items.count)"
            }
            seenIDs.insert(resolvedID)

            items.append(
                FreeClassroom(
                    id: resolvedID,
                    name: name,
                    building: building,
                    campus: campus,
                    type: type,
                    capacity: capacity
                )
            )
        }

        let totalFromPager = html.firstMatch(#"(?is)of\s*<strong>\s*(\d+)\s*</strong>"#).flatMap(Int.init)
        let totalCount = totalFromPager ?? items.count

        return FreeClassroomSearchResult(
            items: items,
            totalCount: max(totalCount, items.count),
            fetchedAt: fetchedAt
        )
    }

    private static func parseSelectOptions(in html: String, selectPatterns: [String]) -> [FreeClassroomOption] {
        var selectBody: String?
        for pattern in selectPatterns {
            if let matched = html.firstMatch(pattern), !matched.isEmpty {
                selectBody = matched
                break
            }
        }
        guard let selectBody else { return [] }

        var options: [FreeClassroomOption] = []
        var seen = Set<String>()

        for match in selectBody.regexGroups(#"(?is)<option\b([^>]*)>([\s\S]*?)</option>"#) {
            guard match.count >= 2 else { continue }
            let attrs = match[0]
            let rawValue = attrs.firstMatch(#"(?is)\bvalue\s*=\s*["']([^"']*)["']"#)
                ?? attrs.firstMatch(#"(?is)\bvalue\s*=\s*([^\s>]+)"#)
                ?? ""
            let value = decodeEntities(rawValue).trimmingCharacters(in: .whitespacesAndNewlines)
            let label = cleanCellText(match[1])

            guard !value.isEmpty, !label.isEmpty, label != "..." else { continue }
            guard seen.insert(value).inserted else { continue }
            options.append(FreeClassroomOption(id: value, name: label))
        }

        return options
    }

    private static func cell(_ cells: [String], at index: Int) -> String? {
        guard index >= 0, index < cells.count else { return nil }
        return cells[index]
    }

    private static func cleanCellText(_ raw: String) -> String {
        decodeEntities(raw.strippingTags)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }
}
