import Foundation

struct PeriodSlot: Codable, Hashable, Identifiable {
    var period: Int
    var start: String
    var end: String

    var id: Int { period }
}

struct PeriodScheduleConfig: Codable, Hashable {
    static let minPeriodCount = 6
    static let maxPeriodCount = 16

    var slots: [PeriodSlot]
    var allowsJiaoSanEarly: Bool

    var periodCount: Int { slots.count }

    /// 未央校区默认 12 节作息（保留教3楼早排特判）。
    static let xatuDefault = PeriodScheduleConfig(
        slots: zip(PeriodSchedule.defaultStart, PeriodSchedule.defaultEnd).enumerated().map { index, pair in
            PeriodSlot(period: index + 1, start: pair.0, end: pair.1)
        },
        allowsJiaoSanEarly: true
    )

    /// 通用外校默认 12 节作息（不触发教3楼特判）。
    static let standaloneDefault = PeriodScheduleConfig(
        slots: [
            PeriodSlot(period: 1, start: "08:00", end: "08:45"),
            PeriodSlot(period: 2, start: "08:55", end: "09:40"),
            PeriodSlot(period: 3, start: "10:00", end: "10:45"),
            PeriodSlot(period: 4, start: "10:55", end: "11:40"),
            PeriodSlot(period: 5, start: "14:00", end: "14:45"),
            PeriodSlot(period: 6, start: "14:55", end: "15:40"),
            PeriodSlot(period: 7, start: "16:00", end: "16:45"),
            PeriodSlot(period: 8, start: "16:55", end: "17:40"),
            PeriodSlot(period: 9, start: "19:00", end: "19:45"),
            PeriodSlot(period: 10, start: "19:55", end: "20:40"),
            PeriodSlot(period: 11, start: "20:50", end: "21:35"),
            PeriodSlot(period: 12, start: "21:45", end: "22:30")
        ],
        allowsJiaoSanEarly: false
    )

    static func clampedCount(_ count: Int) -> Int {
        min(max(count, minPeriodCount), maxPeriodCount)
    }

    static func parseMinutes(_ hm: String) -> Int? {
        let parts = hm.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else {
            return nil
        }
        return hour * 60 + minute
    }

    static func formatMinutes(_ totalMinutes: Int) -> String {
        let clamped = min(max(totalMinutes, 0), 23 * 60 + 59)
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    var hasValidRanges: Bool {
        !slots.isEmpty && slots.allSatisfy { slot in
            guard let start = Self.parseMinutes(slot.start),
                  let end = Self.parseMinutes(slot.end) else {
                return false
            }
            return end > start
        }
    }

    func normalized() -> PeriodScheduleConfig {
        let sorted = slots.sorted { $0.period < $1.period }
        var normalizedSlots: [PeriodSlot] = []
        let source = sorted.isEmpty ? Self.standaloneDefault.slots : sorted
        let capped = Array(source.prefix(Self.maxPeriodCount))
        for (index, item) in capped.enumerated() {
            normalizedSlots.append(PeriodSlot(period: index + 1, start: item.start, end: item.end))
        }
        if normalizedSlots.count < Self.minPeriodCount {
            return PeriodScheduleConfig(slots: normalizedSlots, allowsJiaoSanEarly: allowsJiaoSanEarly)
                .resized(to: Self.minPeriodCount)
        }
        return PeriodScheduleConfig(slots: normalizedSlots, allowsJiaoSanEarly: allowsJiaoSanEarly)
    }

    func resized(to count: Int) -> PeriodScheduleConfig {
        let target = Self.clampedCount(count)
        let sorted = slots.sorted { $0.period < $1.period }
        var next: [PeriodSlot] = []
        let base = sorted.isEmpty ? Self.standaloneDefault.slots : sorted
        for index in 0..<min(target, base.count) {
            let item = base[index]
            next.append(PeriodSlot(period: index + 1, start: item.start, end: item.end))
        }
        while next.count < target {
            let previousEnd = next.last.flatMap { Self.parseMinutes($0.end) } ?? (8 * 60 - 10)
            let startMin = min(previousEnd + 10, 23 * 60 + 50)
            let endMin = min(max(startMin + 45, startMin + 1), 23 * 60 + 59)
            next.append(PeriodSlot(
                period: next.count + 1,
                start: Self.formatMinutes(startMin),
                end: Self.formatMinutes(endMin)
            ))
        }
        return PeriodScheduleConfig(slots: next, allowsJiaoSanEarly: allowsJiaoSanEarly)
    }

    static func generated(
        count: Int,
        firstStartMinutes: Int,
        classDuration: Int,
        breakDuration: Int,
        lunchAfter: Int = 4,
        lunchStartMinutes: Int = 14 * 60,
        eveningAfter: Int = 8,
        eveningStartMinutes: Int = 19 * 60,
        allowsJiaoSanEarly: Bool = false
    ) -> PeriodScheduleConfig {
        let target = clampedCount(count)
        let safeClass = max(15, classDuration)
        let safeBreak = max(0, breakDuration)
        var slots: [PeriodSlot] = []
        var cursor = min(max(firstStartMinutes, 0), 23 * 60)

        for index in 1...target {
            if index > 1 {
                if index == lunchAfter + 1 {
                    cursor = max(cursor + safeBreak, lunchStartMinutes)
                } else if index == eveningAfter + 1 {
                    cursor = max(cursor + safeBreak, eveningStartMinutes)
                } else {
                    cursor += safeBreak
                }
            }
            let startMin = min(cursor, 23 * 60 + 58)
            let endMin = min(max(startMin + safeClass, startMin + 1), 23 * 60 + 59)
            slots.append(PeriodSlot(
                period: index,
                start: formatMinutes(startMin),
                end: formatMinutes(endMin)
            ))
            cursor = endMin
        }
        return PeriodScheduleConfig(slots: slots, allowsJiaoSanEarly: allowsJiaoSanEarly)
    }
}

/// 节次作息表。教务系统只给节次，时间是我们补的，用来把网格画得像系统日历。
enum PeriodSchedule {
    static let defaultStart = ["08:20", "09:10", "10:20", "11:10", "14:00", "14:50",
                               "16:00", "16:50", "18:10", "19:05", "20:00", "20:55"]
    static let defaultEnd = ["09:05", "10:00", "11:05", "12:00", "14:45", "15:40",
                             "16:45", "17:40", "18:55", "19:50", "20:45", "21:40"]

