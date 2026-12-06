import Foundation

enum TimetableMemberID {
    static let selfID = "__self__"
}

/// 课表分享的隐私模式
enum PeerShareMode: Int, Codable, Hashable {
    case full = 0
    case busyOnly = 1

    var title: String {
        switch self {
        case .full: return "完整课表"
        case .busyOnly: return "仅忙闲"
        }
    }
}

/// 已导入的好友课表快照，按账号与学期独立归档，不参与本人提醒、日历和小组件。
struct PeerTimetable: Identifiable, Codable, Hashable {
    /// 分享方本地生成的稳定 8 位随机标识（手动外校成员带 manual- 前缀）
    var id: String
    var nickname: String
    var semesterID: String
    var semesterName: String
    var mode: PeerShareMode
    var colorIndex: Int
    var importedAt: Date
    var occurrences: [CourseOccurrence]
    /// 是否为手动创建的外校课表（兼容旧归档 JSON，缺省为 nil）
    var isManual: Bool? = nil
    /// 可选学校名称（主要用于外校课表）
    var schoolName: String? = nil
    /// 周次对齐偏移：查看本校第 W 周时读取对方的 W + offset 周（例如外校早开学 1 周则为 +1）
    var weekOffset: Int? = nil
    /// 对方学期的第 1 周周一日期（yyyy-MM-dd），用于跨校自动对齐周次与后续提示
    var weekOneMonday: String? = nil
    /// 对方学期的节次作息时间表（v2 二维码携带，可选）
    var periodSchedule: PeriodScheduleConfig? = nil

    var isManualPeer: Bool { isManual == true }
    var effectiveWeekOffset: Int { weekOffset ?? 0 }

    var trimmedSchoolName: String {
        (schoolName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var badgeText: String {
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "友" }
        return String(first)
    }

    var contentSummaryLabel: String {
        Self.describeContent(mode: mode, occurrences: occurrences)
    }

    var allCourseBlocks: [CourseBlock] {
        occurrences.courseBlocks()
    }

    static func weekOffsetLabel(_ offset: Int) -> String {
        if offset == 0 { return "与本校同步" }
        return offset > 0 ? "比本校早 \(offset) 周" : "比本校晚 \(-offset) 周"
    }

    private static let shanghaiTimeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current

    private static var shanghaiCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = shanghaiTimeZone
        return calendar
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func normalizeWeekOneMonday(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        guard let parsed = dayFormatter.date(from: trimmed) else { return nil }
        return formatWeekOneMonday(parsed)
    }

    static func formatWeekOneMonday(_ date: Date) -> String {
        let calendar = shanghaiCalendar
        let startOfDay = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: startOfDay)
        let daysFromMonday = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -daysFromMonday, to: startOfDay) ?? startOfDay
        return dayFormatter.string(from: monday)
    }

    static func alignedWeekOffset(localWeekOneMonday: String?, peerWeekOneMonday: String?) -> Int? {
        guard let localKey = normalizeWeekOneMonday(localWeekOneMonday),
              let peerKey = normalizeWeekOneMonday(peerWeekOneMonday),
              let localDate = dayFormatter.date(from: localKey),
              let peerDate = dayFormatter.date(from: peerKey) else {
            return nil
        }
        let dayDiff = shanghaiCalendar.dateComponents([.day], from: peerDate, to: localDate).day ?? 0
        let weeks = dayDiff / 7
        return (-6...6).contains(weeks) ? weeks : nil
    }

    static func describeContent(mode: PeerShareMode, occurrences: [CourseOccurrence]) -> String {
        if mode == .busyOnly { return "仅忙闲" }
        let hasName = occurrences.contains { !$0.name.isEmpty && $0.name != "有课" }
        let hasRoom = occurrences.contains { !$0.room.isEmpty }
        let hasTeacher = occurrences.contains { !$0.teacher.isEmpty }
        if !hasName && !hasRoom && !hasTeacher { return "仅忙闲" }
        if hasName && hasRoom && hasTeacher { return "完整课表" }
        var parts: [String] = []
        if hasName { parts.append("课程名") }
        if hasRoom { parts.append("教室") }
        if hasTeacher { parts.append("教师") }
        return "含" + parts.joined(separator: "·")
    }

    func occurrences(in week: Int) -> [CourseOccurrence] {
        let targetWeek = week + effectiveWeekOffset
        guard (1...30).contains(targetWeek) else { return [] }
        return occurrences.filter { $0.weeks.contains(targetWeek) }
    }

    func blocks(in week: Int) -> [CourseBlock] {
        occurrences(in: week).courseBlocks()
    }

    /// 查找指定时间段内已有重叠课程（可排除正在编辑的旧 occurrenceIDs）
    func conflictingBlocks(
        day: Int,
        startPeriod: Int,
        endPeriod: Int,
        weeks: [Int],
        excludingOccurrenceIDs excluded: Set<String> = []
    ) -> [CourseBlock] {
        let targetWeeks = Set(weeks.filter { (1...30).contains($0) })
        guard !targetWeeks.isEmpty else { return [] }
        let remaining = occurrences.filter { !excluded.contains($0.id) }
        return remaining.courseBlocks().filter { block in
            block.day == day
                && block.startPeriod <= endPeriod
                && block.endPeriod >= startPeriod
                && !targetWeeks.isDisjoint(with: block.weeks)
        }
    }

    mutating func addManualCourse(
        name: String,
        teacher: String,
        room: String,
        day: Int,
        startPeriod: Int,
        endPeriod: Int,
        weeks: [Int]
    ) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTeacher = teacher.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)
        let validWeeks = Array(Set(weeks.filter { (1...30).contains($0) })).sorted()
        let maxPeriod = PeriodScheduleConfig.maxPeriodCount
        guard !cleanName.isEmpty,
              (1...7).contains(day),
              (1...maxPeriod).contains(startPeriod),
              (startPeriod...maxPeriod).contains(endPeriod),
              !validWeeks.isEmpty else { return }

        // 同名课程复用同一 courseKey，保证单人周课表内配色一致
        let existingKey = occurrences.first(where: { $0.name == cleanName })?.courseKey
        let courseKey = existingKey ?? "ext-\(id)-\(String(UUID().uuidString.prefix(8)).lowercased())"
        let seriesID = "local-\(String(UUID().uuidString.prefix(8)).lowercased())"

        for period in startPeriod...endPeriod {
            occurrences.append(CourseOccurrence(
                id: "\(seriesID)|\(day)-\(period)",
                courseKey: courseKey,
                name: cleanName,
                teacher: cleanTeacher,
                room: cleanRoom,
                day: day,
                period: period,
                weeks: validWeeks,
                isRemote: false,
                isPlaceholder: false
            ))
        }
        importedAt = Date()
    }

    mutating func updateManualCourse(
        replacingOccurrenceIDs oldIDs: [String],
        name: String,
        teacher: String,
        room: String,
        day: Int,
        startPeriod: Int,
        endPeriod: Int,
        weeks: [Int]
    ) {
        let idSet = Set(oldIDs)
        occurrences.removeAll { idSet.contains($0.id) }
        addManualCourse(
            name: name,
            teacher: teacher,
            room: room,
            day: day,
            startPeriod: startPeriod,
            endPeriod: endPeriod,
            weeks: weeks
        )
    }

    mutating func removeManualCourse(occurrenceIDs: [String]) {
        let idSet = Set(occurrenceIDs)
        occurrences.removeAll { idSet.contains($0.id) }
        importedAt = Date()
    }
}

