import Foundation
import CoreGraphics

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

    func startMinutes(of block: CourseBlock) -> Int {
        if let custom = block.customStartTime, let mins = Self.parseMinutes(custom) {
            return mins
        }
        if allowsJiaoSanEarly && block.startPeriod == 3 && block.endPeriod == 4 && block.room.contains("教3") {
            return PeriodSchedule.jiaoSanStartMinutes
        }
        guard !slots.isEmpty else { return 8 * 60 }
        let idx = max(0, min(slots.count - 1, block.startPeriod - 1))
        return Self.parseMinutes(slots[idx].start) ?? 8 * 60
    }

    func endMinutes(of block: CourseBlock) -> Int {
        let startMins = startMinutes(of: block)
        if let custom = block.customEndTime, let mins = Self.parseMinutes(custom) {
            return max(startMins + 1, mins)
        }
        if allowsJiaoSanEarly && block.startPeriod == 3 && block.endPeriod == 4 && block.room.contains("教3") {
            return PeriodSchedule.jiaoSanEndMinutes
        }
        guard !slots.isEmpty else { return startMins + 45 }
        let idx = max(0, min(slots.count - 1, block.endPeriod - 1))
        return max(startMins + 1, Self.parseMinutes(slots[idx].end) ?? (startMins + 45))
    }

    func timeRangeText(for block: CourseBlock) -> String {
        if let custom = block.customTimeRangeText {
            return custom
        }
        if allowsJiaoSanEarly && block.startPeriod == 3 && block.endPeriod == 4 && block.room.contains("教3") {
            return "\(PeriodSchedule.jiaoSanStart)-\(PeriodSchedule.jiaoSanEnd)"
        }
        guard !slots.isEmpty else {
            return PeriodSchedule.range(from: block.startPeriod, to: block.endPeriod)
        }
        let startIdx = max(0, min(slots.count - 1, block.startPeriod - 1))
        let endIdx = max(startIdx, min(slots.count - 1, block.endPeriod - 1))
        return "\(slots[startIdx].start)-\(slots[endIdx].end)"
    }

    func approximatePeriodRange(startMinutes: Int, endMinutes: Int) -> (start: Int, end: Int) {
        let ordered = slots.sorted { $0.period < $1.period }
        guard !ordered.isEmpty else { return (1, 1) }

        var overlapping: [Int] = []
        for slot in ordered {
            guard let slotStart = Self.parseMinutes(slot.start),
                  let slotEnd = Self.parseMinutes(slot.end),
                  slotEnd > slotStart else { continue }
            if slotStart < endMinutes && startMinutes < slotEnd {
                overlapping.append(slot.period)
            }
        }
        if let first = overlapping.first, let last = overlapping.last {
            return (first, last)
        }

        let midpoint = Double(startMinutes + endMinutes) / 2.0
        let nearest = ordered.min { lhs, rhs in
            let lStart = Self.parseMinutes(lhs.start) ?? 0
            let lEnd = Self.parseMinutes(lhs.end) ?? lStart
            let rStart = Self.parseMinutes(rhs.start) ?? 0
            let rEnd = Self.parseMinutes(rhs.end) ?? rStart
            let lMid = Double(lStart + lEnd) / 2.0
            let rMid = Double(rStart + rEnd) / 2.0
            return abs(lMid - midpoint) < abs(rMid - midpoint)
        } ?? ordered[0]
        return (nearest.period, nearest.period)
    }

    func gridYPosition(forMinutes totalMinutes: Int, rowHeight: CGFloat, maxPeriod: Int) -> CGFloat {
        let visibleSlots = Array(slots.prefix(maxPeriod))
        guard let firstSlot = visibleSlots.first,
              let firstStart = Self.parseMinutes(firstSlot.start) else {
            return 0
        }
        if totalMinutes <= firstStart {
            return 0
        }
        for (index, slot) in visibleSlots.enumerated() {
            guard let startMin = Self.parseMinutes(slot.start),
                  let endMin = Self.parseMinutes(slot.end),
                  endMin > startMin else {
                continue
            }
            if totalMinutes < startMin {
                return CGFloat(index) * rowHeight
            }
            if totalMinutes <= endMin {
                let progress = CGFloat(totalMinutes - startMin) / CGFloat(endMin - startMin)
                return (CGFloat(index) + progress) * rowHeight
            }
        }
        return CGFloat(visibleSlots.count) * rowHeight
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
        if let custom = block.customStartTime, !custom.isEmpty { return custom }
        return isJiaoSanEarly(block) ? jiaoSanStart : startTime(block.startPeriod)
    }

    static func endTime(for block: CourseBlock) -> String {
        if let custom = block.customEndTime, !custom.isEmpty { return custom }
        return isJiaoSanEarly(block) ? jiaoSanEnd : endTime(block.endPeriod)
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
        if let custom = block.customTimeRangeText { return custom }
        return isJiaoSanEarly(block) ? "\(jiaoSanStart)-\(jiaoSanEnd)" : range(from: block.startPeriod, to: block.endPeriod)
    }

    static func isJiaoSanEarly(room: String, period: Int) -> Bool {
        current.allowsJiaoSanEarly && period == 3 && room.contains("教3")
    }

    static func startMinutes(of block: CourseBlock) -> Int {
        current.startMinutes(of: block)
    }

    static func endMinutes(of block: CourseBlock) -> Int {
        current.endMinutes(of: block)
    }

    private static func value(_ list: [String], _ index: Int) -> String {
        guard index >= 0, index < list.count else { return "" }
        return list[index]
    }
}
