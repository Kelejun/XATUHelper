import Foundation
import UserNotifications

/// 通知相关开关都存在 UserDefaults 里，视图和 service 都读这里
enum NotificationSettings {
    static let classEnabled = "notify.class.enabled"
    static let classLead = "notify.class.lead"
    static let examEnabled = "notify.exam.enabled"
    static let examLead = "notify.exam.lead"
    static let prompted = "notify.prompted.2026-11-26"
    static let examPrompted = "notify.examPrompted.2026-11-26"
    static let examEve = "notify.exam.eve"
    static let examMorning = "notify.exam.morning"
    static let examLeadOn = "notify.exam.leadOn"
    static let examEveTime = "notify.exam.eve.minutes"
    static let examMorningTime = "notify.exam.morning.minutes"
    static let ddlEnabled = "notify.ddl.enabled"
    static let ddlLead = "notify.ddl.lead"
    static let ddlMorning = "notify.ddl.morning"
    static let ddlMorningTime = "notify.ddl.morning.minutes"
    static let eventEnabled = "notify.event.enabled"
    static let eventLead = "notify.event.lead"

    static let defaultClassLead = 30
    static let defaultExamLead = 30
    static let defaultDDLLead = 120
    static let defaultEventLead = 15

    static let classLeadOptions = [5, 10, 15, 20, 30, 45, 60]
    static let examLeadOptions = [10, 15, 20, 30, 45, 60]
    static let ddlLeadOptions = [30, 60, 120, 360, 720, 1440]
    static let eventLeadOptions = [0, 10, 15, 30, 60]

    static var classLeadMinutes: Int {
        UserDefaults.standard.object(forKey: classLead) as? Int ?? defaultClassLead
    }

    static var examLeadMinutes: Int {
        UserDefaults.standard.object(forKey: examLead) as? Int ?? defaultExamLead
    }

    static var classOn: Bool {
        UserDefaults.standard.bool(forKey: classEnabled)
    }

    static var examOn: Bool {
        UserDefaults.standard.bool(forKey: examEnabled)
    }

    static var hasPrompted: Bool {
        get { UserDefaults.standard.bool(forKey: prompted) }
        set { UserDefaults.standard.set(newValue, forKey: prompted) }
    }

    /// 默认开着的子开关
    static var examEveOn: Bool {
        UserDefaults.standard.object(forKey: examEve) as? Bool ?? true
    }

    static var examMorningOn: Bool {
        UserDefaults.standard.object(forKey: examMorning) as? Bool ?? true
    }

    static var examEveMinutes: Int {
        UserDefaults.standard.object(forKey: examEveTime) as? Int ?? 21 * 60
    }

    static var examMorningMinutes: Int {
        UserDefaults.standard.object(forKey: examMorningTime) as? Int ?? 8 * 60
    }

    static var examLeadEnabled: Bool {
        UserDefaults.standard.object(forKey: examLeadOn) as? Bool ?? true
    }

    static var hasPromptedExam: Bool {
        get { UserDefaults.standard.bool(forKey: examPrompted) }
        set { UserDefaults.standard.set(newValue, forKey: examPrompted) }
    }

    static var ddlOn: Bool {
        UserDefaults.standard.bool(forKey: ddlEnabled)
    }

    static var ddlLeadMinutes: Int {
        UserDefaults.standard.object(forKey: ddlLead) as? Int ?? defaultDDLLead
    }

    static var ddlMorningOn: Bool {
        UserDefaults.standard.object(forKey: ddlMorning) as? Bool ?? true
    }

    static var ddlMorningMinutes: Int {
        UserDefaults.standard.object(forKey: ddlMorningTime) as? Int ?? 9 * 60
    }

    static var eventOn: Bool {
        UserDefaults.standard.bool(forKey: eventEnabled)
    }

    static var eventLeadMinutes: Int {
        UserDefaults.standard.object(forKey: eventLead) as? Int ?? defaultEventLead
    }
}

/// 本地通知：系统自己排期，App 被完全杀掉也会到点弹。
/// 代价是内容在排期那一刻就固定了，所以每次拉到新课表/新考试都要重排一遍。
enum NotificationService {
    private static let classPrefix = "class-"
    private static let prefixes = [classPrefix, "exam-", "ddl-", "event-"]
    private static let classEndKey = "classEndTimestamp"
    /// 只排未来这么多天的，免得一学期的课把 64 条额度占满
    private static let daysAhead = 7
    private static let maxPending = 60

