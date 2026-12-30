#if DEBUG
import Foundation

/// Explicit simulator-only launch fixtures; never stored or sent to the phone.
enum WatchPreview {
    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("--watch-preview") }
    static var now: Date {
        let afterClass = ProcessInfo.processInfo.arguments.contains("--watch-preview-after-class")
        return WatchSnapshot.campusCalendar.date(bySettingHour: afterClass ? 19 : 9, minute: 0, second: 0, of: Date())!
    }
    static var snapshot: WatchSnapshot {
        let args = ProcessInfo.processInfo.arguments
        let calendar = WatchSnapshot.campusCalendar
        let day = calendar.startOfDay(for: now)
        func at(_ minutes: Int, offset: Int = 0) -> Date {
            calendar.date(byAdding: .minute, value: minutes + offset * 1440, to: day)!
        }
        let examToday = args.contains("--watch-preview-exam")
        let isStandalone = args.contains("--watch-preview-standalone")
        let isGraduate = args.contains("--watch-preview-graduate")
        let isLowBalance = args.contains("--watch-preview-low-balance")

        let entries: [WatchSnapshot.ScheduleEntry] = [
            .init(
                id: "todo-overdue",
                kind: .homework,
                typeLabel: "分组任务",
                title: "软件工程原型评审PPT",
                courseName: "软件工程",
                deadline: at(480, offset: -1),
                note: "组长统一提交PDF与演讲稿",
                isFromChaoxing: true,
                updatedAt: now
            ),
            .init(
                id: "todo-today",
                kind: .homework,
                typeLabel: "作业",
                title: "高等数学第五章习题",
                courseName: "高等数学",
                deadline: at(1430, offset: 0),
                note: "线上拍照上传",
                isFromChaoxing: true,
                updatedAt: now
            ),
            .init(
                id: "todo-soon",
                kind: .onlineExam,
                typeLabel: "线上考",
                title: "电路分析阶段测验",
                courseName: "电路分析基础",
                startDate: at(1080, offset: 2),
                deadline: at(1200, offset: 2),
                durationMinutes: 60,
                updatedAt: now
            ),
            .init(
                id: "todo-study",
                kind: .onlineStudy,
                typeLabel: "线上课",
                title: "信息安全导论章节学习",
                courseName: "信息安全",
                remainingTaskCount: 4,
                isFromChaoxing: true,
                updatedAt: now
            ),
            .init(
                id: "event-all-day",
                kind: .event,
                typeLabel: "日程",
                title: "创新实验材料提交日",
                startDate: at(0, offset: 0),
                isAllDay: true,
                location: "教务处",
                updatedAt: now
            ),
            .init(
                id: "event-today",
                kind: .event,
                typeLabel: "日程",
                title: "社团技术分享会",
                startDate: at(1140, offset: 0),
                endDate: at(1230, offset: 0),
                location: "工科楼报告厅",
                updatedAt: now
            ),
            .init(
                id: "todo-done",
                kind: .homework,
                typeLabel: "作业",
                title: "英语听力单元练习",
                courseName: "大学英语",
                deadline: at(1320, offset: -2),
                isCompleted: true,
                completedAt: at(1020, offset: -2),
                isFromChaoxing: true,
                updatedAt: now
            )
        ]

        var value = WatchSnapshot(
            generatedAt: now,
            accountID: "preview",
            loggedIn: true,
            isStandaloneMode: isStandalone,
            isGraduateMode: isGraduate,
            canUseCAS: !isStandalone && !isGraduate,
            semester: "2026–2027 第一学期",
            weekOneMonday: WatchSnapshot.parseDay("2026-09-07")!,
            timetableUpdatedAt: now,
            examsUpdatedAt: (isStandalone || isGraduate) ? nil : now,
            scheduleUpdatedAt: now,
            lessons: [
                .init(id: "1", name: "大学物理", room: "教1－305", fullRoom: "教1－305（未央校区）", teacher: "张老师", periods: "第1–2节", start: at(500), end: at(600)),
                .init(id: "2", name: "高等数学", room: "教2－201", fullRoom: "教2－201（未央校区）", teacher: "李老师", periods: "第3–4节", start: at(620), end: at(720), colorIndex: 2),
                .init(id: "3", name: "大学英语", room: "教3－402", fullRoom: "教3－402", teacher: "王老师", periods: "第5–6节", start: at(840), end: at(940), colorIndex: 1),
                .init(id: "4", name: "电路分析基础", room: "教2－301", fullRoom: "教2－301", teacher: "赵老师", periods: "第1–2节", start: at(500, offset: 1), end: at(600, offset: 1))
            ],
            exams: [
                .init(id: "exam", name: "大学英语", start: at(840, offset: examToday ? 0 : 1), end: at(960, offset: examToday ? 0 : 1), time: "14:00–16:00", room: "教3－402", seat: "28", note: "请携带学生证")
            ],
            scheduleEntries: entries,
            balance: (isStandalone || isGraduate) ? nil : (isLowBalance ? "6.40" : "48.62"),
            balanceUpdatedAt: (isStandalone || isGraduate) ? nil : now.addingTimeInterval(-3600),
            roomName: (isStandalone || isGraduate) ? nil : "未央校区 · 8号楼 305",
            holidays: isStandalone ? [] : [
                .init(id: "winter", title: "放寒假", date: WatchSnapshot.parseDay("2027-01-16")!),
                .init(id: "spring", title: "春季开学", date: WatchSnapshot.parseDay("2027-03-01")!)
            ]
        )
        if args.contains("--watch-preview-long") {
            value.lessons[0].name = "思想道德与法治课程实践教学"
        }
        if args.contains("--watch-preview-empty-exams") {
            value.exams = []
        }
        return value
    }
}
#endif
