import Foundation

@main
struct WatchHomeTests {
    static func main() {
        let friday = WatchSnapshot.parseDay("2027-12-31")!
        let calendar = WatchSnapshot.campusCalendar
        func day(_ offset: Int) -> Date {
            calendar.date(byAdding: .day, value: offset, to: friday)!
        }
        func lesson(_ offset: Int) -> WatchSnapshot.Lesson {
            let start = day(offset).addingTimeInterval(8 * 3600)
            return .init(id: String(offset), name: "", room: "", fullRoom: "", teacher: "",
                         periods: "", start: start, end: start.addingTimeInterval(3600))
        }
        func exam(_ offset: Int) -> WatchSnapshot.Exam {
            .init(id: String(offset), name: "", start: day(offset), end: day(offset + 1),
                  time: "", room: "", seat: "", note: "")
        }

        var snapshot = WatchSnapshot.empty
        snapshot.loggedIn = true
        let lateFriday = day(1).addingTimeInterval(-1)
        snapshot.lessons = [lesson(3), lesson(0), lesson(2)]
        precondition(snapshot.nextHomeLesson(at: friday) == lesson(0))
        precondition(snapshot.nextHomeLesson(at: lateFriday) == nil)
        precondition(snapshot.nextTimetableDay(after: friday) == day(2))
        precondition(snapshot.nextHomeLesson(at: day(1)) == lesson(2))
        snapshot.lessons.append(lesson(1))
        precondition(snapshot.nextHomeLesson(at: lateFriday) == lesson(1))
        precondition(snapshot.nextTimetableDay(after: friday) == day(1))
        precondition(snapshot.nextTimetableDay(after: day(3)) == nil)

        for (offset, title) in [(0, "今日课表"), (1, "明日课表"), (2, "后天课表"),
                                (3, "下周一课表"), (9, "下周日课表"), (10, "1月10日课表")] {
            precondition(WatchSnapshot.timetableTitle(for: day(offset), relativeTo: friday) == title)
        }

        snapshot.exams = [exam(8), exam(7), exam(4), exam(3), exam(-1)]
        for offset in [3, 4, 7, 8] {
            switch (offset, snapshot.homeExam(at: lateFriday)) {
            case (3, .aboveCourses(let item)), (4, .belowCourses(let item)), (7, .belowCourses(let item)):
                precondition(item == exam(offset))
            case (8, nil): break
            default: preconditionFailure("Unexpected placement for exam in \(offset) days")
            }
            snapshot.exams.removeAll { $0.id == String(offset) }
        }
        snapshot.exams = [exam(0)]
        guard case .aboveCourses = snapshot.homeExam(at: lateFriday) else { preconditionFailure("Ongoing exam") }
        precondition(snapshot.homeExam(at: day(1)) == nil)
        checkCourseProgress(on: friday)
        checkExamActivity(on: friday)
        checkScheduleAndDeadlines(on: friday)
        checkWatchCacheTodoConvergence(on: friday)
        checkModesAndLowBalance()
        print("Passed Watch home and timetable checks")
    }

