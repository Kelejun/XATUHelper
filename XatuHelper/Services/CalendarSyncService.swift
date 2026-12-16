import EventKit
import Foundation
import UIKit

enum CalendarSyncSettings {
    static let enabledKey = "calendarSync.enabled"
    static let layoutKey = "calendarSync.layout"
    static let includeCoursesKey = "calendarSync.includeCourses"
    static let includeExamsKey = "calendarSync.includeExams"
    static let includeScheduleItemsKey = "calendarSync.includeScheduleItems"
    static let lastSyncedAtKey = "calendarSync.lastSyncedAt"
    static let lastErrorKey = "calendarSync.lastError"

    private static let calendarIDPrefix = "calendarSync.calendarID."

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var layout: CalendarSyncLayout {
        get {
            guard let raw = UserDefaults.standard.string(forKey: layoutKey),
                  let parsed = CalendarSyncLayout(rawValue: raw) else {
                return .combined
            }
            return parsed
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: layoutKey) }
    }

    static var includeCourses: Bool {
        get { UserDefaults.standard.object(forKey: includeCoursesKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: includeCoursesKey) }
    }

    static var includeExams: Bool {
        get { UserDefaults.standard.object(forKey: includeExamsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: includeExamsKey) }
    }

    static var includeScheduleItems: Bool {
        get { UserDefaults.standard.object(forKey: includeScheduleItemsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: includeScheduleItemsKey) }
    }

    static var lastSyncedAt: Date? {
        get { UserDefaults.standard.object(forKey: lastSyncedAtKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: lastSyncedAtKey) }
    }

    static var lastError: String? {
        get { UserDefaults.standard.string(forKey: lastErrorKey) }
        set { UserDefaults.standard.set(newValue, forKey: lastErrorKey) }
    }

    static func calendarIdentifier(for slot: CalendarSyncSlot) -> String? {
        UserDefaults.standard.string(forKey: calendarIDPrefix + slot.rawValue)
    }

    static func setCalendarIdentifier(_ id: String?, for slot: CalendarSyncSlot) {
        let key = calendarIDPrefix + slot.rawValue
        if let id, !id.isEmpty {
            UserDefaults.standard.set(id, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

enum CalendarSyncAuthorization: Equatable {
    case fullAccess
    case notDetermined
    case denied
}

enum CalendarSyncOutcome: Equatable {
    case synced(created: Int, updated: Int, deleted: Int, total: Int, syncedAt: Date)
    case permissionDenied
    case failed(String)
}

enum CalendarSyncService {
    private static let runner = CalendarSyncRunner()

    static func authorizationStatus() -> CalendarSyncAuthorization {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            return .fullAccess
        case .notDetermined:
            return .notDetermined
        case .writeOnly, .denied, .restricted:
            return .denied
        @unknown default:
            return .denied
        }
    }

    static func requestFullAccess() async -> Bool {
        await runner.requestFullAccess()
    }

    static func hasManagedCalendars() async -> Bool {
        await runner.hasManagedCalendars()
    }

    static func sync(
        occurrences: [CourseOccurrence],
        weekOneMonday: Date,
        exams: [ExamRecord],
        scheduleItems: [ScheduleItem] = [],
        layout: CalendarSyncLayout = CalendarSyncSettings.layout,
        includeCourses: Bool = CalendarSyncSettings.includeCourses,
        includeExams: Bool = CalendarSyncSettings.includeExams,
        includeScheduleItems: Bool = CalendarSyncSettings.includeScheduleItems,
        includeOnlineExams: Bool = ScheduleDisplaySettings.includeOnlineExamInNextExam
    ) async -> CalendarSyncOutcome {
        await runner.sync(
            occurrences: occurrences,
            weekOneMonday: weekOneMonday,
            exams: exams,
            scheduleInputs: scheduleItems.map(\.calendarSyncInput),
            layout: layout,
            includeCourses: includeCourses,
            includeExams: includeExams,
            includeScheduleItems: includeScheduleItems,
            includeOnlineExams: includeOnlineExams
        )
    }

    static func removeManagedCalendars() async -> String? {
        await runner.removeManagedCalendars()
    }
}

private actor CalendarSyncRunner {
    private var store = EKEventStore()

    func requestFullAccess() async -> Bool {
        do {
            let granted = try await store.requestFullAccessToEvents()
            if granted {
                store = EKEventStore()
            }
            return granted
        } catch {
            return false
        }
    }

    func hasManagedCalendars() -> Bool {
        guard CalendarSyncService.authorizationStatus() == .fullAccess else { return false }
        store.reset()
        return CalendarSyncSlot.allCases.contains { findExistingCalendar(for: $0) != nil }
    }

    func sync(
        occurrences: [CourseOccurrence],
        weekOneMonday: Date,
        exams: [ExamRecord],
        scheduleInputs: [CalendarScheduleInput],
        layout: CalendarSyncLayout,
        includeCourses: Bool,
        includeExams: Bool,
        includeScheduleItems: Bool,
        includeOnlineExams: Bool
    ) -> CalendarSyncOutcome {
        guard CalendarSyncService.authorizationStatus() == .fullAccess else {
            return .permissionDenied
        }
        store.reset()

        let plan = CalendarSchedulePlanner.makePlan(
            occurrences: occurrences,
            weekOneMonday: weekOneMonday,
            exams: exams,
            scheduleInputs: scheduleInputs,
            layout: layout,
            includeCourses: includeCourses,
            includeExams: includeExams,
            includeScheduleItems: includeScheduleItems,
            includeOnlineExams: includeOnlineExams,
            manageScheduleSlot: true
        )

        var totalCreated = 0
        var totalUpdated = 0
        var totalDeleted = 0
        var totalPlanned = 0

        do {
            for slot in plan.obsoleteSlots {
                try removeManagedCalendar(for: slot)
            }

            for bucket in plan.activeBuckets {
                let calendar = try resolveOrCreateCalendar(for: bucket.slot)
                let (existingItems, eventMap) = fetchExistingEvents(in: calendar, planned: bucket.events)
                let diff = CalendarSchedulePlanner.diff(existing: existingItems, planned: bucket.events)

                totalPlanned += bucket.events.count
                guard diff.hasChanges else { continue }

                for id in diff.deletes {
                    if let event = eventMap[id] {
                        try store.remove(event, span: .thisEvent, commit: false)
                        totalDeleted += 1
                    }
                }

                for item in diff.updates {
                    if let event = eventMap[item.identifier] {
                        apply(item.event, to: event, in: calendar)
                        try store.save(event, span: .thisEvent, commit: false)
                        totalUpdated += 1
                    }
                }

                for item in diff.creates {
                    let event = EKEvent(eventStore: store)
                    apply(item, to: event, in: calendar)
                    try store.save(event, span: .thisEvent, commit: false)
                    totalCreated += 1
                }

                try store.commit()
            }

            let now = Date()
            CalendarSyncSettings.lastSyncedAt = now
            CalendarSyncSettings.lastError = nil
            return .synced(
                created: totalCreated,
                updated: totalUpdated,
                deleted: totalDeleted,
                total: totalPlanned,
                syncedAt: now
            )
        } catch {
            store.reset()
            let message = error.localizedDescription
            CalendarSyncSettings.lastError = message
            return .failed(message)
        }
    }

    func removeManagedCalendars() -> String? {
        guard CalendarSyncService.authorizationStatus() == .fullAccess else {
            for slot in CalendarSyncSlot.allCases {
                CalendarSyncSettings.setCalendarIdentifier(nil, for: slot)
            }
            return nil
        }
        store.reset()
        do {
            for slot in CalendarSyncSlot.allCases {
                try removeManagedCalendar(for: slot)
            }
            CalendarSyncSettings.lastError = nil
            return nil
        } catch {
            store.reset()
            return error.localizedDescription
        }
    }

    // MARK: - 日历管理

    private func findExistingCalendar(for slot: CalendarSyncSlot) -> EKCalendar? {
        if let savedID = CalendarSyncSettings.calendarIdentifier(for: slot),
           let calendar = store.calendar(withIdentifier: savedID),
           calendar.allowsContentModifications {
            return calendar
        }
        if let matched = store.calendars(for: .event).first(where: {
            $0.title == slot.calendarTitle && $0.allowsContentModifications
        }) {
            CalendarSyncSettings.setCalendarIdentifier(matched.calendarIdentifier, for: slot)
            return matched
        }
        return nil
    }

    private func resolveOrCreateCalendar(for slot: CalendarSyncSlot) throws -> EKCalendar {
        if let existing = findExistingCalendar(for: slot) {
            if existing.title != slot.calendarTitle {
                existing.title = slot.calendarTitle
                try? store.saveCalendar(existing, commit: true)
            }
            return existing
        }

        let candidates = candidateSources()
        var lastError: Error?
        for source in candidates {
            let calendar = EKCalendar(for: .event, eventStore: store)
            calendar.title = slot.calendarTitle
            calendar.cgColor = calendarColor(for: slot)
            calendar.source = source
            do {
                try store.saveCalendar(calendar, commit: true)
                CalendarSyncSettings.setCalendarIdentifier(calendar.calendarIdentifier, for: slot)
                return calendar
            } catch {
                lastError = error
            }
        }

        if let lastError {
            throw lastError
        }
        throw NSError(
            domain: "CalendarSyncService",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "未找到可用的系统日历账户，请检查系统日历设置。"]
        )
    }

    private func removeManagedCalendar(for slot: CalendarSyncSlot) throws {
        guard let calendar = findExistingCalendar(for: slot) else {
            CalendarSyncSettings.setCalendarIdentifier(nil, for: slot)
            return
        }
        do {
            try store.removeCalendar(calendar, commit: true)
            CalendarSyncSettings.setCalendarIdentifier(nil, for: slot)
        } catch {
            // 个别日历源不允许删除日历时，退回清空日历内的日程。
            let (_, eventMap) = fetchExistingEvents(in: calendar, planned: [])
            if !eventMap.isEmpty {
                for event in eventMap.values {
                    try store.remove(event, span: .thisEvent, commit: false)
                }
                try store.commit()
            }
            CalendarSyncSettings.setCalendarIdentifier(nil, for: slot)
        }
    }

    private func candidateSources() -> [EKSource] {
        let writable = store.sources.filter { source in
            source.sourceType != .subscribed && source.sourceType != .birthdays
        }

        var ordered: [EKSource] = []
        var seen: Set<String> = []
        func append(_ source: EKSource?) {
            guard let source,
                  source.sourceType != .subscribed,
                  source.sourceType != .birthdays,
                  seen.insert(source.sourceIdentifier).inserted else { return }
            ordered.append(source)
        }

        append(store.defaultCalendarForNewEvents?.source)
        for source in writable where source.sourceType == .calDAV && source.title.localizedCaseInsensitiveContains("icloud") {
            append(source)
        }
        for source in writable where source.sourceType == .calDAV {
            append(source)
        }
        for source in writable where source.sourceType == .local {
            append(source)
        }
        for source in writable {
            append(source)
        }
        return ordered
    }

    private func calendarColor(for slot: CalendarSyncSlot) -> CGColor {
        switch slot {
        case .combined, .courses:
            return UIColor.systemBlue.cgColor
        case .exams:
            return UIColor.systemIndigo.cgColor
        case .schedule:
            return UIColor.systemTeal.cgColor
        }
    }

    // MARK: - 日程读写

    private func fetchExistingEvents(
        in calendar: EKCalendar,
        planned: [PlannedCalendarEvent]
    ) -> ([ExistingCalendarEvent], [String: EKEvent]) {
        let windows = CalendarSchedulePlanner.queryWindows(for: planned)
        var eventMap: [String: EKEvent] = [:]
        var items: [ExistingCalendarEvent] = []

        for window in windows {
            let predicate = store.predicateForEvents(
                withStart: window.start,
                end: window.end,
                calendars: [calendar]
            )
            for event in store.events(matching: predicate) {
                guard let id = event.eventIdentifier, eventMap[id] == nil else { continue }
                eventMap[id] = event
                items.append(ExistingCalendarEvent(
                    identifier: id,
                    syncKey: CalendarSchedulePlanner.syncKey(from: event.url),
                    title: event.title ?? "",
                    location: event.location,
                    notes: event.notes ?? "",
                    startDate: event.startDate,
                    endDate: event.endDate,
                    isAllDay: event.isAllDay
                ))
            }
        }
        return (items, eventMap)
    }

    private func apply(_ planned: PlannedCalendarEvent, to event: EKEvent, in calendar: EKCalendar) {
        event.calendar = calendar
        event.title = planned.title
        event.location = planned.location
        event.notes = planned.notes
        event.isAllDay = planned.isAllDay
        event.startDate = planned.startDate
        event.endDate = planned.endDate
        event.timeZone = planned.isAllDay ? nil : ExamRecord.campusCalendar.timeZone
        event.url = planned.syncURL
        if let alarms = event.alarms, !alarms.isEmpty {
            for alarm in alarms {
                event.removeAlarm(alarm)
            }
        }
        event.alarms = nil
    }
}

extension ScheduleItem {
    var calendarSyncInput: CalendarScheduleInput {
        let mappedKind: CalendarScheduleInput.Kind = {
            switch kind {
            case .event: return .event
            case .homework: return .homework
            case .customExam: return .customExam
            case .onlineExam: return .onlineExam
            case .onlineStudy: return .onlineStudy
            }
        }()
        return CalendarScheduleInput(
            id: id,
            kind: mappedKind,
            title: title,
            courseName: courseName,
            startDate: startDate,
            endDate: endDate,
            deadline: resolvedDeadline,
            isAllDay: isAllDay,
            location: location,
            seat: seat,
            durationMinutes: durationMinutes,
            remainingTaskCount: remainingTaskCount,
            note: note,
            isCompleted: isCompleted,
            completedAt: completedAt,
            displayTypeLabel: displayTypeLabel
        )
    }
}

// MARK: - 系统提醒事项（待办）同步

enum ReminderSyncSettings {
    static let enabledKey = "reminderSync.enabled"
    static let lastSyncedAtKey = "reminderSync.lastSyncedAt"
    static let lastErrorKey = "reminderSync.lastError"
    static let listIDKey = "reminderSync.listID"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var lastSyncedAt: Date? {
        get { UserDefaults.standard.object(forKey: lastSyncedAtKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: lastSyncedAtKey) }
    }

    static var lastError: String? {
        get { UserDefaults.standard.string(forKey: lastErrorKey) }
        set { UserDefaults.standard.set(newValue, forKey: lastErrorKey) }
    }

    static var listIdentifier: String? {
        get { UserDefaults.standard.string(forKey: listIDKey) }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: listIDKey)
            } else {
                UserDefaults.standard.removeObject(forKey: listIDKey)
            }
        }
    }
}