    static func requestAuthorization() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// 全部重排。关掉的类型传空数组即可。
    static func reschedule(
        occurrences: [CourseOccurrence],
        weekOneMonday: Date,
        exams: [ExamRecord],
        scheduleItems: [ScheduleItem] = [],
        classLeadMinutes: Int,
        examLeadMinutes: Int,
        includeDDLs: Bool = false,
        ddlLeadMinutes: Int = NotificationSettings.defaultDDLLead,
        includeDDLMorning: Bool = true,
        ddlMorningMinutes: Int = 9 * 60,
        includeEvents: Bool = false,
        eventLeadMinutes: Int = NotificationSettings.defaultEventLead,
        now: Date = Date()
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: await pendingIdentifiers())

        var planned: [(Date, UNNotificationRequest)] = []
        planned += classReminders(
            occurrences: occurrences,
            weekOneMonday: weekOneMonday,
            leadMinutes: classLeadMinutes,
            now: now
        )
        planned += examReminders(exams: exams, leadMinutes: examLeadMinutes, now: now)
        planned += ScheduleNotificationPlanner.planScheduleReminders(
            items: scheduleItems,
            includeDDLs: includeDDLs,
            ddlLeadMinutes: ddlLeadMinutes,
            includeDDLMorning: includeDDLMorning,
            ddlMorningMinutes: ddlMorningMinutes,
            includeEvents: includeEvents,
            eventLeadMinutes: eventLeadMinutes,
            now: now
        ).map { reminder in
            (
                reminder.fireDate,
                request(
                    id: reminder.id,
                    title: reminder.title,
                    body: reminder.body,
                    fire: reminder.fireDate,
                    timeSensitive: reminder.timeSensitive
                )
            )
        }

