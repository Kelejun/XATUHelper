import Foundation

@main
struct ScheduleTests {
    static func main() {
        let calendar = ExamRecord.campusCalendar
        func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(
                timeZone: calendar.timeZone,
                year: year, month: month, day: day, hour: hour, minute: minute
            ))!
        }

        // 1. Codable 与二期预留字段往返
        let deadlineDate = makeDate(2026, 12, 16, 23, 59)
        let studyItem = ScheduleItem(
            id: "cx-study-1",
            kind: .onlineStudy,
            title: "第 4 章视频学习",
            courseName: "形势与政策",
            deadline: deadlineDate,
            remainingTaskCount: 7,
            manualCompleted: true,
            source: .chaoxing,
            externalID: "mooc-99182",
            sourceURL: "https://mooc1.chaoxing.com/course/1"
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try! encoder.encode(studyItem)
        let decoded = try! decoder.decode(ScheduleItem.self, from: data)
        precondition(decoded.source == .chaoxing)
        precondition(decoded.externalID == "mooc-99182")
        precondition(decoded.remainingTaskCount == 7)
        precondition(decoded.remainingTaskLabel == "剩余 7 个任务点")
        precondition(decoded.manualCompleted == true)
        precondition(decoded.sourceURL == "https://mooc1.chaoxing.com/course/1")

        // 2. ScheduleStore 增/改/删/勾选完成与多账号隔离
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xatune-schedule-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = ScheduleStore(fileURL: tempDir.appendingPathComponent("schedule-items.json"))

        let hw = ScheduleItem(
            id: "hw-1",
            kind: .homework,
            title: "高数习题",
            courseName: "高等数学",
            deadline: makeDate(2026, 12, 15, 22, 0)
        )
        let otherAccountItem = ScheduleItem(
            id: "ev-other",
            kind: .event,
            title: "研究生组会",
            startDate: makeDate(2026, 12, 15, 15, 0),
            endDate: makeDate(2026, 12, 15, 16, 30)
        )
        let savedA = store.upsert(hw, account: "2024001")
        precondition(savedA.count == 1)
        _ = store.upsert(otherAccountItem, account: "2024002")
        precondition(store.items(account: "2024001").count == 1)
        precondition(store.items(account: "2024002").count == 1)

        let toggled = store.toggleCompleted(id: "hw-1", account: "2024001", at: makeDate(2026, 12, 14, 19, 0))
        precondition(toggled.first?.isCompleted == true)
        precondition(toggled.first?.manualCompleted == true)

        let afterDelete = store.delete(id: "hw-1", account: "2024001")
        precondition(afterDelete.isEmpty)
        precondition(store.items(account: "2024002").count == 1)

        // 3. DaySchedule 聚合：课程 + 远程隐藏 + 非本周过滤 + 教务考试 + 自定义考试 + 全天/时段日程 + 当天 DDL
        let monday = makeDate(2026, 12, 14, 0, 0)
        let targetTuesday = makeDate(2026, 12, 15, 0, 0) // 第 1 周周二
        let occurrences = [
            CourseOccurrence(id: "c1", courseKey: "K1", name: "数据结构", teacher: "陈老师", room: "教2-201", day: 2, period: 1, weeks: [1], isRemote: false, isPlaceholder: false),
            CourseOccurrence(id: "c2", courseKey: "K1", name: "数据结构", teacher: "陈老师", room: "教2-201", day: 2, period: 2, weeks: [1], isRemote: false, isPlaceholder: false),
            CourseOccurrence(id: "c3", courseKey: "K2", name: "线上选修", teacher: "李老师", room: "学习通", day: 2, period: 3, weeks: [1], isRemote: true, isPlaceholder: false),
            CourseOccurrence(id: "c4", courseKey: "K3", name: "单周实验", teacher: "王老师", room: "实101", day: 2, period: 5, weeks: [2], isRemote: false, isPlaceholder: false)
        ]
        let officialExam = ExamRecord(
            id: "off-1", course: "计算机网络", code: "CN101", name: "期末考试",
            time: "2026-12-15 14:00-16:00", room: "教3-102", seat: "18", note: ""
        )
        let cetExam = ScheduleItem(
            id: "cet-1", kind: .customExam, title: "大学英语六级",
            startDate: makeDate(2026, 12, 15, 19, 0),
            endDate: makeDate(2026, 12, 15, 21, 10),
            location: "教1-305", seat: "07"
        )
        let allDayEvent = ScheduleItem(
            id: "ev-all", kind: .event, title: "校园开放日",
            startDate: targetTuesday, endDate: targetTuesday, isAllDay: true
        )
        let timedEvent = ScheduleItem(
            id: "ev-timed", kind: .event, title: "班会",
            startDate: makeDate(2026, 12, 15, 12, 30),
            endDate: makeDate(2026, 12, 15, 13, 15),
            location: "工2-101"
        )
        let todayDDL = ScheduleItem(
            id: "ddl-tue", kind: .homework, title: "实验报告",
            courseName: "数据结构", deadline: makeDate(2026, 12, 15, 23, 59)
        )
        let middayDDL = ScheduleItem(
            id: "ddl-midday", kind: .homework, title: "课堂小测",
            courseName: "数据结构", deadline: makeDate(2026, 12, 15, 11, 0)
        )

        let day = ScheduleAggregator.daySchedule(
            for: targetTuesday,
            occurrences: occurrences,
            weekOneMonday: monday,
            periodSchedule: .xatuDefault,
            hideRemoteCourses: true,
            officialExams: [officialExam],
            items: [cetExam, allDayEvent, timedEvent, todayDDL, middayDDL],
            calendar: calendar
        )
        precondition(day.pinnedItems.map(\.id) == ["ev-all"])
        precondition(day.timelineEntries.count == 6)
        // 时间顺序应为：08:20 数据结构(1-2节) -> 11:00 课堂小测(DDL) -> 12:30 班会 -> 14:00 计算机网络考试 -> 19:00 六级 -> 23:59 实验报告(DDL)
        if case .course(let block, _, _) = day.timelineEntries[0] {
            precondition(block.name == "数据结构" && block.startPeriod == 1 && block.endPeriod == 2)
        } else { preconditionFailure("first entry should be course") }
        if case .item(let item1) = day.timelineEntries[1] {
            precondition(item1.id == "ddl-midday")
        } else { preconditionFailure("second entry should be midday DDL") }
        if case .item(let item2) = day.timelineEntries[2] {
            precondition(item2.id == "ev-timed")
        } else { preconditionFailure("third entry should be timed event") }
        if case .officialExam(let ex, _, _) = day.timelineEntries[3] {
            precondition(ex.id == "off-1")
        } else { preconditionFailure("fourth entry should be official exam") }
        if case .item(let item4) = day.timelineEntries[4] {
            precondition(item4.id == "cet-1")
        } else { preconditionFailure("fifth entry should be custom exam") }
        if case .item(let item5) = day.timelineEntries[5] {
            precondition(item5.id == "ddl-tue")
        } else { preconditionFailure("sixth entry should be evening DDL") }

        // 4. deadlineBuckets 分桶与过滤
        let now = makeDate(2026, 12, 14, 18, 0)
        let overdueHW = ScheduleItem(id: "d-over", kind: .homework, title: "逾期", deadline: makeDate(2026, 12, 14, 12, 0))
        let todayHW = ScheduleItem(id: "d-today", kind: .homework, title: "今晚", deadline: makeDate(2026, 12, 14, 23, 0))
        let day3Exam = ScheduleItem(id: "d-3", kind: .onlineExam, title: "线上测验", deadline: makeDate(2026, 12, 16, 20, 0))
        let day6Study = ScheduleItem(id: "d-6", kind: .onlineStudy, title: "网课", deadline: makeDate(2026, 12, 20, 20, 0), remainingTaskCount: 5)
        let day10HW = ScheduleItem(id: "d-10", kind: .homework, title: "更晚", deadline: makeDate(2026, 12, 26, 20, 0))
        let doneHW = ScheduleItem(id: "d-done", kind: .homework, title: "已完成", deadline: makeDate(2026, 12, 14, 21, 0), isCompleted: true)

        let buckets = ScheduleAggregator.deadlineBuckets(
            from: [overdueHW, todayHW, day3Exam, day6Study, day10HW, doneHW, allDayEvent],
            now: now,
            calendar: calendar
        )
        precondition(buckets.map(\.urgency) == [.overdue, .today, .withinThreeDays, .withinSevenDays, .later])
        precondition(buckets.flatMap(\.items).allSatisfy { $0.id != "d-done" && $0.id != "ev-all" })

        let filteredStudy = ScheduleAggregator.deadlineBuckets(
            from: [overdueHW, todayHW, day3Exam, day6Study],
            filter: .onlineStudy,
            now: now,
            calendar: calendar
        )
        precondition(filteredStudy.count == 1 && filteredStudy[0].items.map(\.id) == ["d-6"])

        // 5. mergedExamItems 与 nextUpcomingExam（默认排除线上考试，开启开关后纳入并排除已完成项）
        let earlyOnlineExam = ScheduleItem(
            id: "on-early", kind: .onlineExam, title: "马原线上测试",
            deadline: makeDate(2026, 12, 14, 21, 0), location: "学习通"
        )
        let nextDefault = ScheduleAggregator.nextUpcomingExam(
            officialExams: [officialExam],
            scheduleItems: [earlyOnlineExam, cetExam],
            now: now,
            calendar: calendar
        )
        precondition(nextDefault?.exam.id == "off-1")

        let next1 = ScheduleAggregator.nextUpcomingExam(
            officialExams: [officialExam],
            scheduleItems: [earlyOnlineExam, cetExam],
            includeOnlineExams: true,
            now: now,
            calendar: calendar
        )
        precondition(next1?.scheduleItem?.id == "on-early")

        var completedOnline = earlyOnlineExam
        completedOnline.isCompleted = true
        let next2 = ScheduleAggregator.nextUpcomingExam(
            officialExams: [officialExam],
            scheduleItems: [completedOnline, cetExam],
            includeOnlineExams: true,
            now: now,
            calendar: calendar
        )
        precondition(next2?.exam.id == "off-1")

        // 6. 旧版 JSON（不含 manualDeadline）向前兼容解码与往返
        let legacyJSON = """
        {
          "id": "legacy-hw-1",
          "kind": "homework",
          "title": "旧版作业",
          "courseName": "高等数学",
          "isAllDay": false,
          "location": "学习通",
          "seat": "",
          "note": "",
          "isCompleted": false,
          "manualCompleted": false,
          "source": "chaoxing"
        }
        """
        let legacyDecoded = try! decoder.decode(ScheduleItem.self, from: Data(legacyJSON.utf8))
        precondition(legacyDecoded.id == "legacy-hw-1")
        precondition(legacyDecoded.manualDeadline == false)

        var manualDDLItem = legacyDecoded
        manualDDLItem.manualDeadline = true
        manualDDLItem.deadline = deadlineDate
        let roundTripData = try! encoder.encode(manualDDLItem)
        let roundTripItem = try! decoder.decode(ScheduleItem.self, from: roundTripData)
        precondition(roundTripItem.manualDeadline == true)
        precondition(roundTripItem.deadline == deadlineDate)

        // 7. hasActivity 与 ScheduleActivityIndex 一致性
        let activityIndex = ScheduleActivityIndex(
            occurrences: occurrences,
            hideRemoteCourses: true,
            officialExams: [officialExam],
            calendar: calendar
        )
        let itemsForActivity = [cetExam, allDayEvent, timedEvent, todayDDL]
        for dayShift in -2...5 {
            let probeDay = calendar.date(byAdding: .day, value: dayShift, to: monday)!
            let dayResult = ScheduleAggregator.daySchedule(
                for: probeDay,
                occurrences: occurrences,
                weekOneMonday: monday,
                periodSchedule: .xatuDefault,
                hideRemoteCourses: true,
                officialExams: [officialExam],
                items: itemsForActivity,
                calendar: calendar
            )
            let shortCircuit = ScheduleAggregator.hasActivity(
                on: probeDay,
                occurrences: occurrences,
                weekOneMonday: monday,
                periodSchedule: .xatuDefault,
                hideRemoteCourses: true,
                officialExams: [officialExam],
                items: itemsForActivity,
                calendar: calendar
            )
            let indexed = activityIndex.hasActivity(
                on: probeDay,
                weekOneMonday: monday,
                items: itemsForActivity,
                calendar: calendar
            )
            precondition(shortCircuit == !dayResult.isEmpty)
            precondition(indexed == !dayResult.isEmpty)
        }

        // 8. ScheduleCourseMatcher 匹配排序
        let candidates = ["大学英语", "数据结构与算法", "信号与系统(2026秋)", "数据结构", "离散数学"]
        let exactFirst = ScheduleCourseMatcher.ranked(candidates: candidates, courseName: "数据结构")
        precondition(exactFirst.first == "数据结构")
        precondition(exactFirst[1] == "数据结构与算法")

        let containsFirst = ScheduleCourseMatcher.ranked(candidates: candidates, courseName: "信号与系统")
        precondition(containsFirst.first == "信号与系统(2026秋)")

        let titleAssisted = ScheduleCourseMatcher.ranked(candidates: candidates, courseName: "", title: "离散数学第三章作业")
        precondition(titleAssisted.first == "离散数学")

        // 9. ScheduleDataIndex 与 ScheduleAggregator.daySchedule / hasActivity 强一致性
        let multiDayAllDay = ScheduleItem(
            id: "ev-multi-allday",
            kind: .event,
            title: "校运会",
            startDate: makeDate(2026, 12, 16, 0, 0),
            endDate: makeDate(2026, 12, 18, 0, 0),
            isAllDay: true
        )
        let sameDayOnlineExam = ScheduleItem(
            id: "on-same-day",
            kind: .onlineExam,
            title: "数据库随堂测",
            startDate: makeDate(2026, 12, 17, 10, 0),
            deadline: makeDate(2026, 12, 17, 11, 30)
        )
        let crossDayOnlineExam = ScheduleItem(
            id: "on-cross-day",
            kind: .onlineExam,
            title: "跨天线上期末",
            startDate: makeDate(2026, 12, 18, 9, 0),
            deadline: makeDate(2026, 12, 19, 21, 0)
        )
        let comprehensiveItems = [
            cetExam, allDayEvent, timedEvent, todayDDL, middayDDL,
            multiDayAllDay, sameDayOnlineExam, crossDayOnlineExam
        ]
        let dataIndex = ScheduleDataIndex(
            occurrences: occurrences,
            weekOneMonday: monday,
            periodSchedule: .xatuDefault,
            hideRemoteCourses: true,
            officialExams: [officialExam],
            items: comprehensiveItems,
            calendar: calendar
        )
        for dayShift in -3...12 {
            let probeDay = calendar.date(byAdding: .day, value: dayShift, to: monday)!
            let expected = ScheduleAggregator.daySchedule(
                for: probeDay,
                occurrences: occurrences,
                weekOneMonday: monday,
                periodSchedule: .xatuDefault,
                hideRemoteCourses: true,
                officialExams: [officialExam],
                items: comprehensiveItems,
                calendar: calendar
            )
            let actual = dataIndex.daySchedule(for: probeDay, calendar: calendar)
            precondition(actual == expected, "ScheduleDataIndex mismatch on dayShift \(dayShift)")
            precondition(dataIndex.hasActivity(on: probeDay, calendar: calendar) == !expected.isEmpty)
        }

        // 10. activeDays 仅包含有日程的日子 + 跨天线上考试开放日/截止日按时间入列
        let expectedActiveDays = [
            makeDate(2026, 12, 15, 0, 0), // 课程 + 日程 + 考试 + DDL
            makeDate(2026, 12, 16, 0, 0), // multiDayAllDay 第 1 天
            makeDate(2026, 12, 17, 0, 0), // multiDayAllDay 第 2 天 + sameDayOnlineExam
            makeDate(2026, 12, 18, 0, 0), // multiDayAllDay 第 3 天 + crossDayOnlineExam 开放日
            makeDate(2026, 12, 19, 0, 0), // crossDayOnlineExam 截止日
            makeDate(2026, 12, 22, 0, 0)  // 第 2 周周二单周实验
        ]
        precondition(dataIndex.activeDays == expectedActiveDays)
        precondition(dataIndex.exactRowIndex(for: makeDate(2026, 12, 14, 0, 0), calendar: calendar) == nil)
        precondition(dataIndex.exactRowIndex(for: makeDate(2026, 12, 18, 0, 0), calendar: calendar) == 3)
        precondition(dataIndex.targetRowIndex(for: makeDate(2026, 12, 14, 0, 0), calendar: calendar) == 0)
        precondition(dataIndex.targetRowIndex(for: makeDate(2026, 12, 20, 0, 0), calendar: calendar) == 5)
        precondition(dataIndex.targetRowIndex(for: makeDate(2026, 12, 30, 0, 0), calendar: calendar) == 5)

        let openDay = dataIndex.daySchedule(for: makeDate(2026, 12, 18, 0, 0), calendar: calendar)
        precondition(openDay.timelineEntries.contains { entry in
            if case .item(let item) = entry { return item.id == "on-cross-day" }
            return false
        })
        let openMoment = crossDayOnlineExam.timelineMoment(on: makeDate(2026, 12, 18, 0, 0), in: calendar)
        precondition(openMoment?.secondaryLabel == "开放")
        let ddlMoment = crossDayOnlineExam.timelineMoment(on: makeDate(2026, 12, 19, 0, 0), in: calendar)
        precondition(ddlMoment?.secondaryLabel == "截止")

        // 11. 预设截止时间包含「本周日」且准确指向本周日 23:59
        let mondayNow = makeDate(2026, 12, 14, 10, 0) // 周一
        let mondayPresets = ScheduleAggregator.deadlinePresets(now: mondayNow, in: calendar)
        precondition(mondayPresets.map(\.title) == ["今晚 23:59", "明晚 23:59", "3天后", "本周日", "下周"])
        let sundayPreset = mondayPresets.first { $0.title == "本周日" }
        precondition(sundayPreset?.date == makeDate(2026, 12, 20, 23, 59))

        let saturdayNow = makeDate(2026, 12, 19, 15, 0) // 周六
        let saturdayPresets = ScheduleAggregator.deadlinePresets(now: saturdayNow, in: calendar)
        precondition(saturdayPresets.first { $0.title == "本周日" }?.date == makeDate(2026, 12, 20, 23, 59))

        // 12. 二期本地通知排期：未完成 DDL、全天/时段日程、过滤已完成项
        let ddlFuture = ScheduleItem(
            id: "notify-ddl-1",
            kind: .homework,
            title: "操作系统实验",
            courseName: "操作系统",
            deadline: makeDate(2026, 12, 15, 23, 59),
            location: "学习通"
        )
        let ddlCompleted = ScheduleItem(
            id: "notify-ddl-done",
            kind: .homework,
            title: "已完成作业",
            deadline: makeDate(2026, 12, 15, 20, 0),
            isCompleted: true
        )
        let eventTimed = ScheduleItem(
            id: "notify-ev-1",
            kind: .event,
            title: "组会",
            startDate: makeDate(2026, 12, 15, 14, 0),
            endDate: makeDate(2026, 12, 15, 15, 0),
            location: "工科楼"
        )
        let eventAllDay = ScheduleItem(
            id: "notify-ev-2",
            kind: .event,
            title: "校庆日",
            startDate: makeDate(2026, 12, 16, 0, 0),
            isAllDay: true
        )
        let reminders = ScheduleNotificationPlanner.planScheduleReminders(
            items: [ddlFuture, ddlCompleted, eventTimed, eventAllDay],
            includeDDLs: true,
            ddlLeadMinutes: 120,
            includeDDLMorning: true,
            ddlMorningMinutes: 9 * 60,
            includeEvents: true,
            eventLeadMinutes: 15,
            now: mondayNow,
            calendar: calendar
        )
        precondition(reminders.contains { $0.id == "ddl-notify-ddl-1-lead" && $0.fireDate == makeDate(2026, 12, 15, 21, 59) })
        precondition(reminders.contains { $0.id == "ddl-notify-ddl-1-morning" && $0.fireDate == makeDate(2026, 12, 15, 9, 0) })
        precondition(!reminders.contains { $0.id.contains("notify-ddl-done") })
        precondition(reminders.contains { $0.id == "event-notify-ev-1-lead" && $0.fireDate == makeDate(2026, 12, 15, 13, 45) })
        precondition(reminders.contains { $0.id == "event-notify-ev-2-allday" && $0.fireDate == makeDate(2026, 12, 16, 8, 30) })

        // 13. 二期小组件 DDL 快照与时间线日期刷新
        let rawWidget = WidgetSnapshot(
            generatedAt: mondayNow,
            week: 15,
            weekday: 1,
            courses: [],
            upcomingDeadlines: [
                WidgetSnapshot.Deadline(
                    id: "w-1",
                    title: "作业1",
                    courseName: "高数",
                    kindLabel: "作业",
                    deadline: makeDate(2026, 12, 14, 18, 0),
                    isOverdue: false
                ),
                WidgetSnapshot.Deadline(
                    id: "w-2",
                    title: "作业2",
                    courseName: "英语",
                    kindLabel: "作业",
                    deadline: makeDate(2026, 12, 15, 18, 0),
                    isOverdue: false
                )
            ],
            loggedIn: true
        )
        let resolvedWidget = rawWidget.resolved(at: makeDate(2026, 12, 14, 20, 0))
        precondition(resolvedWidget.upcomingDeadlines?.first?.isOverdue == true)
        precondition(resolvedWidget.upcomingDeadlines?.last?.isOverdue == false)
        let ddlDates = rawWidget.deadlineTimelineDates(after: mondayNow, days: 3)
        precondition(ddlDates.contains(makeDate(2026, 12, 14, 18, 0)))
        precondition(ddlDates.contains(makeDate(2026, 12, 15, 18, 0)))

        print("ScheduleTests passed")
    }
}
