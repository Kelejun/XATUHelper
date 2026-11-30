import CryptoKit
import Foundation

enum CalendarSyncLayout: String, CaseIterable, Codable, Hashable {
    case combined
    case separate

    var label: String {
        switch self {
        case .combined: return "合并为一个日历"
        case .separate: return "课程与考试分开"
        }
    }
}

enum CalendarSyncSlot: String, CaseIterable, Hashable {
    case combined
    case courses
    case exams

    var calendarTitle: String {
        switch self {
        case .combined: return "XATune"
        case .courses: return "XATune 课程"
        case .exams: return "XATune 考试"
        }
    }
}

enum CalendarEventCategory: String, Codable, Hashable {
    case course
    case exam
}

struct PlannedCalendarEvent: Equatable, Hashable {
    var syncKey: String
    var category: CalendarEventCategory
    var title: String
    var location: String?
    var notes: String
    var startDate: Date
    var endDate: Date
    var isAllDay: Bool

    var syncURL: URL? {
        CalendarSchedulePlanner.syncURL(for: syncKey)
    }
}

struct ExistingCalendarEvent: Equatable, Hashable {
    var identifier: String
    var syncKey: String?
    var title: String
    var location: String?
    var notes: String
    var startDate: Date
    var endDate: Date
    var isAllDay: Bool
}

struct CalendarSyncBucketPlan: Equatable {
    var slot: CalendarSyncSlot
    var events: [PlannedCalendarEvent]
}

struct CalendarSyncPlan: Equatable {
    var activeBuckets: [CalendarSyncBucketPlan]
    var obsoleteSlots: [CalendarSyncSlot]
}

struct CalendarDiffUpdate: Equatable {
    var identifier: String
    var event: PlannedCalendarEvent
}

struct CalendarDiffResult: Equatable {
    var creates: [PlannedCalendarEvent]
    var updates: [CalendarDiffUpdate]
    var deletes: [String]
    var unchangedCount: Int

    var hasChanges: Bool {
        !creates.isEmpty || !updates.isEmpty || !deletes.isEmpty
    }
}

enum CalendarSchedulePlanner {
    static let defaultExamDurationMinutes = 120
    private static let syncURLScheme = "xatuhelper"
    private static let syncURLHost = "calendar"
    private static let syncURLQueryName = "k"

    static func makePlan(
        occurrences: [CourseOccurrence],
        weekOneMonday: Date,
        exams: [ExamRecord],
        layout: CalendarSyncLayout,
        includeCourses: Bool,
        includeExams: Bool
    ) -> CalendarSyncPlan {
        let courseEvents = includeCourses
            ? planCourses(occurrences: occurrences, weekOneMonday: weekOneMonday)
            : []
        let examEvents = includeExams
            ? planExams(exams: exams, prefixTitle: layout == .combined)
            : []

        switch layout {
        case .combined:
            if includeCourses || includeExams {
                let merged = (courseEvents + examEvents).sorted {
                    ($0.startDate, $0.endDate, $0.title, $0.syncKey) < ($1.startDate, $1.endDate, $1.title, $1.syncKey)
                }
                return CalendarSyncPlan(
                    activeBuckets: [CalendarSyncBucketPlan(slot: .combined, events: merged)],
                    obsoleteSlots: [.courses, .exams]
                )
            } else {
                return CalendarSyncPlan(activeBuckets: [], obsoleteSlots: CalendarSyncSlot.allCases)
            }

        case .separate:
            var active: [CalendarSyncBucketPlan] = []
            var obsolete: [CalendarSyncSlot] = [.combined]
            if includeCourses {
                active.append(CalendarSyncBucketPlan(slot: .courses, events: courseEvents))
            } else {
                obsolete.append(.courses)
            }
            if includeExams {
                active.append(CalendarSyncBucketPlan(slot: .exams, events: examEvents))
            } else {
                obsolete.append(.exams)
            }
            return CalendarSyncPlan(activeBuckets: active, obsoleteSlots: obsolete)
        }
    }