    static func checkScheduleAndDeadlines(on day: Date) {
        let calendar = WatchSnapshot.campusCalendar
        func time(_ minute: Int, offset: Int = 0) -> Date {
            calendar.date(byAdding: .minute, value: minute + offset * 1440, to: day)!
        }

        let now = time(600) // 10:00
        let overdue = WatchSnapshot.ScheduleEntry(
            id: "overdue", kind: .homework, typeLabel: "作业", title: "逾期作业",
            deadline: time(540, offset: 0)
        )
        let today = WatchSnapshot.ScheduleEntry(
            id: "today", kind: .homework, typeLabel: "作业", title: "今天作业",
            deadline: time(1200, offset: 0)
        )
        let within3 = WatchSnapshot.ScheduleEntry(
            id: "d3", kind: .homework, typeLabel: "作业", title: "三天内作业",
            deadline: time(720, offset: 2)
        )
        let within7 = WatchSnapshot.ScheduleEntry(
            id: "d7", kind: .onlineExam, typeLabel: "线上考", title: "七天内线上考",
            deadline: time(720, offset: 5)
        )
        let later = WatchSnapshot.ScheduleEntry(
            id: "later", kind: .homework, typeLabel: "作业", title: "更晚作业",
            deadline: time(720, offset: 10)
        )
        let studyLow = WatchSnapshot.ScheduleEntry(
            id: "s1", kind: .onlineStudy, typeLabel: "线上课", title: "A课程学习",
            courseName: "A", remainingTaskCount: 2
        )
        let studyHigh = WatchSnapshot.ScheduleEntry(
            id: "s2", kind: .onlineStudy, typeLabel: "线上课", title: "B课程学习",
            courseName: "B", remainingTaskCount: 5
        )
        let completed = WatchSnapshot.ScheduleEntry(
            id: "done", kind: .homework, typeLabel: "作业", title: "已完成作业",
            deadline: time(400), isCompleted: true, completedAt: time(450)
        )
        let allDayEvent = WatchSnapshot.ScheduleEntry(
            id: "allday", kind: .event, typeLabel: "日程", title: "全天事件",
            startDate: time(0), isAllDay: true
        )
        let timedEvent = WatchSnapshot.ScheduleEntry(
            id: "event", kind: .event, typeLabel: "日程", title: "组会",
            startDate: time(840), endDate: time(900)
        )
        let customExamEntry = WatchSnapshot.ScheduleEntry(
            id: "custom-ex", kind: .customExam, typeLabel: "考试", title: "自定义期中",
            startDate: time(720), endDate: time(840)
        )

        var snapshot = WatchSnapshot.empty
        snapshot.loggedIn = true
        snapshot.lessons = [
            .init(id: "l1", name: "高数", room: "教1", fullRoom: "教1", teacher: "", periods: "1-2",
                  start: time(500), end: time(600))
        ]
        snapshot.exams = [
            .init(id: "schedule-custom-ex", name: "自定义期中", start: time(720), end: time(840),
                  time: "12:00-14:00", room: "教2", seat: "", note: ""),
            .init(id: "official-ex", name: "教务考试", start: time(960), end: time(1080),
                  time: "16:00-18:00", room: "教3", seat: "5", note: "")
        ]
        snapshot.scheduleEntries = [later, today, overdue, studyLow, studyHigh, within7, within3, completed, allDayEvent, timedEvent, customExamEntry]

        let buckets = snapshot.deadlineBuckets(at: now)
        precondition(buckets.map(\.urgency) == [.overdue, .today, .withinThreeDays, .withinSevenDays, .later, .noDeadline])
        precondition(buckets.last?.items.map(\.id) == ["s2", "s1"])
        precondition(snapshot.completedDeadlines().map(\.id) == ["done"])

        let summary = snapshot.urgentDeadlineSummary(at: now)
        precondition(summary.overdue == 1 && summary.urgent == 3)
        precondition(WatchSnapshot.deadlineRelativeText(overdue.deadline!, relativeTo: now) == "已逾期")
        precondition(WatchSnapshot.deadlineRelativeText(today.deadline!, relativeTo: now) == "今天 20:00")
        precondition(WatchSnapshot.deadlineRelativeText(within3.deadline!, relativeTo: now) == "后天 12:00")
        precondition(WatchSnapshot.deadlineRelativeText(within7.deadline!, relativeTo: now) == "5 天后")

        let todaySchedule = snapshot.daySchedule(on: day)
        precondition(todaySchedule.pinnedItems.map(\.id) == ["allday"])
        // Custom exam from exams[] matching schedule-custom-ex must be deduplicated against scheduleEntries.
        // Today's 7 items: l1, done, overdue, custom-ex, event, official-ex, today.
        precondition(todaySchedule.timelineItems.count == 7)
        precondition(todaySchedule.timelineItems.filter {
            if case .exam = $0 { return true }
            return false
        }.count == 1)

        precondition(snapshot.nextActiveDay(after: day) == time(0, offset: 2))
        precondition(snapshot.upcomingActiveDays(from: day, horizonDays: 14, limit: 10).count == 4)
        precondition(snapshot.currentOrNextTodayEvent(at: now)?.id == "event")

        let timelineDates = snapshot.timelineDates(after: now, horizon: 48 * 3600)
        precondition(timelineDates.contains(today.deadline!))
        precondition(timelineDates.contains(timedEvent.startDate!))
    }

