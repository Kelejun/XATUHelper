import Foundation

@main
struct StandaloneModeTests {
    static func main() {
        testPeriodScheduleConfigBasics()
        testPeriodScheduleDynamicSwitching()
        testStandaloneWorkspaceLifecycle()
        print("StandaloneModeTests passed")
    }

    private static func testPeriodScheduleConfigBasics() {
        let xatu = PeriodScheduleConfig.xatuDefault
        precondition(xatu.periodCount == 12)
        precondition(xatu.allowsJiaoSanEarly == true)
        precondition(xatu.hasValidRanges)

        let standalone = PeriodScheduleConfig.standaloneDefault
        precondition(standalone.periodCount == 12)
        precondition(standalone.allowsJiaoSanEarly == false)
        precondition(standalone.hasValidRanges)

        let shrunk = standalone.resized(to: 4)
        precondition(shrunk.periodCount == PeriodScheduleConfig.minPeriodCount)
        precondition(shrunk.slots.map(\.period) == Array(1...6))

        let expanded = standalone.resized(to: 20)
        precondition(expanded.periodCount == PeriodScheduleConfig.maxPeriodCount)
        precondition(expanded.slots.map(\.period) == Array(1...16))
        precondition(expanded.hasValidRanges)
        precondition(expanded.slots[12].start == "22:40")
        precondition(expanded.slots[12].end == "23:25")

        let generated = PeriodScheduleConfig.generated(
            count: 14,
            firstStartMinutes: 8 * 60,
            classDuration: 45,
            breakDuration: 10,
            lunchAfter: 4,
            lunchStartMinutes: 14 * 60,
            eveningAfter: 8,
            eveningStartMinutes: 19 * 60,
            allowsJiaoSanEarly: false
        )
        precondition(generated.periodCount == 14)
        precondition(generated.allowsJiaoSanEarly == false)
        precondition(generated.hasValidRanges)
        precondition(generated.slots[0].start == "08:00" && generated.slots[0].end == "08:45")
        precondition(generated.slots[4].start == "14:00" && generated.slots[4].end == "14:45")
        precondition(generated.slots[8].start == "19:00" && generated.slots[8].end == "19:45")

        let unordered = PeriodScheduleConfig(
            slots: [
                PeriodSlot(period: 9, start: "10:00", end: "10:45"),
                PeriodSlot(period: 2, start: "08:00", end: "08:45")
            ],
            allowsJiaoSanEarly: false
        ).normalized()
        precondition(unordered.periodCount == 6)
        precondition(unordered.slots[0].start == "08:00")
        precondition(unordered.slots[1].start == "10:00")

        let invalid = PeriodScheduleConfig(
            slots: [
                PeriodSlot(period: 1, start: "09:00", end: "08:30"),
                PeriodSlot(period: 2, start: "09:10", end: "09:55"),
                PeriodSlot(period: 3, start: "10:00", end: "10:45"),
                PeriodSlot(period: 4, start: "10:55", end: "11:40"),
                PeriodSlot(period: 5, start: "14:00", end: "14:45"),
                PeriodSlot(period: 6, start: "14:55", end: "15:40")
            ],
            allowsJiaoSanEarly: false
        )
        precondition(!invalid.hasValidRanges)
    }

    private static func testPeriodScheduleDynamicSwitching() {
        defer { PeriodSchedule.current = .xatuDefault }

        let jiaoSanBlock = CourseBlock(
            id: "js-34",
            courseKey: "MATH",
            name: "高等数学",
            teacher: "张老师",
            room: "教3-109",
            day: 1,
            startPeriod: 3,
            endPeriod: 4,
            weeks: [1],
            isRemote: false,
            isPlaceholder: false
        )

        PeriodSchedule.current = .xatuDefault
        precondition(PeriodSchedule.isJiaoSanEarly(jiaoSanBlock) == true)
        precondition(PeriodSchedule.axisStartTime(3) == "10:10/10:20")
        precondition(PeriodSchedule.startTime(for: jiaoSanBlock) == "10:10")
        precondition(PeriodSchedule.endTime(for: jiaoSanBlock) == "11:40")

        let custom = PeriodScheduleConfig.generated(
            count: 14,
            firstStartMinutes: 8 * 60,
            classDuration: 40,
            breakDuration: 10,
            lunchAfter: 4,
            lunchStartMinutes: 13 * 60 + 30,
            eveningAfter: 8,
            eveningStartMinutes: 18 * 60 + 30,
            allowsJiaoSanEarly: false
        )
        PeriodSchedule.current = custom

        precondition(PeriodSchedule.periodCount == 14)
        precondition(PeriodSchedule.isJiaoSanEarly(jiaoSanBlock) == false)
        precondition(PeriodSchedule.axisStartTime(3) == custom.slots[2].start)
        precondition(PeriodSchedule.startTime(for: jiaoSanBlock) == custom.slots[2].start)
        precondition(PeriodSchedule.endTime(for: jiaoSanBlock) == custom.slots[3].end)
        precondition(PeriodSchedule.startMinutes(14) == PeriodSchedule.minutes(custom.slots[13].start))

        let calendar = ExamRecord.campusCalendar
        let monday = calendar.date(from: DateComponents(
            timeZone: calendar.timeZone, year: 2026, month: 9, day: 7
        ))!
        let occurrences: [CourseOccurrence] = [
            CourseOccurrence(
                id: "c1", courseKey: "MATH", name: "高等数学", teacher: "张老师",
                room: "教3-109", day: 1, period: 3, weeks: [1], isRemote: false, isPlaceholder: false
            ),
            CourseOccurrence(
                id: "c2", courseKey: "MATH", name: "高等数学", teacher: "张老师",
                room: "教3-109", day: 1, period: 4, weeks: [1], isRemote: false, isPlaceholder: false
            ),
            CourseOccurrence(
                id: "c3", courseKey: "ENG", name: "选修课", teacher: "李老师",
                room: "A101", day: 1, period: 13, weeks: [1], isRemote: false, isPlaceholder: false
            )
        ]

        let plan = CalendarSchedulePlanner.makePlan(
            occurrences: occurrences,
            weekOneMonday: monday,
            exams: [],
            layout: .combined,
            includeCourses: true,
            includeExams: false
        )
        let events = plan.activeBuckets.first?.events ?? []
        precondition(events.count == 2)
        let mathStart = calendar.date(byAdding: .minute, value: PeriodSchedule.minutes(custom.slots[2].start), to: monday)!
        let mathEnd = calendar.date(byAdding: .minute, value: PeriodSchedule.minutes(custom.slots[3].end), to: monday)!
        precondition(events[0].startDate == mathStart && events[0].endDate == mathEnd)

        let lateStart = calendar.date(byAdding: .minute, value: PeriodSchedule.minutes(custom.slots[12].start), to: monday)!
        let lateEnd = calendar.date(byAdding: .minute, value: PeriodSchedule.minutes(custom.slots[12].end), to: monday)!
        precondition(events[1].startDate == lateStart && events[1].endDate == lateEnd)

        let shortcutInput = ShortcutScheduleInput(occurrences: occurrences, weekOneMonday: monday, exams: [])
        let courses = ShortcutDataReader.courses(on: monday, in: shortcutInput, at: monday)
        precondition(courses.count == 2)
        precondition(courses[0].startTime == mathStart)
        precondition(courses[1].startTime == lateStart)
    }