    private static let lock = NSLock()
    private static var _current: PeriodScheduleConfig = .xatuDefault

    static var current: PeriodScheduleConfig {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _current
        }
        set {
            let normalized = newValue.normalized()
            lock.lock()
            _current = normalized
            lock.unlock()
        }
    }

    static var start: [String] { current.slots.map(\.start) }
    static var end: [String] { current.slots.map(\.end) }
    static var periodCount: Int { current.slots.count }

    static let jiaoSanStart = "10:10"
    static let jiaoSanEnd = "11:40"
    static let jiaoSanStartMinutes = minutes(jiaoSanStart)
    static let jiaoSanEndMinutes = minutes(jiaoSanEnd)

    static func startTime(_ period: Int) -> String { value(start, period - 1) }
    static func endTime(_ period: Int) -> String { value(end, period - 1) }

    static func startTime(for block: CourseBlock) -> String {
        isJiaoSanEarly(block) ? jiaoSanStart : startTime(block.startPeriod)
    }

    static func endTime(for block: CourseBlock) -> String {
        isJiaoSanEarly(block) ? jiaoSanEnd : endTime(block.endPeriod)
    }

    /// 时间轴同时标出教3与其他教学楼的两套作息（仅西安工大模式），不改变具体课程的时间计算。
    static func axisStartTime(_ period: Int) -> String {
        if current.allowsJiaoSanEarly {
            switch period {
            case 3: return "10:10/10:20"
            case 4: return "10:55/11:10"
            default: break
            }
        }
        return startTime(period)
    }

    /// 从零点算起的分钟数，用来判断"现在上的是哪一节"
    static func startMinutes(_ period: Int) -> Int { minutes(startTime(period)) }
    static func endMinutes(_ period: Int) -> Int { minutes(endTime(period)) }

    static func minutes(_ hm: String) -> Int {
        let parts = hm.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]) else { return 0 }
        return hour * 60 + minute
    }

    static func range(from: Int, to: Int) -> String {
        "\(startTime(from))-\(endTime(to))"
    }

    /// 教3 楼早上 3-4 节的作息跟其他楼不一样，教务排的是 10:10-11:40
    static func isJiaoSanEarly(_ block: CourseBlock) -> Bool {
        current.allowsJiaoSanEarly && block.startPeriod == 3 && block.endPeriod == 4 && block.room.contains("教3")
    }

    static func range(for block: CourseBlock) -> String {
        isJiaoSanEarly(block) ? "\(jiaoSanStart)-\(jiaoSanEnd)" : range(from: block.startPeriod, to: block.endPeriod)
    }

    static func isJiaoSanEarly(room: String, period: Int) -> Bool {
        current.allowsJiaoSanEarly && period == 3 && room.contains("教3")
    }

    static func startMinutes(of block: CourseBlock) -> Int {
        isJiaoSanEarly(block) ? jiaoSanStartMinutes : startMinutes(block.startPeriod)
    }

    static func endMinutes(of block: CourseBlock) -> Int {
        isJiaoSanEarly(block) ? jiaoSanEndMinutes : endMinutes(block.endPeriod)
    }

    private static func value(_ list: [String], _ index: Int) -> String {
        guard index >= 0, index < list.count else { return "" }
        return list[index]
    }
}