    static func checkWatchCacheTodoConvergence(on day: Date) {
        let t0 = day.addingTimeInterval(100)
        let t1 = day.addingTimeInterval(200)
        let t2 = day.addingTimeInterval(300)

        var snap = WatchSnapshot.empty
        snap.accountID = "u1"
        snap.loggedIn = true
        snap.generatedAt = t0
        snap.scheduleEntries = [
            .init(id: "item1", kind: .homework, typeLabel: "作业", title: "测试作业", updatedAt: t0)
        ]

        var cache = WatchCache()
        precondition(cache.receive(snap))

        let action = WatchTodoAction(actionID: "a1", accountID: "u1", itemID: "item1", isCompleted: true, timestamp: t1)
        precondition(cache.applyLocalTodoAction(action))
        precondition(cache.snapshot?.resolvedScheduleEntries.first?.isCompleted == true)
        precondition(cache.pendingTodoActions?.count == 1)

        // Older snapshot arriving late must NOT revert optimistic completion.
        var stale = snap
        stale.generatedAt = t0.addingTimeInterval(50)
        precondition(cache.receive(stale))
        precondition(cache.snapshot?.resolvedScheduleEntries.first?.isCompleted == true)
        precondition(cache.pendingTodoActions?.count == 1)

        // Newer snapshot confirms and clears pending action.
        var fresh = snap
        fresh.generatedAt = t2
        fresh.scheduleEntries = [
            .init(id: "item1", kind: .homework, typeLabel: "作业", title: "测试作业", isCompleted: true, completedAt: t1, updatedAt: t1)
        ]
        precondition(cache.receive(fresh))
        precondition(cache.pendingTodoActions == nil)
        precondition(cache.snapshot?.resolvedScheduleEntries.first?.isCompleted == true)

        // Switching account clears pending actions.
        let action2 = WatchTodoAction(actionID: "a2", accountID: "u1", itemID: "item1", isCompleted: false, timestamp: t2.addingTimeInterval(10))
        precondition(cache.applyLocalTodoAction(action2))
        var otherUserDesc = WatchSyncDescriptor(snap)
        otherUserDesc.accountID = "u2"
        otherUserDesc.generatedAt = t2.addingTimeInterval(20)
        precondition(cache.receive(otherUserDesc))
        precondition(cache.snapshot == nil)
        precondition(cache.pendingTodoActions == nil)
    }

    static func checkModesAndLowBalance() {
        var undergrad = WatchSnapshot.empty
        undergrad.balance = "8.5"
        precondition(undergrad.supportsElectricity && undergrad.supportsHoliday && undergrad.isLowBalance)
        undergrad.balance = "¥12.00"
        precondition(!undergrad.isLowBalance)

        var gradUnbound = WatchSnapshot.empty
        gradUnbound.isGraduateMode = true
        gradUnbound.canUseCAS = false
        precondition(!gradUnbound.supportsElectricity && gradUnbound.supportsHoliday)

        var gradBound = WatchSnapshot.empty
        gradBound.isGraduateMode = true
        gradBound.canUseCAS = true
        precondition(gradBound.supportsElectricity && gradBound.supportsHoliday)

        var standalone = WatchSnapshot.empty
        standalone.isStandaloneMode = true
        precondition(!standalone.supportsElectricity && !standalone.supportsHoliday)
    }

    static func checkExamActivity(on day: Date) {
        func time(_ minute: Int) -> Date { day.addingTimeInterval(Double(minute * 60)) }
        let morning = WatchSnapshot.Exam(id: "e1", name: "数据结构", start: time(540), end: time(660),
                                         time: "09:00-11:00", room: "教3-402", seat: "28", note: "", hasStartTime: true)
        let afternoon = WatchSnapshot.Exam(id: "e2", name: "大学英语", start: time(840), end: time(960),
                                           time: "14:00-16:00", room: "", seat: "", note: "", hasStartTime: true)
        let untimed = WatchSnapshot.Exam(id: "e3", name: "体育", start: time(0), end: time(1440),
                                         time: "", room: "操场", seat: "", note: "", hasStartTime: false)
        let third = WatchSnapshot.Exam(id: "e4", name: "计算机网络", start: time(1080), end: time(1200),
                                       time: "18:00-20:00", room: "教2-101", seat: "12", note: "", hasStartTime: true)

        var snapshot = WatchSnapshot.empty
        snapshot.loggedIn = true
        snapshot.exams = [third, afternoon, untimed, morning]

        let before = ExamActivitySlot.upcoming(in: snapshot, at: time(470))
        precondition(before.map(\.exam.id) == ["e1", "e2"])
        precondition(before[0].visibleFrom == time(480) && before[0].begins == time(480))
        precondition(before[0].activityID == "exam-e1")
        precondition(before[1].visibleFrom == time(780))
        precondition(morning.displayRoom == "教3-402" && morning.displaySeat == "28")
        precondition(afternoon.displayRoom == "考场待定" && afternoon.displaySeat == nil)

        // Custom lead time (e.g. 45 minutes)
        let customLead = ExamActivitySlot.upcoming(in: snapshot, at: time(470), leadMinutes: 45)
        precondition(customLead.first?.visibleFrom == time(495))

        // No "in-exam" state: once start time is reached, it is excluded immediately.
        let atStart = ExamActivitySlot.upcoming(in: snapshot, at: time(540))
        precondition(atStart.map(\.exam.id) == ["e2", "e4"])

        // Untimed exams are never scheduled.
        snapshot.exams = [untimed]
        precondition(ExamActivitySlot.upcoming(in: snapshot, at: time(-30)).isEmpty)

        // Signed-out snapshot returns nothing.
        snapshot.exams = [morning]
        snapshot.loggedIn = false
        precondition(ExamActivitySlot.upcoming(in: snapshot, at: time(470)).isEmpty)
    }

