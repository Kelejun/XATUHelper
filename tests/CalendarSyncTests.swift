import Foundation

@main
struct CalendarSyncTests {
    static func main() {
        let calendar = ExamRecord.campusCalendar
        func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(
                timeZone: calendar.timeZone,
                year: year, month: month, day: day, hour: hour, minute: minute
            ))!
        }

        let weekOneMonday = makeDate(2026, 9, 7)

        let occurrences: [CourseOccurrence] = [
            // 教3 楼 3-4 节连排（应走 10:10-11:40）
            CourseOccurrence(
                id: "c1|0|2|教3-109|张老师", courseKey: "01001.01", name: "高等数学",
                teacher: "张老师", room: "教3-109", day: 1, period: 3, weeks: [1, 3],
                isRemote: false, isPlaceholder: false
            ),
            CourseOccurrence(
                id: "c1|0|3|教3-109|张老师", courseKey: "01001.01", name: "高等数学",
                teacher: "张老师", room: "教3-109", day: 1, period: 4, weeks: [1, 3],
                isRemote: false, isPlaceholder: false
            ),
            // 普通教学楼 3-4 节（应走 10:20-12:00）
            CourseOccurrence(
                id: "c2|1|2|教1-201|李老师", courseKey: "02002.01", name: "大学英语",
                teacher: "李老师", room: "教1-201", day: 2, period: 3, weeks: [1],
                isRemote: false, isPlaceholder: false
            ),
            CourseOccurrence(
                id: "c2|1|3|教1-201|李老师", courseKey: "02002.01", name: "大学英语",
                teacher: "李老师", room: "教1-201", day: 2, period: 4, weeks: [1],
                isRemote: false, isPlaceholder: false
            ),
            // 线上课与占位课应被忽略
            CourseOccurrence(
                id: "remote|2|0||", courseKey: "R1", name: "网课",
                teacher: "", room: "平台修读", day: 3, period: 1, weeks: [1],
                isRemote: true, isPlaceholder: false
            ),
            CourseOccurrence(
                id: "placeholder|2|1||", courseKey: "P1", name: "实践占位",
                teacher: "", room: "", day: 3, period: 2, weeks: [1],
                isRemote: false, isPlaceholder: true
            )
        ]

        let exams: [ExamRecord] = [
            ExamRecord(
                id: "ex1", course: "高等数学", code: "01001.01", name: "期末考试",
                time: "2026-12-20 09:00-11:00", room: "教1-101", seat: "12", note: "带计算器"
            ),
            ExamRecord(
                id: "ex2", course: "大学物理", code: "03003.01", name: "期末考试",
                time: "2026-12-22 19:00", room: "教2-305", seat: "", note: ""
            ),
            ExamRecord(
                id: "ex3", course: "工程训练", code: "04004.01", name: "考核",
                time: "2026-12-24", room: "", seat: "5", note: ""
            ),
            ExamRecord(
                id: "ex4", course: "待定考试", code: "05005.01", name: "期末",
                time: "时间待定", room: "", seat: "", note: ""
            )
        ]

        // 1. 合并为一个日历
        let combinedPlan = CalendarSchedulePlanner.makePlan(
            occurrences: occurrences,
            weekOneMonday: weekOneMonday,
            exams: exams,
            layout: .combined,
            includeCourses: true,
            includeExams: true
        )
        precondition(combinedPlan.activeBuckets.count == 1)
        precondition(combinedPlan.activeBuckets[0].slot == .combined)
        precondition(combinedPlan.obsoleteSlots == [.courses, .exams])

        let combinedEvents = combinedPlan.activeBuckets[0].events
        // 2 weeks of 高等数学 + 1 week of 大学英语 + 3 dated exams = 6
        precondition(combinedEvents.count == 6)

        let jiaoSanWeek1 = combinedEvents.first { $0.title == "高等数学" && $0.startDate == makeDate(2026, 9, 7, 10, 10) }
        precondition(jiaoSanWeek1 != nil)
        precondition(jiaoSanWeek1?.endDate == makeDate(2026, 9, 7, 11, 40))
        precondition(jiaoSanWeek1?.location == "教3-109")
        precondition(jiaoSanWeek1?.notes.contains("第 1 周 · 第 3-4 节") == true)
        precondition(jiaoSanWeek1?.notes.contains("教师：张老师") == true)

        let jiaoSanWeek3 = combinedEvents.first { $0.title == "高等数学" && $0.startDate == makeDate(2026, 9, 21, 10, 10) }
        precondition(jiaoSanWeek3 != nil)
        precondition(jiaoSanWeek3?.endDate == makeDate(2026, 9, 21, 11, 40))

        let regularClass = combinedEvents.first { $0.title == "大学英语" }
        precondition(regularClass?.startDate == makeDate(2026, 9, 8, 10, 20))
        precondition(regularClass?.endDate == makeDate(2026, 9, 8, 12, 0))

        let timedExam = combinedEvents.first { $0.title == "考试：高等数学" }
        precondition(timedExam != nil)
        precondition(timedExam?.isAllDay == false)
        precondition(timedExam?.startDate == makeDate(2026, 12, 20, 9, 0))
        precondition(timedExam?.endDate == makeDate(2026, 12, 20, 11, 0))
        precondition(timedExam?.location == "教1-101 · 座位 12")
        precondition(timedExam?.notes.contains("备注：带计算器") == true)

        let startOnlyExam = combinedEvents.first { $0.title == "考试：大学物理" }
        precondition(startOnlyExam?.isAllDay == false)
        precondition(startOnlyExam?.startDate == makeDate(2026, 12, 22, 19, 0))
        precondition(startOnlyExam?.endDate == makeDate(2026, 12, 22, 21, 0))
        precondition(startOnlyExam?.location == "教2-305")

        let allDayExam = combinedEvents.first { $0.title == "考试：工程训练" }
        precondition(allDayExam?.isAllDay == true)
        precondition(allDayExam?.startDate == makeDate(2026, 12, 24, 0, 0))
        precondition(allDayExam?.endDate == makeDate(2026, 12, 24, 0, 0))
        precondition(allDayExam?.location == "座位 5")

        // 2. 课程与考试分开
        let separatePlan = CalendarSchedulePlanner.makePlan(
            occurrences: occurrences,
            weekOneMonday: weekOneMonday,
            exams: exams,
            layout: .separate,
            includeCourses: true,
            includeExams: true
        )
        precondition(separatePlan.activeBuckets.map(\.slot) == [.courses, .exams])
        precondition(separatePlan.obsoleteSlots == [.combined])
        precondition(separatePlan.activeBuckets[0].events.count == 3)
        precondition(separatePlan.activeBuckets[1].events.count == 3)
        precondition(separatePlan.activeBuckets[1].events.contains { $0.title == "高等数学" && $0.category == .exam })

        // 分开模式下关闭考试，考试日历应进入待清理列表
        let coursesOnlySeparate = CalendarSchedulePlanner.makePlan(
            occurrences: occurrences,
            weekOneMonday: weekOneMonday,
            exams: exams,
            layout: .separate,
            includeCourses: true,
            includeExams: false
        )
        precondition(coursesOnlySeparate.activeBuckets.map(\.slot) == [.courses])
        precondition(Set(coursesOnlySeparate.obsoleteSlots) == Set([.combined, .exams]))

        // 3. URL 往返与 Diff 引擎
        for event in combinedEvents {
            let url = event.syncURL
            precondition(CalendarSchedulePlanner.syncKey(from: url) == event.syncKey)
        }

        let existingExact = combinedEvents.enumerated().map { idx, item in
            ExistingCalendarEvent(
                identifier: "ev-\(idx)",
                syncKey: item.syncKey,
                title: item.title,
                location: item.location,
                notes: item.notes,
                startDate: item.startDate,
                endDate: item.isAllDay ? makeDate(2026, 12, 24, 23, 59) : item.endDate,
                isAllDay: item.isAllDay
            )
        }
        let noOpDiff = CalendarSchedulePlanner.diff(existing: existingExact, planned: combinedEvents)
        precondition(!noOpDiff.hasChanges)
        precondition(noOpDiff.unchangedCount == combinedEvents.count)

        // 模拟：修改一条教室、删除一条、多出一条重复脏数据、以及一条被服务器剥离 URL 的事件
        var mutatedExisting = existingExact
        mutatedExisting[0].location = "旧教室"
        let removedEvent = mutatedExisting.removeLast()
        // 添加一条重复 syncKey 的冗余事件
        var dup = mutatedExisting[1]
        dup.identifier = "ev-dup"
        mutatedExisting.append(dup)
        // 添加一条已过期/不在新计划里的旧事件
        mutatedExisting.append(ExistingCalendarEvent(
            identifier: "ev-stale",
            syncKey: "deadbeef00000000",
            title: "已退选课程",
            location: nil,
            notes: "",
            startDate: makeDate(2026, 9, 10, 8, 20),
            endDate: makeDate(2026, 9, 10, 10, 0),
            isAllDay: false
        ))
        // 剥离其中一条的 syncKey，验证兜底匹配能复用并补回 URL 而不重复创建
        mutatedExisting[2].syncKey = nil

        let diff = CalendarSchedulePlanner.diff(existing: mutatedExisting, planned: combinedEvents)
        precondition(diff.creates.count == 1)
        precondition(diff.creates[0].syncKey == removedEvent.syncKey)
        precondition(diff.updates.count == 2) // 教室变更 + 剥离 syncKey 补写 URL
        precondition(Set(diff.deletes) == Set(["ev-dup", "ev-stale"]))

        // 4. 查询窗口分段不超过 3 年（远低于 EventKit 4 年上限）
        let farFutureEvent = PlannedCalendarEvent(
            syncKey: "far",
            category: .exam,
            title: "未来考试",
            location: nil,
            notes: "",
            startDate: makeDate(2032, 6, 1, 9, 0),
            endDate: makeDate(2032, 6, 1, 11, 0),
            isAllDay: false
        )
        let windows = CalendarSchedulePlanner.queryWindows(for: [farFutureEvent], now: makeDate(2026, 11, 30))
        precondition(windows.count >= 2)
        for window in windows {
            precondition(window.end > window.start)
            precondition(window.end.timeIntervalSince(window.start) <= 3.1 * 365 * 86400)
        }
        precondition(windows.first!.start <= makeDate(2025, 11, 30))
        precondition(windows.last!.end >= makeDate(2032, 6, 1, 11, 0))

        // 5. 日历仅同步日程与自定义考试；所有待办（作业 / 线上考试 / 线上学习）不写入日历，改写系统提醒事项
        let scheduleInputs: [CalendarScheduleInput] = [
            CalendarScheduleInput(
                id: "ev-1",
                kind: .event,
                title: "项目评审",
                startDate: makeDate(2026, 12, 15, 14, 0),
                endDate: makeDate(2026, 12, 15, 15, 30),
                location: "教2-102"
            ),
            CalendarScheduleInput(
                id: "hw-1",
                kind: .homework,
                title: "算法作业",
                courseName: "算法设计与分析",
                deadline: makeDate(2026, 12, 16, 23, 59),
                location: "学习通",
                displayTypeLabel: "作业"
            ),
            CalendarScheduleInput(
                id: "hw-done",
                kind: .homework,
                title: "已完成作业",
                deadline: makeDate(2026, 12, 16, 20, 0),
                isCompleted: true,
                completedAt: makeDate(2026, 12, 16, 18, 0),
                displayTypeLabel: "作业"
            ),
            CalendarScheduleInput(
                id: "oex-1",
                kind: .onlineExam,
                title: "形势与政策机考",
                courseName: "形势与政策",
                deadline: makeDate(2026, 12, 17, 22, 0),
                location: "学习通",
                durationMinutes: 60,
                displayTypeLabel: "线上考"
            ),
            CalendarScheduleInput(
                id: "study-1",
                kind: .onlineStudy,
                title: "操作系统 任务点",
                courseName: "操作系统",
                location: "学习通",
                remainingTaskCount: 5,
                displayTypeLabel: "线上课"
            ),
            CalendarScheduleInput(
                id: "cex-1",
                kind: .customExam,
                title: "大学英语六级",
                startDate: makeDate(2026, 12, 19, 15, 0),
                endDate: makeDate(2026, 12, 19, 17, 25),
                location: "教3-201",
                seat: "18"
            )
        ]

        let separateWithSchedule = CalendarSchedulePlanner.makePlan(
            occurrences: occurrences,
            weekOneMonday: weekOneMonday,
            exams: exams,
            scheduleInputs: scheduleInputs,
            layout: .separate,
            includeCourses: true,
            includeExams: true,
            includeScheduleItems: true,
            includeOnlineExams: true,
            manageScheduleSlot: true
        )
        precondition(separateWithSchedule.activeBuckets.map(\.slot) == [.courses, .exams, .schedule])
        precondition(separateWithSchedule.activeBuckets[1].events.count == 4) // 3 official + 1 customExam (onlineExam excluded)
        let scheduleBucketEvents = separateWithSchedule.activeBuckets[2].events
        precondition(scheduleBucketEvents.count == 1) // 仅保留 ev-1，待办不写日历
        precondition(scheduleBucketEvents[0].title == "项目评审" && scheduleBucketEvents[0].location == "教2-102")

        // 6. 系统提醒事项（ReminderSyncPlanner）规划与增量 Diff
        let plannedReminders = ReminderSyncPlanner.planReminders(inputs: scheduleInputs)
        precondition(plannedReminders.count == 4) // hw-1, oex-1, study-1, hw-done（排除 ev-1 与 cex-1）

        let hwPlanned = plannedReminders.first(where: { $0.title == "算法作业" })!
        precondition(hwPlanned.dueDate == makeDate(2026, 12, 16, 23, 59))
        precondition(!hwPlanned.isCompleted)
        precondition(hwPlanned.notes.contains("类型：作业") && hwPlanned.notes.contains("课程：算法设计与分析"))
        precondition(ReminderSyncPlanner.syncKey(from: hwPlanned.syncURL) == hwPlanned.syncKey)

        let studyPlanned = plannedReminders.first(where: { $0.title == "操作系统 任务点" })!
        precondition(studyPlanned.dueDate == nil)
        precondition(studyPlanned.notes.contains("剩余 5 个任务点"))

        let examPlanned = plannedReminders.first(where: { $0.title == "形势与政策机考" })!
        precondition(examPlanned.priority == 1)
        precondition(examPlanned.notes.contains("限时 60 分钟"))

        let donePlanned = plannedReminders.first(where: { $0.title == "已完成作业" })!
        precondition(donePlanned.isCompleted == true)
        precondition(donePlanned.completionDate == makeDate(2026, 12, 16, 18, 0))

        let existingReminders: [ExistingReminder] = [
            ExistingReminder(
                identifier: "rem-hw-1",
                syncKey: hwPlanned.syncKey,
                title: hwPlanned.title,
                notes: hwPlanned.notes,
                dueDate: hwPlanned.dueDate,
                isCompleted: false,
                priority: 0
            ),
            ExistingReminder(
                identifier: "rem-oex-1",
                syncKey: examPlanned.syncKey,
                title: examPlanned.title,
                notes: "旧备注",
                dueDate: examPlanned.dueDate,
                isCompleted: false,
                priority: 0
            ),
            ExistingReminder(
                identifier: "rem-stale",
                syncKey: "obsolete-key",
                title: "已删除待办",
                notes: "",
                dueDate: nil,
                isCompleted: false,
                priority: 0
            )
        ]

        let reminderDiff = ReminderSyncPlanner.diff(existing: existingReminders, planned: plannedReminders)
        precondition(reminderDiff.unchangedCount == 1)
        precondition(reminderDiff.updates.count == 1 && reminderDiff.updates[0].identifier == "rem-oex-1")
        precondition(reminderDiff.creates.count == 2)
        precondition(reminderDiff.deletes == ["rem-stale"])

        print("CalendarSyncTests passed")
    }
}
