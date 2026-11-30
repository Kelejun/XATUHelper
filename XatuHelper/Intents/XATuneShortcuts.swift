import AppIntents

struct XATuneShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor = .navy

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: GetDayScheduleIntent(),
            phrases: [
                "用 \(.applicationName) 查 \(\.$day) 课表",
                "\(.applicationName) \(\.$day) 课表",
                "用 \(.applicationName) 查今日课表",
                "\(.applicationName) 课表概览"
            ],
            shortTitle: "课表概览",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: GetNextCourseIntent(),
            phrases: [
                "用 \(.applicationName) 查下一节课",
                "\(.applicationName) 下一节课",
                "\(.applicationName) 现在上什么课"
            ],
            shortTitle: "下一节课",
            systemImageName: "clock"
        )
        AppShortcut(
            intent: GetElectricityIntent(),
            phrases: [
                "用 \(.applicationName) 查宿舍电费",
                "用 \(.applicationName) 查电费",
                "\(.applicationName) 宿舍电费"
            ],
            shortTitle: "宿舍电费",
            systemImageName: "bolt.fill"
        )
        AppShortcut(
            intent: GetNextExamIntent(),
            phrases: [
                "用 \(.applicationName) 查下一场考试",
                "\(.applicationName) 下一场考试",
                "\(.applicationName) 考场和座位"
            ],
            shortTitle: "下一场考试",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: OpenCampusPageIntent(),
            phrases: [
                "用 \(.applicationName) 打开 \(\.$destination)",
                "打开 \(.applicationName) \(\.$destination)"
            ],
            shortTitle: "打开校园功能",
            systemImageName: "building.columns"
        )
    }
}