/// 参与当前课表展示的一位成员（「我」或某位好友）
struct TimetableParticipant: Identifiable, Hashable {
    var id: String
    var name: String
    var badge: String
    var colorIndex: Int
    var isSelf: Bool
    var mode: PeerShareMode
    var blocks: [CourseBlock]
}

/// 双人同屏对比时的布局项：重叠区间左右 50% 分栏，无重叠则独占整列。
struct DualGridItem: Identifiable, Hashable {
    var id: String
    var participant: TimetableParticipant
    var blocks: [CourseBlock]
    var day: Int
    var startPeriod: Int
    var endPeriod: Int
    var columnIndex: Int
    var columnCount: Int

    var span: Int { max(1, endPeriod - startPeriod + 1) }
}

/// 多人查空课：单节次下某位有课成员的汇总
struct GroupBusyEntry: Identifiable, Hashable {
    var participant: TimetableParticipant
    var blocks: [CourseBlock]
    var id: String { participant.id }
}

/// 多人查空课：单天单节的忙闲状态
struct GroupCellSummary: Identifiable, Hashable {
    var day: Int
    var period: Int
    var busyEntries: [GroupBusyEntry]
    var freeParticipants: [TimetableParticipant]

    var id: String { "\(day)-\(period)" }
    var isAllFree: Bool { busyEntries.isEmpty }
    var totalCount: Int { busyEntries.count + freeParticipants.count }
}

/// 多人查空课：网格中按列合并后的连续块（避免相同状态一节一节过于零碎）
struct GroupGridRun: Identifiable, Hashable {
    var day: Int
    var startPeriod: Int
    var endPeriod: Int
    var busyEntries: [GroupBusyEntry]
    var freeParticipants: [TimetableParticipant]