    static func planCourses(
        occurrences: [CourseOccurrence],
        weekOneMonday: Date
    ) -> [PlannedCalendarEvent] {
        let calendar = ExamRecord.campusCalendar
        let baseMonday = normalizedCampusDay(from: weekOneMonday, in: calendar)
        let weeks = Set(occurrences.flatMap(\.weeks)).sorted()
        var events: [PlannedCalendarEvent] = []
        var usedKeys: [String: Int] = [:]

        for week in weeks where (1...60).contains(week) {
            let blocks = occurrences
                .filter { $0.weeks.contains(week) }
                .courseBlocks()
                .filter { !$0.isPlaceholder && !$0.isRemote }

            for block in blocks where (1...7).contains(block.day) {
                let startMinutes = PeriodSchedule.startMinutes(of: block)
                let endMinutes = PeriodSchedule.endMinutes(of: block)
                guard startMinutes > 0, endMinutes > startMinutes,
                      let day = calendar.date(byAdding: .day, value: (week - 1) * 7 + (block.day - 1), to: baseMonday),
                      let startDate = calendar.date(byAdding: .minute, value: startMinutes, to: day),
                      let endDate = calendar.date(byAdding: .minute, value: endMinutes, to: day) else { continue }

                var noteLines = ["第 \(week) 周 · \(block.periodText)"]
                let teacher = block.teacher.trimmingCharacters(in: .whitespacesAndNewlines)
                if !teacher.isEmpty {
                    noteLines.append("教师：\(teacher)")
                }
                let courseKey = block.courseKey.trimmingCharacters(in: .whitespacesAndNewlines)
                if !courseKey.isEmpty && !courseKey.hasPrefix("local-") {
                    noteLines.append("课程号：\(courseKey)")
                }

                let room = block.room.trimmingCharacters(in: .whitespacesAndNewlines)
                let rawKey = "course|w\(week)|d\(block.day)|p\(block.startPeriod)-\(block.endPeriod)|\(block.id)"
                let syncKey = uniqueSyncKey(for: rawKey, usedKeys: &usedKeys)

                events.append(PlannedCalendarEvent(
                    syncKey: syncKey,
                    category: .course,
                    title: block.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    location: room.isEmpty ? nil : room,
                    notes: noteLines.joined(separator: "\n"),
                    startDate: startDate,
                    endDate: endDate,
                    isAllDay: false
                ))
            }
        }

        return events.sorted {
            ($0.startDate, $0.endDate, $0.title, $0.syncKey) < ($1.startDate, $1.endDate, $1.title, $1.syncKey)
        }
    }

