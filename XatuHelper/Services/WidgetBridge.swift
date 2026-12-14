import Foundation
import WidgetKit

/// 把当前状态压成小组件能读的快照，写到 App Group 容器里
extension AppState {
    func publishWidgetSnapshot() {
        guard !isDemoMode else { return }
        PhoneWatchBridge.shared.start(app: self)
        let calendar = WatchSnapshot.campusCalendar
        let today = calendar.startOfDay(for: Date())
        // Calendar 里周日是 1，转成周一=1
        let weekdayIndex = (calendar.component(.weekday, from: today) + 5) % 7 + 1
        let week = TimetableDates.week(of: today, monday: reminderMonday)
        let hideRemote = TimetableDisplaySettings.hideRemoteCourses
        func blocks(on date: Date) -> [CourseBlock] {
            let week = TimetableDates.week(of: date, monday: reminderMonday)
            let day = (calendar.component(.weekday, from: date) + 5) % 7 + 1
            return reminderOccurrences
                .filter { $0.weeks.contains(week) && $0.day == day && TimetableDisplaySettings.shouldDisplay($0, hideRemoteCourses: hideRemote) }
                .courseBlocks()
        }

        let todayBlocks = blocks(on: today)

        let courses = todayBlocks.map { block in
            WidgetSnapshot.Course(
                id: block.id,
                name: block.name,
                room: block.shortRoom,
                startMinutes: PeriodSchedule.startMinutes(of: block),
                endMinutes: PeriodSchedule.endMinutes(of: block),
                colorIndex: CoursePalette.index(forCourseKey: block.courseKey)
            )
        }.sorted { $0.startMinutes < $1.startMinutes }

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let tomorrowWeekday = (calendar.component(.weekday, from: tomorrow) + 5) % 7 + 1
        let tomorrowCourses = blocks(on: tomorrow)
            .map { block in
                WidgetSnapshot.Course(
                    id: block.id,
                    name: block.name,
                    room: block.shortRoom,
                    startMinutes: PeriodSchedule.startMinutes(of: block),
                    endMinutes: PeriodSchedule.endMinutes(of: block),
                    colorIndex: CoursePalette.index(forCourseKey: block.courseKey)
                )
            }
            .sorted { $0.startMinutes < $1.startMinutes }

        let now = Date()
        let showElectricity = !isStandaloneMode && canUseCAS
        let upcomingExams: [WidgetSnapshot.Exam] = datedExams.filter { $0.end > now }.sorted { $0.start < $1.start }.map { exam in
            let time = exam.time.range(of: #"\d{1,2}[:：]\d{2}"#, options: .regularExpression)
            return WidgetSnapshot.Exam(title: exam.name, date: exam.start,
                                       days: WatchSnapshot.days(from: now, to: exam.start),
                                       end: exam.end, startTime: time.map { String(exam.time[$0]).replacingOccurrences(of: "：", with: ":") },
                                       room: exam.room, seat: exam.seat)
        }
        let upcomingDeadlines: [WidgetSnapshot.Deadline] = ScheduleAggregator.upcomingDeadlines(
            from: scheduleItems,
            limit: 8,
            now: now,
            calendar: calendar
        ).compactMap { item in
            guard let ddl = item.resolvedDeadline else { return nil }
            return WidgetSnapshot.Deadline(
                id: item.id,
                title: item.title,
                courseName: item.courseName,
                kindLabel: item.kind.shortLabel,
                deadline: ddl,
                remainingTaskCount: item.remainingTaskCount,
                isOverdue: ddl < now
            )
        }
        var snapshot = WidgetSnapshot(
            generatedAt: now,
            week: week,
            weekday: weekdayIndex,
            courses: courses,
            tomorrowCourses: tomorrowCourses,
            tomorrowWeekday: tomorrowWeekday,
            balance: showElectricity ? electricityBalance.flatMap(Double.init) : nil,
            balanceUnit: showElectricity ? dorm?.balanceUnit : nil,
            balanceUpdatedAt: showElectricity ? electricityCheckedAt : nil,
            roomName: showElectricity ? dorm?.roomName : nil,
            upcomingBreak: isStandaloneMode ? nil : upcomingBreakForWidget(),
            nextExam: upcomingExams.first,
            upcomingExams: upcomingExams,
            upcomingDeadlines: upcomingDeadlines,
            loggedIn: isLoggedIn,
            isStandaloneMode: isStandaloneMode
        )

        snapshot.datedCourses = (0..<14).flatMap { offset -> [WidgetSnapshot.Course] in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return [] }
            return blocks(on: date).map { block in
                WidgetSnapshot.Course(id: "\(offset)-\(block.id)", name: block.name, room: block.shortRoom,
                    startMinutes: PeriodSchedule.startMinutes(of: block), endMinutes: PeriodSchedule.endMinutes(of: block),
                    colorIndex: CoursePalette.index(forCourseKey: block.courseKey), day: date)
            }.sorted { $0.startMinutes < $1.startMinutes }
        }
        if !isLoggedIn { snapshot = .empty }
        WidgetStore.write(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func upcomingBreakForWidget() -> WidgetSnapshot.Break? {
        guard let info = CalendarCache.load(), !info.semesters.isEmpty else { return nil }
        let today = Calendar.current.startOfDay(for: Date())
        let formatter = Self.dayKeyFormatter
        var candidates: [(String, Date)] = []

        for (index, span) in info.semesters.enumerated() {
            if let start = formatter.date(from: span.start) {
                candidates.append(("\(span.label)开学", start))
            }
            if let end = formatter.date(from: span.end),
               let dayAfter = Calendar.current.date(byAdding: .day, value: 1, to: end) {
                candidates.append((index == 0 ? "放寒假" : "放暑假", dayAfter))
            }
        }

        guard let next = candidates
            .filter({ $0.1 >= today })
            .min(by: { $0.1 < $1.1 }) else { return nil }

        let days = Calendar.current.dateComponents([.day], from: today, to: next.1).day ?? 0
        return WidgetSnapshot.Break(title: next.0, date: next.1, days: days)
    }

    static let dayKeyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
