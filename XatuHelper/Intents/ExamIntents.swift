import AppIntents
import Foundation
import SwiftUI

struct GetNextExamIntent: AppIntent {
    static var title: LocalizedStringResource = "获取下一场考试"
    static var description = IntentDescription("查询最近一场未结束的考试，返回时间、考场、座位号与倒计时天数。")
    static var openAppWhenRun: Bool = false

    @Dependency
    var app: AppState

    func perform() async throws -> some IntentResult & ReturnsValue<ExamItemEntity?> & ProvidesDialog & ShowsSnippetView {
        let input = await MainActor.run { app.shortcutScheduleInput }
        guard let input else {
            throw ShortcutError.notLoggedIn
        }
        let now = Date()
        let exam = ShortcutDataReader.nextExam(in: input, at: now)

        let dialog: String
        if let exam {
            let dayPart: String
            if let days = exam.daysUntil {
                dayPart = days <= 0 ? "今天" : "还有 \(days) 天，"
            } else {
                dayPart = ""
            }
            let seatPart = exam.displaySeat.map { "，座位 \($0)" } ?? ""
            dialog = "下一场考试是 \(exam.courseName)，\(dayPart)\(exam.timeText)，考场 \(exam.displayRoom)\(seatPart)。"
        } else {
            dialog = "目前没有未结束的考试安排。"
        }

        return .result(
            value: exam.map(ExamItemEntity.init),
            dialog: IntentDialog(stringLiteral: dialog),
            view: NextExamSnippetView(exam: exam)
        )
    }
}