    private static func testStandaloneWorkspaceLifecycle() {
        let calendar = Calendar(identifier: .gregorian)
        let sep9 = calendar.date(from: DateComponents(year: 2026, month: 9, day: 9))!
        var workspace = StandaloneWorkspace.initial(now: sep9)

        precondition(workspace.semesters.count == 1)
        precondition(workspace.selectedSemesterID == workspace.semesters[0].id)
        precondition(workspace.periodSchedule.allowsJiaoSanEarly == false)
        precondition(calendar.component(.weekday, from: workspace.selectedSemester.weekOneMonday) == 2)

        // 不允许删除最后一个学期
        let firstID = workspace.semesters[0].id
        precondition(workspace.deleteSemester(id: firstID) == false)

        // 添加第二个学期并自动选中
        let mar4 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 4))!
        let second = workspace.addSemester(name: "2026-2027学年 第2学期", weekOneMonday: mar4, select: true)
        precondition(workspace.semesters.count == 2)
        precondition(workspace.selectedSemesterID == second.id)
        precondition(calendar.component(.weekday, from: second.weekOneMonday) == 2)

        // 更新名称与周一对齐
        let mar5 = calendar.date(from: DateComponents(year: 2027, month: 3, day: 5))!
        workspace.updateSemester(id: second.id, name: "春季学期", weekOneMonday: mar5)
        precondition(workspace.selectedSemester.name == "春季学期")
        precondition(workspace.selectedSemester.weekOneMonday == StandaloneWorkspace.mondayOfWeek(containing: mar5))

        // 删除当前选中的第二个学期后，回退到第一个学期
        precondition(workspace.deleteSemester(id: second.id) == true)
        precondition(workspace.semesters.count == 1)
        precondition(workspace.selectedSemesterID == firstID)

        // 模拟导入（新建与覆盖，且课表最大节次超过 12 时自动扩容作息）
        let importedCourse = CourseOccurrence(
            id: "imp-1", courseKey: "CS1", name: "软件工程", teacher: "赵老师",
            room: "B201", day: 2, period: 14, weeks: [1, 2, 3], isRemote: false, isPlaceholder: false
        )
        let newTermID = workspace.applyImport(
            schoolName: "示例大学",
            semesterName: "秋季导入学期",
            mode: .newSemester,
            weekOneMonday: sep9,
            occurrences: [importedCourse],
            periodSchedule: nil,
            at: sep9
        )
        precondition(workspace.schoolName == "示例大学")
        precondition(workspace.selectedSemesterID == newTermID)
        precondition(workspace.periodSchedule.periodCount == 14)
        precondition(workspace.selectedSemester.occurrences.count == 1)

        // 多本地学期：查看过去学期时 currentSemester(at:) 仍锁定真正当前学期
        let pastDate = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2))!
        let currentDate = calendar.date(from: DateComponents(year: 2026, month: 9, day: 7))!
        var multi = StandaloneWorkspace.initial(now: currentDate)
        let pastTerm = multi.addSemester(name: "2025-2026学年 第2学期", weekOneMonday: pastDate, select: true)
        precondition(multi.selectedSemester.id == pastTerm.id)
        precondition(multi.currentSemester(at: calendar.date(from: DateComponents(year: 2026, month: 10, day: 15))!).id == multi.semesters[0].id)

        // Codable 往返校验
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try! encoder.encode(workspace)
        let decoded = try! decoder.decode(StandaloneWorkspace.self, from: data)
        precondition(decoded == workspace)
    }
}