    static func planExams(
        exams: [ExamRecord],
        prefixTitle: Bool
    ) -> [PlannedCalendarEvent] {
        let calendar = ExamRecord.campusCalendar
        var events: [PlannedCalendarEvent] = []
        var usedKeys: [String: Int] = [:]

        for exam in exams {
            guard let day = exam.dayDate(in: calendar) else { continue }
            let dayStart = calendar.startOfDay(for: day)

            let startDate: Date
            let endDate: Date
            let isAllDay: Bool
            if let startMinutes = exam.startMinutes,
               let start = calendar.date(byAdding: .minute, value: startMinutes, to: dayStart) {
                startDate = start
                if let endMinutes = exam.endMinutes, endMinutes > startMinutes,
                   let end = calendar.date(byAdding: .minute, value: endMinutes, to: dayStart) {
                    endDate = end
                } else {
                    endDate = start.addingTimeInterval(TimeInterval(defaultExamDurationMinutes * 60))
                }
                isAllDay = false
            } else {
                startDate = dayStart
                endDate = dayStart
                isAllDay = true
            }

            let courseName = exam.course.trimmingCharacters(in: .whitespacesAndNewlines)
            let examName = exam.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let baseTitle = courseName.isEmpty ? (examName.isEmpty ? "考试" : examName) : courseName
            let title = prefixTitle ? "考试：\(baseTitle)" : baseTitle

            let room = exam.room.trimmingCharacters(in: .whitespacesAndNewlines)
            let seat = exam.seat.trimmingCharacters(in: .whitespacesAndNewlines)
            let locationParts = [
                room.isEmpty ? nil : room,
                seat.isEmpty ? nil : "座位 \(seat)"
            ].compactMap { $0 }
            let location = locationParts.isEmpty ? nil : locationParts.joined(separator: " · ")

            var noteLines: [String] = []
            if !examName.isEmpty && examName != baseTitle {
                noteLines.append(examName)
            }
            let rawTime = exam.time.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rawTime.isEmpty {
                noteLines.append("时间：\(rawTime)")
            }
            if !room.isEmpty {
                noteLines.append("考场：\(room)")
            }
            if !seat.isEmpty {
                noteLines.append("座位号：\(seat)")
            }
            let note = exam.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty {
                noteLines.append("备注：\(note)")
            }
            let code = exam.code.trimmingCharacters(in: .whitespacesAndNewlines)
            if !code.isEmpty {
                noteLines.append("课程序号：\(code)")
            }

            let rawKey = "exam|\(exam.id)"
            let syncKey = uniqueSyncKey(for: rawKey, usedKeys: &usedKeys)

            events.append(PlannedCalendarEvent(
                syncKey: syncKey,
                category: .exam,
                title: title,
                location: location,
                notes: noteLines.joined(separator: "\n"),
                startDate: startDate,
                endDate: endDate,
                isAllDay: isAllDay
            ))
        }

        return events.sorted {
            ($0.startDate, $0.endDate, $0.title, $0.syncKey) < ($1.startDate, $1.endDate, $1.title, $1.syncKey)
        }
    }

    static func diff(
        existing: [ExistingCalendarEvent],
        planned: [PlannedCalendarEvent]
    ) -> CalendarDiffResult {
        var byKey: [String: [ExistingCalendarEvent]] = [:]
        for item in existing {
            if let key = item.syncKey, !key.isEmpty {
                byKey[key, default: []].append(item)
            }
        }

        var matchedExistingIDs: Set<String> = []
        var unmatchedPlanned: [PlannedCalendarEvent] = []
        var updates: [CalendarDiffUpdate] = []
        var unchangedCount = 0

        for item in planned {
            if var candidates = byKey[item.syncKey], !candidates.isEmpty {
                let chosen = candidates.removeFirst()
                byKey[item.syncKey] = candidates
                matchedExistingIDs.insert(chosen.identifier)
                if matches(existing: chosen, planned: item) {
                    unchangedCount += 1
                } else {
                    updates.append(CalendarDiffUpdate(identifier: chosen.identifier, event: item))
                }
            } else {
                unmatchedPlanned.append(item)
            }
        }

        var fallbackPool = existing.filter { !matchedExistingIDs.contains($0.identifier) }
        var creates: [PlannedCalendarEvent] = []

        for item in unmatchedPlanned {
            if let idx = fallbackPool.firstIndex(where: { fallbackMatches(existing: $0, planned: item) }) {
                let chosen = fallbackPool.remove(at: idx)
                matchedExistingIDs.insert(chosen.identifier)
                if matches(existing: chosen, planned: item) {
                    unchangedCount += 1
                } else {
                    updates.append(CalendarDiffUpdate(identifier: chosen.identifier, event: item))
                }
            } else {
                creates.append(item)
            }
        }

        let deletes = existing
            .filter { !matchedExistingIDs.contains($0.identifier) }
            .map(\.identifier)

        return CalendarDiffResult(
            creates: creates,
            updates: updates,
            deletes: deletes,
            unchangedCount: unchangedCount
        )
    }

