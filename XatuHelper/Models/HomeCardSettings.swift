import SwiftUI

enum HomeCardKind: String, CaseIterable, Identifiable, Codable {
    case focusCourse
    case todaySchedule
    case upcomingDeadlines
    case electricity
    case holiday
    case nextExam

    var id: String { rawValue }

    var title: String {
        switch self {
        case .focusCourse: return "当前 / 下一节课"
        case .todaySchedule: return "今日 / 明日日程"
        case .upcomingDeadlines: return "近期待办"
        case .electricity: return "宿舍电费"
        case .holiday: return "假期 / 开学倒计时"
        case .nextExam: return "下一场考试"
        }
    }

    var subtitle: String {
        switch self {
        case .focusCourse: return "正在上课或即将开始的焦点卡片"
        case .todaySchedule: return "剩余课程、考试与日程时间线"
        case .upcomingDeadlines: return "临近截止与逾期的作业和任务"
        case .electricity: return "宿舍剩余电量或余额"
        case .holiday: return "距离下一次放假或开学的天数"
        case .nextExam: return "最近一场待考科目与倒计时"
        }
    }

    var systemImage: String {
        switch self {
        case .focusCourse: return "clock.fill"
        case .todaySchedule: return "calendar"
        case .upcomingDeadlines: return "checklist"
        case .electricity: return "bolt.fill"
        case .holiday: return "sun.max.fill"
        case .nextExam: return "doc.text.fill"
        }
    }

    var tint: Color {
        switch self {
        case .focusCourse: return .blue
        case .todaySchedule: return .blue
        case .upcomingDeadlines: return .orange
        case .electricity: return .orange
        case .holiday: return .teal
        case .nextExam: return CampusFeatureColors.exam
        }
    }

    /// 宽屏双列布局归属：前 3 项归主列，后 3 项归副列
    var isPrimaryColumn: Bool {
        switch self {
        case .focusCourse, .todaySchedule, .upcomingDeadlines:
            return true
        case .electricity, .holiday, .nextExam:
            return false
        }
    }

    func isAvailable(standaloneMode: Bool) -> Bool {
        switch self {
        case .electricity, .holiday:
            return !standaloneMode
        case .focusCourse, .todaySchedule, .upcomingDeadlines, .nextExam:
            return true
        }
    }
}

enum HomeCardLayoutConfig {
    static let orderStorageKey = "homeCards.order"
    static let hiddenStorageKey = "homeCards.hidden"
    static let defaultOrderRaw: String = HomeCardKind.allCases.map(\.rawValue).joined(separator: ",")

    static func resolvedOrder(from raw: String) -> [HomeCardKind] {
        var result: [HomeCardKind] = []
        var seen: Set<HomeCardKind> = []

        for token in raw.split(separator: ",") {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            if let kind = HomeCardKind(rawValue: trimmed), seen.insert(kind).inserted {
                result.append(kind)
            }
        }
        for kind in HomeCardKind.allCases where seen.insert(kind).inserted {
            result.append(kind)
        }
        return result
    }

    static func encodeOrder(_ kinds: [HomeCardKind]) -> String {
        var result: [HomeCardKind] = []
        var seen: Set<HomeCardKind> = []
        for kind in kinds where seen.insert(kind).inserted {
            result.append(kind)
        }
        for kind in HomeCardKind.allCases where seen.insert(kind).inserted {
            result.append(kind)
        }
        return result.map(\.rawValue).joined(separator: ",")
    }

    static func resolvedHidden(from raw: String) -> Set<HomeCardKind> {
        var result: Set<HomeCardKind> = []
        for token in raw.split(separator: ",") {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            if let kind = HomeCardKind(rawValue: trimmed) {
                result.insert(kind)
            }
        }
        return result
    }

    static func encodeHidden(_ hidden: Set<HomeCardKind>) -> String {
        HomeCardKind.allCases
            .filter { hidden.contains($0) }
            .map(\.rawValue)
            .joined(separator: ",")
    }

    static func mergeVisibleOrder(
        fullOrder: [HomeCardKind],
        visibleOrder: [HomeCardKind],
        standaloneMode: Bool
    ) -> [HomeCardKind] {
        var iterator = visibleOrder.makeIterator()
        return fullOrder.map { kind in
            if kind.isAvailable(standaloneMode: standaloneMode), let replacement = iterator.next() {
                return replacement
            }
            return kind
        }
    }
}