        for (_, request) in planned.sorted(by: { $0.0 < $1.0 }).prefix(maxPending) {
            try? await center.add(request)
        }
    }

    /// 清掉本 App 排的所有课/考试提醒（退出登录时用）
    static func clearAll() async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: await pendingIdentifiers())
    }

    static func clearExpiredClassReminders() async {
        let center = UNUserNotificationCenter.current()
        let delivered = await center.deliveredNotifications()
        guard !Task.isCancelled else { return }
        let now = Date()
        let expired = delivered.compactMap { notification -> String? in
            let request = notification.request
            guard let end = classEndDate(for: request), end <= now else { return nil }
            return request.identifier
        }
        if !expired.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: expired)
        }
    }

    // MARK: - 上课提醒

    private static func classEndDate(for request: UNNotificationRequest) -> Date? {
        guard request.identifier.hasPrefix(classPrefix) else { return nil }
        if let timestamp = request.content.userInfo[classEndKey] as? TimeInterval, timestamp.isFinite {
            return Date(timeIntervalSince1970: timestamp)
        }

        // 旧通知的标识以最后一节的节次结尾，通知触发时间与上课时间在同一天。
        let calendar = Calendar.current
        guard let separator = request.identifier.lastIndex(of: "#"),
              let endPeriod = Int(request.identifier[request.identifier.index(after: separator)...]),
              (1...PeriodSchedule.periodCount).contains(endPeriod),
              let trigger = request.trigger as? UNCalendarNotificationTrigger,
              let fire = calendar.date(from: trigger.dateComponents),
              let hour = trigger.dateComponents.hour, let minute = trigger.dateComponents.minute else { return nil }

        let lead = PeriodSchedule.jiaoSanStartMinutes - (hour * 60 + minute)
        let isJiaoSanEarly = PeriodSchedule.current.allowsJiaoSanEarly
            && endPeriod == 4
            && request.content.body.contains("教3")
            && NotificationSettings.classLeadOptions.contains(lead)
        let endMinutes = isJiaoSanEarly ? PeriodSchedule.jiaoSanEndMinutes : PeriodSchedule.endMinutes(endPeriod)
        return calendar.startOfDay(for: fire).addingTimeInterval(TimeInterval(endMinutes * 60))
    }

    private static func classReminders(
        occurrences: [CourseOccurrence],
        weekOneMonday: Date,
        leadMinutes: Int,
        now: Date
    ) -> [(Date, UNNotificationRequest)] {
        let calendar = Calendar.current
        let monday = calendar.startOfDay(for: weekOneMonday)
        let limit = calendar.date(byAdding: .day, value: daysAhead, to: now) ?? now
        var result: [(Date, UNNotificationRequest)] = []

        // 按合并后的课程块排提醒，否则一门两节连排的课会在第 1、2 节各弹一次
        for item in occurrences.courseBlocks() where !item.isPlaceholder && !item.isRemote {
            let startMinutes = PeriodSchedule.startMinutes(of: item)
            let endMinutes = PeriodSchedule.endMinutes(of: item)
            for week in item.weeks {
                guard let day = calendar.date(
                    byAdding: .day,
                    value: (week - 1) * 7 + (item.day - 1),
                    to: monday
                ) else { continue }

                let dayStart = calendar.startOfDay(for: day)
                let fire = dayStart.addingTimeInterval(TimeInterval((startMinutes - leadMinutes) * 60))
                guard fire > now, fire <= limit else { continue }

                let content = UNMutableNotificationContent()
                content.title = "下一节课：\(item.name)"
                content.body = item.room.isEmpty ? "教室待定" : "教室 \(item.room)"
                content.sound = .default
                if endMinutes > 0 {
                    let end = dayStart.addingTimeInterval(TimeInterval(endMinutes * 60))
                    content.userInfo[classEndKey] = end.timeIntervalSince1970
                }

                let trigger = UNCalendarNotificationTrigger(
                    dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire),
                    repeats: false
                )
                let identifier = "\(classPrefix)\(week)-\(item.id)"
                result.append((fire, UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)))
            }
        }
        return result
    }

    // MARK: - 考试提醒

    private static func examReminders(
        exams: [ExamRecord],
        leadMinutes: Int,
        now: Date
    ) -> [(Date, UNNotificationRequest)] {
        let calendar = Calendar.current
        var result: [(Date, UNNotificationRequest)] = []

        for exam in exams {
            guard let day = day(from: exam.dateKey) else { continue }
            // 前一天 21:00
            let eveMinutes = NotificationSettings.examEveMinutes
            if NotificationSettings.examEveOn,
               let fire = calendar.date(bySettingHour: eveMinutes / 60, minute: eveMinutes % 60,
                                        second: 0, of: day),
               let eve = calendar.date(byAdding: .day, value: -1, to: fire),
               eve > now {
                result.append((eve, request(
                    id: "exam-\(exam.id)-eve",
                    title: "明天考试：\(exam.course)",
                    body: exam.reminderBody,
                    fire: eve
                )))
            }

            // 当天 08:00
            let morningMinutes = NotificationSettings.examMorningMinutes
            if NotificationSettings.examMorningOn,
               let fire = calendar.date(bySettingHour: morningMinutes / 60, minute: morningMinutes % 60,
                                        second: 0, of: day),
               fire > now {
                result.append((fire, request(
                    id: "exam-\(exam.id)-morning",
                    title: "今天考试：\(exam.course)",
                    body: exam.reminderBody,
                    fire: fire
                )))
            }

            // 开考前 N 分钟
            if NotificationSettings.examLeadEnabled, let minutes = exam.startMinutes,
               let start = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) {
                let fire = start.addingTimeInterval(TimeInterval(-leadMinutes * 60))
                if fire > now {
                    result.append((fire, request(
                        id: "exam-\(exam.id)-lead",
                        title: "快考试了：\(exam.course)",
                        body: exam.leadReminderBody,
                        fire: fire,
                        timeSensitive: true
                    )))
                }
            }
        }
        return result
    }

    // MARK: - 小工具

    private static func request(
        id: String,
        title: String,
        body: String,
        fire: Date,
        timeSensitive: Bool = false
    ) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if timeSensitive {
            content.interruptionLevel = .timeSensitive
        }
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire),
            repeats: false
        )
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }

    private static func pendingIdentifiers() async -> [String] {
        await UNUserNotificationCenter.current().pendingNotificationRequests()
            .map(\.identifier)
            .filter { id in prefixes.contains { id.hasPrefix($0) } }
    }

    private static func day(from key: String) -> Date? {
        guard !key.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.date(from: key)
    }
}