    var id: String { "\(day)-\(startPeriod)-\(endPeriod)" }
    var span: Int { max(1, endPeriod - startPeriod + 1) }
    var isAllFree: Bool { busyEntries.isEmpty }
    var totalCount: Int { busyEntries.count + freeParticipants.count }

    var weekdayLabel: String {
        let labels = ["一", "二", "三", "四", "五", "六", "日"]
        return labels[max(0, min(6, day - 1))]
    }

    var periodText: String {
        startPeriod == endPeriod ? "第 \(startPeriod) 节" : "第 \(startPeriod)-\(endPeriod) 节"
    }
}

/// 共同空课的连续时间段
struct CommonFreeSlot: Identifiable, Hashable {
    var day: Int
    var startPeriod: Int
    var endPeriod: Int

    var id: String { "\(day)-\(startPeriod)-\(endPeriod)" }

    var weekdayLabel: String {
        let labels = ["一", "二", "三", "四", "五", "六", "日"]
        return labels[max(0, min(6, day - 1))]
    }

    var periodText: String {
        startPeriod == endPeriod ? "第 \(startPeriod) 节" : "第 \(startPeriod)-\(endPeriod) 节"
    }
}

enum MultiTimetablePlanner {
    private struct OwnerSlotGroup {
        var ownerIndex: Int
        var participant: TimetableParticipant
        var day: Int
        var start: Int
        var end: Int
        var blocks: [CourseBlock]
    }

    /// 计算双人同屏对比布局：同天有任意节次交叠的连通组自动左 0 右 1 分栏，未交叠则独占全宽。
    static func dualLayoutItems(
        first: TimetableParticipant,
        second: TimetableParticipant,
        dayCount: Int
    ) -> [DualGridItem] {
        let firstGroups = groupedSlots(for: first, ownerIndex: 0, dayCount: dayCount)
        let secondGroups = groupedSlots(for: second, ownerIndex: 1, dayCount: dayCount)
        let byDay = Dictionary(grouping: firstGroups + secondGroups, by: \.day)

        var output: [DualGridItem] = []
        for day in 1...max(1, dayCount) {
            let sorted = (byDay[day] ?? []).sorted {
                ($0.start, $0.end, $0.ownerIndex) < ($1.start, $1.end, $1.ownerIndex)
            }
            guard !sorted.isEmpty else { continue }

            var clusters: [[OwnerSlotGroup]] = []
            var clusterMaxEnd = 0
            for group in sorted {
                if !clusters.isEmpty, group.start <= clusterMaxEnd {
                    clusters[clusters.count - 1].append(group)
                    clusterMaxEnd = max(clusterMaxEnd, group.end)
                } else {
                    clusters.append([group])
                    clusterMaxEnd = group.end
                }
            }

            for cluster in clusters {
                let owners = Set(cluster.map(\.ownerIndex))
                let split = owners.count > 1
                for item in cluster {
                    let blockIDs = item.blocks.map(\.id).joined(separator: ",")
                    output.append(DualGridItem(
                        id: "\(item.participant.id)|\(item.day)|\(item.start)-\(item.end)|\(blockIDs)",
                        participant: item.participant,
                        blocks: item.blocks,
                        day: item.day,
                        startPeriod: item.start,
                        endPeriod: item.end,
                        columnIndex: split ? item.ownerIndex : 0,
                        columnCount: split ? 2 : 1
                    ))
                }
            }
        }

        return output.sorted {
            ($0.day, $0.startPeriod, $0.columnIndex, $0.id) < ($1.day, $1.startPeriod, $1.columnIndex, $1.id)
        }
    }

    private static func groupedSlots(
        for participant: TimetableParticipant,
        ownerIndex: Int,
        dayCount: Int
    ) -> [OwnerSlotGroup] {
        var groups: [OwnerSlotGroup] = []
        let sorted = participant.blocks
            .filter { $0.day >= 1 && $0.day <= dayCount }
            .sorted { ($0.day, $0.startPeriod, $0.endPeriod, $0.id) < ($1.day, $1.startPeriod, $1.endPeriod, $1.id) }

        for block in sorted {
            if let last = groups.last, last.day == block.day, block.startPeriod <= last.end {
                groups[groups.count - 1].blocks.append(block)
                groups[groups.count - 1].end = max(last.end, block.endPeriod)
            } else {
                groups.append(OwnerSlotGroup(
                    ownerIndex: ownerIndex,
                    participant: participant,
                    day: block.day,
                    start: block.startPeriod,
                    end: block.endPeriod,
                    blocks: [block]
                ))
            }
        }
        return groups
    }