    static func checkCourseProgress(on day: Date) {
        func time(_ minute: Int) -> Date { day.addingTimeInterval(Double(minute * 60)) }
        func lesson(_ room: String, _ start: Int, _ end: Int) -> WatchSnapshot.Lesson {
            .init(id: room, name: "", room: room, fullRoom: "", teacher: "", periods: "",
                  start: time(start), end: time(end))
        }
        var snapshot = WatchSnapshot.empty
        snapshot.loggedIn = true
        let first = lesson("5B502", 500, 600)
        for gap in [10, 20, 30, 31] {
            let next = lesson("3A201", 600 + gap, 700)
            snapshot.lessons = [next, first]
            func state(at minute: Int) -> WatchCourseProgress {
                WatchCourseProgress(snapshot: snapshot, at: time(minute))
            }
            let preparation = state(at: 470)
            precondition(preparation.previous == nil && preparation.preparationInterval == time(470)...first.start)
            let firstStart = state(at: 500)
            precondition(firstStart.lesson == first && firstStart.preparationInterval == nil)
            let before = CourseActivitySlot.upcoming(in: snapshot, at: time(469))
            precondition(before.map(\.lesson) == [first, next] && before[0].visibleFrom == time(470))
            let classOnly = CourseActivitySlot.upcoming(in: snapshot, at: time(480), beforeClass: false)
            precondition(classOnly.map(\.visibleFrom) == [first.start, next.start])
            precondition(classOnly.allSatisfy { $0.includesClass && $0.previousRoom == nil })
            let preparationOnly = CourseActivitySlot.upcoming(in: snapshot, at: time(480), duringClass: false)
            precondition(preparationOnly.map(\.lesson) == [first, next] && !preparationOnly[0].includesClass)
            precondition(CourseActivitySlot.upcoming(in: snapshot, at: first.start, duringClass: false).map(\.lesson) == [next])
            precondition(CourseActivitySlot.upcoming(in: snapshot, at: first.start, beforeClass: false, duringClass: false).isEmpty)
            let during = CourseActivitySlot.upcoming(in: snapshot, at: time(550))
            precondition(during.map(\.lesson) == [first, next])
            precondition(during[1].visibleFrom == time(max(600, 600 + gap - 30)))
            precondition(during[1].previousRoom == (gap <= 30 ? first.displayRoom : nil))
            let atEnd = CourseActivitySlot.upcoming(in: snapshot, at: time(700))
            precondition(atEnd.isEmpty)
            let breakStart = max(600, 600 + gap - 30)
            let between = state(at: 600)
            precondition(between.lesson == next && between.previous == (gap <= 30 ? first : nil))
            precondition(between.preparationInterval == time(breakStart)...next.start)
            let nextStart = state(at: 600 + gap)
            precondition(nextStart.lesson == next && nextStart.preparationInterval == nil)
        }
        // Custom before-class lead time applies before first class, while between-class breaks stay automatic.
        let shortBreakNext = lesson("3A201", 620, 700)
        snapshot.lessons = [first, shortBreakNext]
        let customFirst = CourseActivitySlot.upcoming(in: snapshot, at: time(400), beforeLeadMinutes: 45)
        precondition(customFirst.first?.visibleFrom == time(455) && customFirst.first?.begins == time(455))
        precondition(customFirst.last?.visibleFrom == time(600) && customFirst.last?.previousRoom == first.displayRoom)
        let shortLead = CourseActivitySlot.upcoming(in: snapshot, at: time(400), beforeLeadMinutes: 15)
        precondition(shortLead.first?.visibleFrom == time(485))
        precondition(shortLead.last?.visibleFrom == time(600) && shortLead.last?.previousRoom == first.displayRoom)

        let afternoon = lesson("3A201", 730, 790)
        snapshot.lessons = [lesson("5B502", 660, 720), afternoon]
        let lunch = WatchCourseProgress(snapshot: snapshot, at: time(720))
        precondition(lunch.lesson == afternoon && lunch.previous == nil)
        precondition(lunch.preparationInterval == time(700)...time(730))
        let beforeLunch = CourseActivitySlot.upcoming(in: snapshot, at: time(690))
        precondition(beforeLunch.last?.visibleFrom == time(720) && beforeLunch.last?.previousRoom == nil)
        snapshot.lessons = [lesson("5B502", -60, -5), lesson("3A201", 10, 60)]
        precondition(WatchCourseProgress(snapshot: snapshot, at: time(0)).previous == nil)
        snapshot.loggedIn = false
        let signedOut = WatchCourseProgress(snapshot: snapshot, at: time(0))
        precondition(signedOut.lesson == nil && signedOut.preparationInterval == nil)
        precondition(CourseActivitySlot.upcoming(in: snapshot, at: time(0)).isEmpty)
    }
}