enum ReminderSyncService {
    private static let runner = ReminderSyncRunner()

    static func authorizationStatus() -> CalendarSyncAuthorization {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            return .fullAccess
        case .notDetermined:
            return .notDetermined
        case .writeOnly, .denied, .restricted:
            return .denied
        @unknown default:
            return .denied
        }
    }

    static func requestFullAccess() async -> Bool {
        await runner.requestFullAccess()
    }

    static func hasManagedList() async -> Bool {
        await runner.hasManagedList()
    }

    static func sync(scheduleItems: [ScheduleItem]) async -> CalendarSyncOutcome {
        await runner.sync(scheduleInputs: scheduleItems.map(\.calendarSyncInput))
    }

    static func removeManagedList() async -> String? {
        await runner.removeManagedList()
    }
}

private actor ReminderSyncRunner {
    private var store = EKEventStore()

    func requestFullAccess() async -> Bool {
        do {
            let granted = try await store.requestFullAccessToReminders()
            if granted {
                store = EKEventStore()
            }
            return granted
        } catch {
            return false
        }
    }

    func hasManagedList() -> Bool {
        guard ReminderSyncService.authorizationStatus() == .fullAccess else { return false }
        store.reset()
        return findExistingList() != nil
    }

    func sync(scheduleInputs: [CalendarScheduleInput]) async -> CalendarSyncOutcome {
        guard ReminderSyncService.authorizationStatus() == .fullAccess else {
            return .permissionDenied
        }
        store.reset()

        let planned = ReminderSyncPlanner.planReminders(inputs: scheduleInputs)

        do {
            let list = try resolveOrCreateList()
            let (existingItems, reminderMap) = await fetchExistingReminders(in: list)
            let diff = ReminderSyncPlanner.diff(existing: existingItems, planned: planned)

            if diff.hasChanges {
                for id in diff.deletes {
                    if let reminder = reminderMap[id] {
                        try store.remove(reminder, commit: false)
                    }
                }
                for item in diff.updates {
                    if let reminder = reminderMap[item.identifier] {
                        apply(item.reminder, to: reminder, in: list)
                        try store.save(reminder, commit: false)
                    }
                }
                for item in diff.creates {
                    let reminder = EKReminder(eventStore: store)
                    apply(item, to: reminder, in: list)
                    try store.save(reminder, commit: false)
                }
                try store.commit()
            }

            let now = Date()
            ReminderSyncSettings.lastSyncedAt = now
            ReminderSyncSettings.lastError = nil
            return .synced(
                created: diff.creates.count,
                updated: diff.updates.count,
                deleted: diff.deletes.count,
                total: planned.count,
                syncedAt: now
            )
        } catch {
            store.reset()
            let message = error.localizedDescription
            ReminderSyncSettings.lastError = message
            return .failed(message)
        }
    }

    func removeManagedList() async -> String? {
        guard ReminderSyncService.authorizationStatus() == .fullAccess else {
            ReminderSyncSettings.listIdentifier = nil
            return nil
        }
        store.reset()
        guard let list = findExistingList() else {
            ReminderSyncSettings.listIdentifier = nil
            return nil
        }
        do {
            try store.removeCalendar(list, commit: true)
            ReminderSyncSettings.listIdentifier = nil
            ReminderSyncSettings.lastError = nil
            return nil
        } catch {
            do {
                let (_, reminderMap) = await fetchExistingReminders(in: list)
                if !reminderMap.isEmpty {
                    for reminder in reminderMap.values {
                        try store.remove(reminder, commit: false)
                    }
                    try store.commit()
                }
                ReminderSyncSettings.listIdentifier = nil
                ReminderSyncSettings.lastError = nil
                return nil
            } catch {
                store.reset()
                return error.localizedDescription
            }
        }
    }

    private func findExistingList() -> EKCalendar? {
        if let savedID = ReminderSyncSettings.listIdentifier,
           let list = store.calendar(withIdentifier: savedID),
           list.allowsContentModifications {
            return list
        }
        if let matched = store.calendars(for: .reminder).first(where: {
            $0.title == ReminderSyncPlanner.listTitle && $0.allowsContentModifications
        }) {
            ReminderSyncSettings.listIdentifier = matched.calendarIdentifier
            return matched
        }
        return nil
    }

    private func resolveOrCreateList() throws -> EKCalendar {
        if let existing = findExistingList() {
            if existing.title != ReminderSyncPlanner.listTitle {
                existing.title = ReminderSyncPlanner.listTitle
                try? store.saveCalendar(existing, commit: true)
            }
            return existing
        }

        let candidates = candidateReminderSources()
        var lastError: Error?
        for source in candidates {
            let list = EKCalendar(for: .reminder, eventStore: store)
            list.title = ReminderSyncPlanner.listTitle
            list.cgColor = UIColor.systemTeal.cgColor
            list.source = source
            do {
                try store.saveCalendar(list, commit: true)
                ReminderSyncSettings.listIdentifier = list.calendarIdentifier
                return list
            } catch {
                lastError = error
            }
        }

        if let lastError {
            throw lastError
        }
        throw NSError(
            domain: "ReminderSyncService",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "未找到可用的系统提醒事项账户，请检查系统提醒事项设置。"]
        )
    }

    private func candidateReminderSources() -> [EKSource] {
        let writable = store.sources.filter { source in
            source.sourceType != .subscribed && source.sourceType != .birthdays
        }
        var ordered: [EKSource] = []
        var seen: Set<String> = []
        func append(_ source: EKSource?) {
            guard let source,
                  source.sourceType != .subscribed,
                  source.sourceType != .birthdays,
                  seen.insert(source.sourceIdentifier).inserted else { return }
            ordered.append(source)
        }

        append(store.defaultCalendarForNewReminders()?.source)
        for source in writable where source.sourceType == .calDAV && source.title.localizedCaseInsensitiveContains("icloud") {
            append(source)
        }
        for source in writable where source.sourceType == .calDAV {
            append(source)
        }
        for source in writable where source.sourceType == .local {
            append(source)
        }
        for source in writable {
            append(source)
        }
        return ordered
    }

    private func fetchExistingReminders(
        in list: EKCalendar
    ) async -> ([ExistingReminder], [String: EKReminder]) {
        let predicate = store.predicateForReminders(in: [list])
        let fetched: [EKReminder] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: reminders ?? [])
            }
        }
        var map: [String: EKReminder] = [:]
        var items: [ExistingReminder] = []
        let campusCalendar = ExamRecord.campusCalendar

        for reminder in fetched {
            let id = reminder.calendarItemIdentifier
            guard !id.isEmpty, map[id] == nil else { continue }
            map[id] = reminder

            let dueDate: Date? = {
                guard let comps = reminder.dueDateComponents else { return nil }
                var resolvedComps = comps
                if resolvedComps.calendar == nil { resolvedComps.calendar = campusCalendar }
                if resolvedComps.timeZone == nil { resolvedComps.timeZone = campusCalendar.timeZone }
                return resolvedComps.date ?? campusCalendar.date(from: resolvedComps)
            }()

            items.append(ExistingReminder(
                identifier: id,
                syncKey: ReminderSyncPlanner.syncKey(from: reminder.url),
                title: reminder.title ?? "",
                notes: reminder.notes ?? "",
                dueDate: dueDate,
                isCompleted: reminder.isCompleted,
                priority: reminder.priority
            ))
        }
        return (items, map)
    }

    private func apply(_ planned: PlannedReminder, to reminder: EKReminder, in list: EKCalendar) {
        let campusCalendar = ExamRecord.campusCalendar
        reminder.calendar = list
        reminder.title = planned.title
        reminder.notes = planned.notes
        reminder.url = planned.syncURL
        reminder.priority = planned.priority
        reminder.isCompleted = planned.isCompleted
        reminder.completionDate = planned.isCompleted ? (planned.completionDate ?? Date()) : nil

        if let due = planned.dueDate {
            var comps = campusCalendar.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            comps.calendar = campusCalendar
            comps.timeZone = campusCalendar.timeZone
            reminder.dueDateComponents = comps
        } else {
            reminder.dueDateComponents = nil
        }

        if let alarms = reminder.alarms, !alarms.isEmpty {
            for alarm in alarms {
                reminder.removeAlarm(alarm)
            }
        }
        reminder.alarms = nil
    }
}
