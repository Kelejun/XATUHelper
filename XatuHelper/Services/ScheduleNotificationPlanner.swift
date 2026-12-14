import Foundation

struct PlannedLocalReminder: Equatable, Hashable {
    var id: String
    var fireDate: Date
    var title: String
    var body: String
    var timeSensitive: Bool = false
}

/// 纯函数日程与 DDL 本地通知排期规划器（无系统通知框架依赖，便于单元测试）。
enum ScheduleNotificationPlanner {
    static let daysAhead = 14

    static func planScheduleReminders(
        items: [ScheduleItem],
        includeDDLs: Bool,
        ddlLeadMinutes: Int,
        includeDDLMorning: Bool,
        ddlMorningMinutes: Int,
        includeEvents: Bool,
        eventLeadMinutes: Int,
        now: Date = Date(),
        calendar: Calendar = ExamRecord.campusCalendar
    ) -> [PlannedLocalReminder] {
        guard includeDDLs || includeEvents else { return [] }
        let horizon = calendar.date(byAdding: .day, value: daysAhead, to: now) ?? now
        var planned: [PlannedLocalReminder] = []

        for item in items {
            if item.kind.isDeadlineBased {
                guard includeDDLs, !item.isCompleted, let ddl = item.resolvedDeadline, ddl > now else { continue }
                let leadFire = ddl.addingTimeInterval(TimeInterval(-max(0, ddlLeadMinutes) * 60))
                if leadFire > now && leadFire <= horizon {
                    let leadText: String
                    if ddlLeadMinutes >= 60 && ddlLeadMinutes % 60 == 0 {
                        leadText = "\(ddlLeadMinutes / 60) 小时后截止"
                    } else if ddlLeadMinutes > 0 {
                        leadText = "\(ddlLeadMinutes) 分钟后截止"
                    } else {
                        leadText = "已到截止时间"
                    }
                    let bodyParts = [
                        item.courseName.isEmpty ? nil : item.courseName,
                        leadText,
                        item.remainingTaskLabel,
                        item.location.isEmpty ? nil : item.location
                    ].compactMap { $0 }
                    planned.append(PlannedLocalReminder(
                        id: "ddl-\(item.id)-lead",
                        fireDate: leadFire,
                        title: "\(item.kind.shortLabel)即将截止：\(item.title)",
                        body: bodyParts.joined(separator: " · "),
                        timeSensitive: ddlLeadMinutes <= 120
                    ))
                }

                if includeDDLMorning {
                    let dayStart = calendar.startOfDay(for: ddl)
                    if let morningFire = calendar.date(byAdding: .minute, value: ddlMorningMinutes, to: dayStart),
                       morningFire > now,
                       morningFire < ddl,
                       morningFire <= horizon {
                        let tooCloseToLead = leadFire > now && abs(morningFire.timeIntervalSince(leadFire)) < 1800
                        if !tooCloseToLead {
                            let bodyParts = [
                                item.courseName.isEmpty ? nil : item.courseName,
                                "\(hmText(ddl, in: calendar)) 截止",
                                item.remainingTaskLabel
                            ].compactMap { $0 }
                            planned.append(PlannedLocalReminder(
                                id: "ddl-\(item.id)-morning",
                                fireDate: morningFire,
                                title: "今日截止：\(item.title)",
                                body: bodyParts.joined(separator: " · "),
                                timeSensitive: false
                            ))
                        }
                    }
                }
            } else if item.kind == .event && includeEvents {
                guard let start = item.startDate else { continue }
                if item.isAllDay {
                    let dayStart = calendar.startOfDay(for: start)
                    if let morningFire = calendar.date(byAdding: .minute, value: 8 * 60 + 30, to: dayStart),
                       morningFire > now,
                       morningFire <= horizon {
                        let detail = [
                            item.location.isEmpty ? nil : item.location,
                            item.note.isEmpty ? nil : item.note
                        ].compactMap { $0 }.joined(separator: " · ")
                        planned.append(PlannedLocalReminder(
                            id: "event-\(item.id)-allday",
                            fireDate: morningFire,
                            title: "今日日程：\(item.title)",
                            body: detail.isEmpty ? "全天日程" : detail,
                            timeSensitive: false
                        ))
                    }
                } else {
                    let leadFire = start.addingTimeInterval(TimeInterval(-max(0, eventLeadMinutes) * 60))
                    if leadFire > now && leadFire <= horizon {
                        let bodyParts = [
                            "\(hmText(start, in: calendar)) 开始",
                            item.location.isEmpty ? nil : item.location
                        ].compactMap { $0 }
                        planned.append(PlannedLocalReminder(
                            id: "event-\(item.id)-lead",
                            fireDate: leadFire,
                            title: eventLeadMinutes == 0 ? "日程开始：\(item.title)" : "即将开始：\(item.title)",
                            body: bodyParts.joined(separator: " · "),
                            timeSensitive: eventLeadMinutes <= 15
                        ))
                    }
                }
            }
        }

        return planned.sorted {
            if $0.fireDate != $1.fireDate { return $0.fireDate < $1.fireDate }
            return $0.id < $1.id
        }
    }

    private static func hmText(_ date: Date, in calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        return String(format: "%02d:%02d", hour, minute)
    }
}