    /// 计算多人（≥3 人）每个 `(day, period)` 格子的忙闲摘要
    static func groupCells(
        participants: [TimetableParticipant],
        dayCount: Int,
        periodCount: Int
    ) -> [GroupCellSummary] {
        guard !participants.isEmpty, dayCount > 0, periodCount > 0 else { return [] }
        var cells: [GroupCellSummary] = []
        cells.reserveCapacity(dayCount * periodCount)

        for day in 1...dayCount {
            for period in 1...periodCount {
                var busy: [GroupBusyEntry] = []
                var free: [TimetableParticipant] = []
                for participant in participants {
                    let matched = participant.blocks.filter {
                        $0.day == day && $0.startPeriod <= period && period <= $0.endPeriod
                    }
                    if matched.isEmpty {
                        free.append(participant)
                    } else {
                        busy.append(GroupBusyEntry(participant: participant, blocks: matched))
                    }
                }
                cells.append(GroupCellSummary(
                    day: day,
                    period: period,
                    busyEntries: busy,
                    freeParticipants: free
                ))
            }
        }
        return cells
    }

    /// 把多人网格里每天连续且忙闲成员及课程组合完全一致的节次合并成块，界面更整洁易读。
    static func groupGridRuns(
        participants: [TimetableParticipant],
        dayCount: Int,
        periodCount: Int
    ) -> [GroupGridRun] {
        let cells = groupCells(participants: participants, dayCount: dayCount, periodCount: periodCount)
        let byDay = Dictionary(grouping: cells, by: \.day)
        var runs: [GroupGridRun] = []

        for day in 1...max(1, dayCount) {
            let dayCells = (byDay[day] ?? []).sorted { $0.period < $1.period }
            for cell in dayCells {
                if let last = runs.last,
                   last.day == day,
                   last.endPeriod + 1 == cell.period,
                   sameSlotComposition(last.busyEntries, cell.busyEntries) {
                    runs[runs.count - 1].endPeriod = cell.period
                } else {
                    runs.append(GroupGridRun(
                        day: day,
                        startPeriod: cell.period,
                        endPeriod: cell.period,
                        busyEntries: cell.busyEntries,
                        freeParticipants: cell.freeParticipants
                    ))
                }
            }
        }
        return runs
    }

    private static func sameSlotComposition(_ lhs: [GroupBusyEntry], _ rhs: [GroupBusyEntry]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) {
            if a.participant.id != b.participant.id { return false }
            if a.blocks.map(\.id) != b.blocks.map(\.id) { return false }
        }
        return true
    }

    /// 汇总选中成员在当前周的全员共同空闲连续时段
    static func commonFreeSlots(
        participants: [TimetableParticipant],
        dayCount: Int,
        periodCount: Int
    ) -> [CommonFreeSlot] {
        let cells = groupCells(participants: participants, dayCount: dayCount, periodCount: periodCount)
        let byDay = Dictionary(grouping: cells, by: \.day)
        var slots: [CommonFreeSlot] = []

        for day in 1...max(1, dayCount) {
            let freePeriods = (byDay[day] ?? [])
                .filter(\.isAllFree)
                .map(\.period)
                .sorted()
            guard let first = freePeriods.first else { continue }
            var start = first
            var end = first
            for period in freePeriods.dropFirst() {
                if period == end + 1 {
                    end = period
                } else {
                    slots.append(CommonFreeSlot(day: day, startPeriod: start, endPeriod: end))
                    start = period
                    end = period
                }
            }
            slots.append(CommonFreeSlot(day: day, startPeriod: start, endPeriod: end))
        }
        return slots
    }

    /// 格式化共同空课文本，便于一键复制发到聊天群
    static func formatCommonFreeSummary(
        week: Int,
        semesterName: String,
        participantNames: [String],
        slots: [CommonFreeSlot]
    ) -> String {
        var lines: [String] = []
        let header = semesterName.isEmpty ? "第 \(week) 周共同空课" : "\(semesterName) 第 \(week) 周共同空课"
        lines.append(header)
        lines.append("成员：\(participantNames.joined(separator: "、"))")
        if slots.isEmpty {
            lines.append("本周暂无全员共同空闲时段")
            return lines.joined(separator: "\n")
        }
        let grouped = Dictionary(grouping: slots, by: \.day)
        for day in grouped.keys.sorted() {
            guard let daySlots = grouped[day], let first = daySlots.first else { continue }
            let joined = daySlots.map(\.periodText).joined(separator: "、")
            lines.append("周\(first.weekdayLabel)：\(joined)")
        }
        return lines.joined(separator: "\n")
    }
}
