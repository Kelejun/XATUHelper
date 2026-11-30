import Foundation

/// 未央校区的作息表。教务系统只给节次，时间是我们补的，用来把网格画得像系统日历。
enum PeriodSchedule {
    static let start = ["08:20", "09:10", "10:20", "11:10", "14:00", "14:50",
                        "16:00", "16:50", "18:10", "19:05", "20:00", "20:55"]
    static let end = ["09:05", "10:00", "11:05", "12:00", "14:45", "15:40",
                      "16:45", "17:40", "18:55", "19:50", "20:45", "21:40"]
    private static let jiaoSanStart = "10:10"
    private static let jiaoSanEnd = "11:40"
    static let jiaoSanStartMinutes = minutes(jiaoSanStart)
    static let jiaoSanEndMinutes = minutes(jiaoSanEnd)

    static func startTime(_ period: Int) -> String { value(start, period - 1) }
    static func endTime(_ period: Int) -> String { value(end, period - 1) }

    /// 时间轴同时标出教3与其他教学楼的两套作息，不改变具体课程的时间计算。
    static func axisStartTime(_ period: Int) -> String {
        switch period {
        case 3: return "10:10/10:20"
        case 4: return "10:55/11:10"
        default: return startTime(period)
        }
    }

    /// 从零点算起的分钟数，用来判断"现在上的是哪一节"
    static func startMinutes(_ period: Int) -> Int { minutes(startTime(period)) }
    static func endMinutes(_ period: Int) -> Int { minutes(endTime(period)) }

    private static func minutes(_ hm: String) -> Int {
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
        block.startPeriod == 3 && block.endPeriod == 4 && block.room.contains("教3")
    }

    static func range(for block: CourseBlock) -> String {
        isJiaoSanEarly(block) ? "\(jiaoSanStart)-\(jiaoSanEnd)" : range(from: block.startPeriod, to: block.endPeriod)
    }

    static func isJiaoSanEarly(room: String, period: Int) -> Bool {
        period == 3 && room.contains("教3")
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