    /// EventKit 的 predicateForEvents 单次查询上限为 4 年，这里按最多 3 年分段。
    static func queryWindows(
        for planned: [PlannedCalendarEvent],
        now: Date = Date()
    ) -> [(start: Date, end: Date)] {
        let calendar = ExamRecord.campusCalendar
        let defaultStart = calendar.date(byAdding: .year, value: -1, to: now) ?? now
        let defaultEnd = calendar.date(byAdding: .year, value: 2, to: now) ?? now

        var minDate = defaultStart
        var maxDate = defaultEnd
        if let first = planned.map(\.startDate).min(),
           let padded = calendar.date(byAdding: .day, value: -30, to: first),
           padded < minDate {
            minDate = padded
        }
        if let last = planned.map(\.endDate).max(),
           let padded = calendar.date(byAdding: .day, value: 30, to: last),
           padded > maxDate {
            maxDate = padded
        }

        var windows: [(Date, Date)] = []
        var cursor = minDate
        while cursor < maxDate {
            let next = calendar.date(byAdding: .year, value: 3, to: cursor) ?? maxDate
            let end = min(next, maxDate)
            windows.append((cursor, end))
            if end >= maxDate { break }
            cursor = end
        }
        return windows
    }

    static func syncURL(for syncKey: String) -> URL? {
        var components = URLComponents()
        components.scheme = syncURLScheme
        components.host = syncURLHost
        components.queryItems = [URLQueryItem(name: syncURLQueryName, value: syncKey)]
        return components.url
    }

    static func syncKey(from url: URL?) -> String? {
        guard let url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == syncURLScheme,
              components.host == syncURLHost,
              let value = components.queryItems?.first(where: { $0.name == syncURLQueryName })?.value,
              !value.isEmpty else { return nil }
        return value
    }

    private static func uniqueSyncKey(for raw: String, usedKeys: inout [String: Int]) -> String {
        let count = usedKeys[raw, default: 0] + 1
        usedKeys[raw] = count
        let source = count == 1 ? raw : "\(raw)#\(count)"
        let digest = SHA256.hash(data: Data(source.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    private static func normalizedCampusDay(from date: Date, in campusCalendar: Calendar) -> Date {
        let local = Calendar(identifier: .gregorian)
        let ymd = local.dateComponents([.year, .month, .day], from: date)
        if let resolved = campusCalendar.date(from: DateComponents(
            timeZone: campusCalendar.timeZone,
            year: ymd.year, month: ymd.month, day: ymd.day
        )) {
            return campusCalendar.startOfDay(for: resolved)
        }
        return campusCalendar.startOfDay(for: date)
    }

    private static func normalizedText(_ text: String?) -> String {
        (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matches(existing: ExistingCalendarEvent, planned: PlannedCalendarEvent) -> Bool {
        guard existing.syncKey == planned.syncKey,
              existing.isAllDay == planned.isAllDay,
              normalizedText(existing.title) == normalizedText(planned.title),
              normalizedText(existing.location) == normalizedText(planned.location),
              normalizedText(existing.notes) == normalizedText(planned.notes) else {
            return false
        }
        return datesMatch(existing: existing, planned: planned)
    }

    private static func fallbackMatches(existing: ExistingCalendarEvent, planned: PlannedCalendarEvent) -> Bool {
        guard existing.isAllDay == planned.isAllDay,
              normalizedText(existing.title) == normalizedText(planned.title) else {
            return false
        }
        return datesMatch(existing: existing, planned: planned)
    }

    private static func datesMatch(existing: ExistingCalendarEvent, planned: PlannedCalendarEvent) -> Bool {
        if planned.isAllDay {
            let calendar = ExamRecord.campusCalendar
            return calendar.isDate(existing.startDate, inSameDayAs: planned.startDate)
                && calendar.isDate(existing.endDate, inSameDayAs: planned.endDate)
        }
        return abs(existing.startDate.timeIntervalSince(planned.startDate)) < 1
            && abs(existing.endDate.timeIntervalSince(planned.endDate)) < 1
    }
}
