import Foundation

@main
struct ShortcutScheduleTests {
    static func main() {
        let calendar = ShortcutDataReader.campusCalendar
        func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(
                timeZone: calendar.timeZone,
                year: year, month: month, day: day, hour: hour, minute: minute
            ))!
        }

        // Week 1 Monday = 2026-09-07
        let weekOneMonday = makeDate(2026, 9, 7)

        let occurrences: [CourseOccurrence] = [
            // Monday (day 1), periods 1-2: 高等数学 08:20-10:00
            CourseOccurrence(
                id: "m1", courseKey: "MATH101", name: "高等数学", teacher: "张老师",
                room: "教2-301(未央)", day: 1, period: 1, weeks: [1, 2],
                isRemote: false, isPlaceholder: false
            ),
            CourseOccurrence(
                id: "m2", courseKey: "MATH101", name: "高等数学", teacher: "张老师",
                room: "教2-301(未央)", day: 1, period: 2, weeks: [1, 2],
                isRemote: false, isPlaceholder: false
            ),
            // Monday (day 1), periods 5-6: 大学物理 14:00-15:40
            CourseOccurrence(
                id: "m5", courseKey: "PHY101", name: "大学物理", teacher: "李老师",
                room: "教1-202", day: 1, period: 5, weeks: [1],
                isRemote: false, isPlaceholder: false
            ),
            CourseOccurrence(
                id: "m6", courseKey: "PHY101", name: "大学物理", teacher: "李老师",
                room: "教1-202", day: 1, period: 6, weeks: [1],
                isRemote: false, isPlaceholder: false
            ),
            // Tuesday (day 2), periods 3-4 in 教3: 10:10-11:40
            CourseOccurrence(
                id: "t3", courseKey: "CS201", name: "数据结构", teacher: "王老师",
                room: "教3-109(未央)", day: 2, period: 3, weeks: [1],
                isRemote: false, isPlaceholder: false
            ),
            CourseOccurrence(
                id: "t4", courseKey: "CS201", name: "数据结构", teacher: "王老师",
                room: "教3-109(未央)", day: 2, period: 4, weeks: [1],
                isRemote: false, isPlaceholder: false
            ),
            // Tuesday (day 2), periods 1-2 remote course (filtered by default)
            CourseOccurrence(
                id: "t1r", courseKey: "GEN101", name: "通识网课", teacher: "赵老师",
                room: "线上", day: 2, period: 1, weeks: [1],
                isRemote: true, isPlaceholder: false
            ),
            // Tuesday (day 2), placeholder course (always filtered)
            CourseOccurrence(
                id: "t1p", courseKey: "PRAC01", name: "实践占位", teacher: "",
                room: "", day: 2, period: 1, weeks: [1],
                isRemote: false, isPlaceholder: true
            ),
            // Wednesday (day 3), periods 3-4 normal building: 10:20-12:00
            CourseOccurrence(
                id: "w3", courseKey: "ENG101", name: "大学英语", teacher: "陈老师",
                room: "教1-105", day: 3, period: 3, weeks: [1],
                isRemote: false, isPlaceholder: false
            ),
            CourseOccurrence(
                id: "w4", courseKey: "ENG101", name: "大学英语", teacher: "陈老师",
                room: "教1-105", day: 3, period: 4, weeks: [1],
                isRemote: false, isPlaceholder: false
            )
        ]

        let exams: [ExamRecord] = [
            // Wednesday has an early exam at 08:00 (earlier than 10:20 English class)
            ExamRecord(
                id: "ex-wed", course: "计算机网络", code: "CS301", name: "期末考试",
                time: "2026-09-09 08:00-10:00", room: "教3-201", seat: "18", note: ""
            ),
            // Saturday has NO classes, only an exam at 09:00
            ExamRecord(
                id: "ex-sat", course: "线性代数", code: "MATH201", name: "期末考试",
                time: "2026-09-12 09:00-11:00", room: "教2-104", seat: "07", note: ""
            )
        ]

        let input = ShortcutScheduleInput(
            occurrences: occurrences,
            weekOneMonday: weekOneMonday,
            exams: exams
        )

        // 1. Monday normal day
        let monDate = makeDate(2026, 9, 7)
        let sunNight = makeDate(2026, 9, 6, 22, 30)
        let monSchedule = ShortcutDataReader.daySchedule(on: monDate, in: input, at: sunNight)
        precondition(monSchedule.id == "2026-09-07")
        precondition(monSchedule.weekNumber == 1)
        precondition(monSchedule.weekday == 1)
        precondition(monSchedule.hasClass)
        precondition(monSchedule.courseCount == 2)
        precondition(monSchedule.examCount == 0)
        precondition(monSchedule.firstStartText == "08:20")
        precondition(monSchedule.firstStartTime == makeDate(2026, 9, 7, 8, 20))
        precondition(monSchedule.firstPeriod == 1)
        precondition(monSchedule.firstTitle == "高等数学")
        precondition(monSchedule.firstLocation == "教2-301")
        precondition(monSchedule.lastEndTime == makeDate(2026, 9, 7, 15, 40))

        // 2. Tuesday: 教3 3-4 节 uses 10:10-11:40, remote & placeholder filtered by default
        let tueDate = makeDate(2026, 9, 8)
        let tueSchedule = ShortcutDataReader.daySchedule(on: tueDate, in: input, at: makeDate(2026, 9, 7, 22, 0))
        precondition(tueSchedule.hasClass)
        precondition(tueSchedule.courseCount == 1)
        precondition(tueSchedule.firstStartText == "10:10")
        precondition(tueSchedule.firstStartTime == makeDate(2026, 9, 8, 10, 10))
        precondition(tueSchedule.lastEndTime == makeDate(2026, 9, 8, 11, 40))
        precondition(tueSchedule.firstPeriod == 3)
        precondition(tueSchedule.firstLocation == "教3-109")

        // Including remote includes 08:20 remote course, still excludes placeholder
        let tueWithRemote = ShortcutDataReader.daySchedule(
            on: tueDate, in: input, at: makeDate(2026, 9, 7, 22, 0), includeRemote: true
        )
        precondition(tueWithRemote.courseCount == 2)
        precondition(tueWithRemote.firstStartText == "08:20")
        precondition(tueWithRemote.firstTitle == "通识网课")

        // 3. Wednesday: exam at 08:00 is earlier than 10:20 class
        let wedDate = makeDate(2026, 9, 9)
        let wedWithExam = ShortcutDataReader.daySchedule(
            on: wedDate, in: input, at: makeDate(2026, 9, 8, 22, 0), includeExams: true
        )
        precondition(wedWithExam.courseCount == 1)
        precondition(wedWithExam.examCount == 1)
        precondition(wedWithExam.firstStartText == "08:00")
        precondition(wedWithExam.firstPeriod == nil)
        precondition(wedWithExam.firstTitle == "计算机网络")
        precondition(wedWithExam.firstLocation == "教3-201")

        let wedNoExam = ShortcutDataReader.daySchedule(
            on: wedDate, in: input, at: makeDate(2026, 9, 8, 22, 0), includeExams: false
        )
        precondition(wedNoExam.examCount == 0)
        precondition(wedNoExam.firstStartText == "10:20")
        precondition(wedNoExam.firstPeriod == 3)
        precondition(wedNoExam.firstTitle == "大学英语")

        // 4. Saturday: no classes, only exam
        let satDate = makeDate(2026, 9, 12)
        let satWithExam = ShortcutDataReader.daySchedule(
            on: satDate, in: input, at: makeDate(2026, 9, 11, 22, 0), includeExams: true
        )
        precondition(satWithExam.hasClass)
        precondition(satWithExam.courseCount == 0)
        precondition(satWithExam.examCount == 1)
        precondition(satWithExam.firstStartText == "09:00")
        precondition(satWithExam.firstTitle == "线性代数")

        let satNoExam = ShortcutDataReader.daySchedule(
            on: satDate, in: input, at: makeDate(2026, 9, 11, 22, 0), includeExams: false
        )
        precondition(!satNoExam.hasClass)
        precondition(satNoExam.firstStartTime == nil)
        precondition(satNoExam.firstPeriod == nil)

        // 5. Sunday: completely free day
        let sunDate = makeDate(2026, 9, 13)
        let sunSchedule = ShortcutDataReader.daySchedule(on: sunDate, in: input, at: makeDate(2026, 9, 12, 22, 0))
        precondition(!sunSchedule.hasClass)
        precondition(sunSchedule.courseCount == 0)
        precondition(sunSchedule.examCount == 0)
        precondition(sunSchedule.firstStartTime == nil)
        precondition(sunSchedule.summaryText.contains("没有课"))

        // 6. Current / next course lookup
        let duringMath = ShortcutDataReader.nextCourse(in: input, at: makeDate(2026, 9, 7, 9, 0))
        precondition(duringMath?.name == "高等数学")
        precondition(duringMath?.isInProgress == true)
        precondition(duringMath?.minutesUntilStart == 0)
        precondition(duringMath?.minutesUntilEnd == 60)

        let beforePhysics = ShortcutDataReader.nextCourse(in: input, at: makeDate(2026, 9, 7, 13, 30))
        precondition(beforePhysics?.name == "大学物理")
        precondition(beforePhysics?.isInProgress == false)
        precondition(beforePhysics?.minutesUntilStart == 30)

        let afterMondayTodayOnly = ShortcutDataReader.nextCourse(in: input, at: makeDate(2026, 9, 7, 16, 0), searchDays: 1)
        precondition(afterMondayTodayOnly == nil)

        let afterMondayNextWeek = ShortcutDataReader.nextCourse(in: input, at: makeDate(2026, 9, 7, 16, 0), searchDays: 7)
        precondition(afterMondayNextWeek?.name == "数据结构")
        precondition(afterMondayNextWeek?.startTime == makeDate(2026, 9, 8, 10, 10))

        // 7. Next exam lookup
        let nextExam1 = ShortcutDataReader.nextExam(in: input, at: makeDate(2026, 9, 8, 20, 0))
        precondition(nextExam1?.courseName == "计算机网络")
        precondition(nextExam1?.daysUntil == 1)
        precondition(nextExam1?.displaySeat == "18")

        let nextExam2 = ShortcutDataReader.nextExam(in: input, at: makeDate(2026, 9, 9, 10, 0))
        precondition(nextExam2?.courseName == "线性代数")
        precondition(nextExam2?.daysUntil == 3)

        let nextExamNone = ShortcutDataReader.nextExam(in: input, at: makeDate(2026, 9, 12, 11, 0))
        precondition(nextExamNone == nil)

        print("Passed ShortcutScheduleTests")
    }
}
